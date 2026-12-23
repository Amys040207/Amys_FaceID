//
//  FaceUnlockCoordinator.swift
//  Amys_FaceID
//
//  Connects face recognition to the actual unlock path. Off by default; user opts in after validating accuracy in Face Lab.
//
//  Known limitation: LivenessAnalyzer defeats a photo but not a replayed video (real non-rigid motion looks live) — a successful spoof types the real macOS password.
//

import Foundation
import CoreGraphics
import Observation
import os

@Observable
@MainActor
final class FaceUnlockCoordinator {
    private static let log = Logger(subsystem: "com.amys040207.faceid-macos", category: "unlock")
    private let pocController: POCController
    /// Places gate — when it says no, Face Unlock behaves as if switched off: no notch, no camera, nothing typed.
    let placesMonitor: PlacesMonitor
    let lockMonitor = LockMonitor()
    let camera = CameraManager()
    let pipeline = FaceRecognitionPipeline()

    /// Persisted via AmysFaceIDSettings. Setting to false cancels any in-flight scan and disarms the overlay immediately.
    var isEnabled: Bool {
        didSet {
            AmysFaceIDSettings.shared.isFaceUnlockEnabled = isEnabled
            if !isEnabled { disarmOverlay() }
        }
    }

    /// Kept independent from Face Lab's own `threshold` so tuning the debug tool never silently changes the real unlock gate.
    var matchThreshold: Float {
        didSet { AmysFaceIDSettings.shared.matchThreshold = matchThreshold }
    }
    /// Shares its setting with NotchOverlayController's scanning timeout, so the background loop stops in step with the UI collapsing.
    private var scanWindowDuration: TimeInterval {
        TimeInterval(AmysFaceIDSettings.shared.faceDetectionSeconds)
    }
    /// A wake often catches the owner while they are still looking away from
    /// the camera. Require a sustained non-match rather than a few early
    /// frames before giving the failure animation.
    private let wrongFaceGraceDuration: Duration = .seconds(2)

    private(set) var statusMessage = "Idle"
    private(set) var lastOutcome: String?

    private var hasArmedForCurrentLock = false
    /// The current arm is the Places "paused here" notice, not a face-unlock arm — so the gate opening must replace it.
    private var isShowingPlacesNotice = false
    /// One-shot per lock session — an auto-retry that could itself auto-retry would loop the camera for the whole lock session.
    private var hasAutoRetriedForCurrentLock = false
    private var scanTask: Task<Void, Never>?
    /// Bumped by every `startScanCycle()`; a cycle bails once superseded (see `runScanCycle(generation:)`).
    private var scanGeneration = 0
    /// When the last scan cycle was armed — collapses a single wake into a single arm (see `.wake` branch of `evaluateTrigger`).
    private var lastArmedAt: ContinuousClock.Instant?
    /// One lid-open fires several wake signals within a few hundred ms of each other; anything in this window counts as the same wake.
    private let rearmDebounce: Duration = .seconds(2)
    /// Held separately from `scanTask` since it's scheduled from inside the scan task it follows — reusing `scanTask` would self-cancel it.
    private var autoRetryTask: Task<Void, Never>?
    /// Gap between headless auto-retries, just to keep the camera from restarting in a tight loop.
    private let headlessRetryDelay: Duration = .seconds(1)

    /// When off, no notch/pill presence at all — every overlay call in this file is conditioned on this rather than just skipping the video.
    private var showsUI: Bool { AmysFaceIDSettings.shared.showUnlockAnimation }

    /// Reads the space key on the lock screen for the "On space" trigger; only runs while locked + opted in.
    private let spaceKeyMonitor = SpaceKeyMonitor()
    /// The fallback treats any keyDown as space, so turn off space monitor when unlocked.
    private var suppressSpaceMonitorUntilUnlocked = false

    init(pocController: POCController, placesMonitor: PlacesMonitor) {
        self.pocController = pocController
        self.placesMonitor = placesMonitor
        self.isEnabled = AmysFaceIDSettings.shared.isFaceUnlockEnabled
        self.matchThreshold = AmysFaceIDSettings.shared.matchThreshold
        spaceKeyMonitor.onSpaceKeyDown = { [weak self] in self?.handleSpaceKeyPress() }
        observeLockAndWakeEvents()
        observePlacesGate()
    }

    /// Opening the gate while locked arms right away — that's how Amys_FaceID appears once the Mac joins a trusted network after
    /// waking somewhere new. Closing it tears down anything already showing, then re-evaluates so the Places notice (if
    /// turned on) takes its place. Either way the one-shot arm guard is cleared, since what was armed no longer applies.
    private func observePlacesGate() {
        withObservationTracking {
            _ = placesMonitor.allowsUnlock
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observePlacesGate()
                if !self.placesMonitor.allowsUnlock || self.isShowingPlacesNotice {
                    self.disarmOverlay()
                }
                self.hasArmedForCurrentLock = false
                self.evaluateTrigger()
            }
        }
    }

    /// Re-subscribes on every change — `withObservationTracking` only fires once per registration.
    private func observeLockAndWakeEvents() {
        withObservationTracking {
            _ = lockMonitor.isScreenLocked
            _ = lockMonitor.wakeEventCount
            _ = lockMonitor.isSleeping
            // Also tracked so screensaver-stop and display-only wakes still wake this up.
            _ = lockMonitor.eventCount
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeLockAndWakeEvents()
                // Brief settle delay: CGSession's reported state can lag the true state right after wake.
                try? await Task.sleep(nanoseconds: 300_000_000)
                self?.evaluateTrigger()
            }
        }
    }

    private func evaluateTrigger() {
        guard LockMonitor.isScreenActuallyLocked() else {
            hasArmedForCurrentLock = false
            hasAutoRetriedForCurrentLock = false
            suppressSpaceMonitorUntilUnlocked = false
            disarmOverlay()
            return
        }
        guard !lockMonitor.isSleeping else { return }

        // `.wake` (sleep, display sleep, or screensaver stopping) is an explicit "let me back in," so clear the one-shot guard.
        // `isWithinRecentArmBurst` keeps the several wake signals from one lid-open from each re-arming and fighting over the camera.
        if lockMonitor.lastEvent == .wake, !isWithinRecentArmBurst {
            hasArmedForCurrentLock = false
        }

        // Runs before the hasArmedForCurrentLock guard — the space monitor's lifetime is tied to "locked + opted in," not to whether a scan already ran.
        updateSpaceMonitor()

        guard isEnabled, !hasArmedForCurrentLock else { return }
        guard let signal = requiredTrigger(for: lockMonitor.lastEvent) else { return }
        // A pinned display that isn't connected bails entirely rather than showing up elsewhere; "Main display" (nil) always resolves.
        guard NotchGeometry.preferredScreen() != nil else { return }

        guard SecureCredentialManager.isSessionUnlocked else {
            statusMessage = "Face unlock is on, but the session is locked — authenticate once from Password settings first."
            return
        }
        guard SecureCredentialManager.hasStoredPassword() else {
            statusMessage = "Face unlock is on, but no password is stored yet."
            return
        }

        // Places has Amys_FaceID paused here: no camera, no scan — at most the notice. A trusted result arriving later in this
        // lock still arms for real (see `observePlacesGate`).
        guard placesMonitor.allowsUnlock else {
            statusMessage = "Paused — not at a trusted place."
            guard AmysFaceIDSettings.shared.placesShowsLockScreenNotice else { return }
            hasArmedForCurrentLock = true
            isShowingPlacesNotice = true
            lastArmedAt = .now
            Task { [weak self] in
                // Same brief buffer past the login window's entrance as a face-unlock arm.
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.isShowingPlacesNotice, LockMonitor.isScreenActuallyLocked() else { return }
                NotchOverlayController.shared.armPlacesNotice()
            }
            return
        }

        // A deselected trigger means "don't auto-scan for this signal," not "do nothing" — the user can still opt in by hand.
        let shouldAutoScan = AmysFaceIDSettings.shared.unlockTriggers.contains(signal)

        // Headless has nothing to arm/hover, so if this signal isn't selected there's nothing to do — and hasArmedForCurrentLock
        // must stay false, or a later selected signal could never fire (nothing else calls arm() to reset it).
        guard showsUI || shouldAutoScan else { return }

        hasArmedForCurrentLock = true
        lastArmedAt = .now
        Task { [weak self] in
            // arm() only shows a small closed notch silhouette, so this only needs a brief buffer past the login window's entrance.
            try? await Task.sleep(nanoseconds: 250_000_000)
            await self?.arm(autoScan: shouldAutoScan)
        }
    }

    /// Whether the last arm was recent enough to be part of the same wake burst rather than a new one.
    private var isWithinRecentArmBurst: Bool {
        guard let lastArmedAt else { return false }
        return ContinuousClock.now - lastArmedAt < rearmDebounce
    }

    /// nil for signals that shouldn't arm anything — including a nil `lastEvent`, or the first observation would fire regardless of user selection.
    private func requiredTrigger(for event: LockEventKind?) -> UnlockTrigger? {
        switch event {
        case .wake: return .onWake
        case .screenLocked: return .onLock
        case .screenUnlocked, .willSleep, nil: return nil
        }
    }

    private func disarmOverlay() {
        isShowingPlacesNotice = false
        scanTask?.cancel()
        scanTask = nil
        // Bumping makes any cycle still suspended at `await camera.start()` inert, rather than resuming and re-showing the overlay.
        scanGeneration &+= 1
        autoRetryTask?.cancel()
        autoRetryTask = nil
        camera.stop()
        EdgeLightController.shared.hide()
        NotchOverlayController.shared.disarm()
        // Covers isEnabled being switched off directly, keeping "disarmed" and "not listening for space" in lockstep.
        spaceKeyMonitor.stop()
    }

    /// Idempotent and safe to call on every lock/wake event. Deliberately does not prompt for Input Monitoring — a missing grant just means "don't listen."
    private func updateSpaceMonitor() {
        let shouldListen = isEnabled
            && AmysFaceIDSettings.shared.unlockTriggers.contains(.onSpace)
            && placesMonitor.allowsUnlock
            && LockMonitor.isScreenActuallyLocked()
            && SpaceKeyMonitor.hasInputMonitoringAccess()
            && !suppressSpaceMonitorUntilUnlocked
        if shouldListen {
            spaceKeyMonitor.start()
        } else {
            spaceKeyMonitor.stop()
        }
    }

    /// Runs the same gate chain as `evaluateTrigger`, then starts a scan. Independent of `LockMonitor` events, so doesn't touch `hasArmedForCurrentLock`.
    private func handleSpaceKeyPress() {
        guard isEnabled,
              AmysFaceIDSettings.shared.unlockTriggers.contains(.onSpace),
              placesMonitor.allowsUnlock,
              LockMonitor.isScreenActuallyLocked(),
              NotchGeometry.preferredScreen() != nil,
              SecureCredentialManager.isSessionUnlocked,
              SecureCredentialManager.hasStoredPassword()
        else { return }

        // Already looking or resolving — swallows auto-repeat/double-presses, lets "On wake"/"On lock"
        // override "On space" with no special-casing, and ignores the fallback firing on password
        // keystrokes once success/collapse has started.
        switch NotchOverlayController.shared.phase {
        case .scanning, .success, .collapsing, .onboarding, .placesNotice:
            return
        case .closed, .failure:
            break
        }

        guard showsUI else {
            // Headless: no overlay, just scan.
            startScanCycle()
            return
        }
        if NotchOverlayController.shared.isArmed {
            // Closed pill/notch already up — expand and scan, like a hover retry.
            startScanCycle()
        } else {
            Task { [weak self] in await self?.arm(autoScan: true) }
        }
    }

    /// Either way the overlay still arms — a deselected trigger only skips the automatic scan, leaving hover-to-start available.
    private func arm(autoScan: Bool) async {
        guard LockMonitor.isScreenActuallyLocked() else { return }
        guard showsUI else {
            // Headless: evaluateTrigger() already guaranteed autoScan is true here, so this is just "start scanning."
            startScanCycle()
            return
        }
        NotchOverlayController.shared.arm { [weak self] in
            self?.startScanCycle()
        }
        if autoScan {
            startScanCycle()
        }
    }

    /// Called on arm, and again whenever the overlay hover-activates.
    private func startScanCycle() {
        guard placesMonitor.allowsUnlock else { return }
        if showsUI {
            switch NotchOverlayController.shared.phase {
            case .success, .collapsing:
                return
            default:
                break
            }
        }
        scanTask?.cancel()
        scanGeneration &+= 1
        let generation = scanGeneration
        scanTask = Task { [weak self] in
            await self?.runScanCycle(generation: generation)
        }
    }

    /// `generation` is what makes overlapping cycles safe: `Task.cancel()` is cooperative, so a superseded cycle still runs to the
    /// end of this function, and its global side effects (`camera.stop()` etc.) could otherwise land on the newer cycle instead
    /// of itself. This was a real bug — a superseded `camera.stop()` queued behind the newer cycle's `startRunning()` made the
    /// camera visibly switch on then die mid-warm-up, leaving the surviving cycle polling a dead session and never unlocking.
    private func runScanCycle(generation: Int) async {
        guard LockMonitor.isScreenActuallyLocked() else { return }

        await camera.start()
        guard generation == scanGeneration else { return }

        if let error = camera.errorMessage {
            statusMessage = error
            camera.stop()
            EdgeLightController.shared.hide()
            return
        }

        let showsUI = self.showsUI
        if showsUI {
            NotchOverlayController.shared.beginScanning()
        }
        statusMessage = "Looking for your face…"

        let outcome = await observeScanWindow(
            generation: generation,
            deadline: Date().addingTimeInterval(scanWindowDuration),
            requireOverlayScanning: showsUI
        )

        // A newer cycle now owns the camera and overlay — leave both alone, and leave the auto-retry one-shot unspent.
        guard generation == scanGeneration else { return }

        camera.stop()
        EdgeLightController.shared.hide()

        switch outcome {
        case .matched:
            // The unlock already happened inside observeScanWindow — this only decides whether anything is shown about it.
            if showsUI {
                NotchOverlayController.shared.finish(success: true)
            }
        case .couldNotType:
            statusMessage = pocController.statusMessage
            if showsUI {
                NotchOverlayController.shared.finish(success: false)
            }
        case .consistentlyWrongFace(let face):
            VisitorLog.shared.record(.notRecognized, face: face)
            statusMessage = "Face not recognized."
            if showsUI {
                NotchOverlayController.shared.finish(success: false)
                statusMessage = "Face not recognized — hover the notch to try again."
                scheduleAutoRetryIfEnabled(after: NotchOverlayController.shared.failureHoldDuration)
            } else {
                scheduleAutoRetryIfEnabled(after: headlessRetryDelay)
            }
        case .spoofSuspected(let face):
            VisitorLog.shared.record(.notLive, face: face)
            statusMessage = "Couldn't confirm a live face."
            if showsUI {
                NotchOverlayController.shared.finish(success: false)
                statusMessage = "Couldn't confirm a live face — hover the notch to try again."
                scheduleAutoRetryIfEnabled(after: NotchOverlayController.shared.failureHoldDuration)
            } else {
                scheduleAutoRetryIfEnabled(after: headlessRetryDelay)
            }
        case .noResolution:
            statusMessage = "No face detected."
            if showsUI {
                // No explicit collapse call: NotchOverlayController's own scanning timeout fires on the same mark and collapses itself.
                statusMessage = "No face detected — hover the notch to try again."
                scheduleAutoRetryIfEnabled(after: NotchOverlayController.shared.collapseAnimationDuration)
            } else {
                scheduleAutoRetryIfEnabled(after: headlessRetryDelay)
            }
        }
    }

    /// `delay` waits out whatever the overlay is still showing so the retry doesn't start underneath the previous outcome.
    private func scheduleAutoRetryIfEnabled(after delay: Duration) {
        guard AmysFaceIDSettings.shared.autoRetryOnce, !hasAutoRetriedForCurrentLock else { return }
        hasAutoRetriedForCurrentLock = true
        autoRetryTask?.cancel()
        autoRetryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            // Re-check rather than trust the delay: the user may have unlocked by password or retried manually while this waited.
            guard LockMonitor.isScreenActuallyLocked(), self.isEnabled else { return }
            if self.showsUI {
                guard NotchOverlayController.shared.phase == .closed else { return }
            }
            self.startScanCycle()
        }
    }

    private enum ScanOutcome {
        case matched
        /// The right face, but the password couldn't be typed: Accessibility was switched off, say.
        case couldNotType
        /// Carries a crop of the face, for the visitor log.
        case consistentlyWrongFace(CGImage?)
        /// A deny cue (glare, device rectangle) fired — actively rejected as a spoof regardless of match. Same failure path as `.consistentlyWrongFace`.
        case spoofSuspected(CGImage?)
        case noResolution
    }

    /// Recognition and liveness run concurrently and each latches when it succeeds, so unlock fires the moment the second lands;
    /// liveness never fails the scan by staying undecided, it just keeps scanning until `deadline`.
    /// `requireOverlayScanning` bails early once the overlay's own timeout collapses the UI — only applied when there is an
    /// overlay, since headlessly `phase` never becomes `.scanning` at all.
    private func observeScanWindow(generation: Int, deadline: Date, requireOverlayScanning: Bool) async -> ScanOutcome {
        let livenessEnabled = AmysFaceIDSettings.shared.livenessChecksEnabled
        let liveness = LivenessAnalyzer()
        liveness.modeProvider = { AmysFaceIDSettings.shared.livenessMode }
        /// Set by the first consecutive non-match. A gap in face detection or
        /// a valid match clears it, so only a sustained wrong face resolves the scan.
        var wrongFaceStartedAt: ContinuousClock.Instant?

        /// Cleared the moment a detected face fails to match, so a latched match can't be handed to whoever steps in next.
        var readyMatch: ScoredIdentity?
        /// Turning liveness off in Settings makes this half permanently ready.
        var livenessConfirmed = !livenessEnabled
        /// Last frame's selected face, passed back so `selectDominantFace` stays on the same person instead of flip-flopping.
        var lastFaceBoundingBox: CGRect?
        /// The mochi copies glasses and masks. A mask has to be seen twice running, since a bare face is sometimes taken for one.
        var nextGlassesCheck = ContinuousClock.now
        var maskSightings = 0
        /// Cheap way to detect "no new camera frame yet" vs. "fresh frame" — without it a repeat frame would corrupt the liveness motion signal.
        var lastProcessedFrameID: UInt64?
        var facelessFrames = 0
        var unreadFrames = 0
        defer { Self.log.notice("Scan over: \(facelessFrames, privacy: .public) frames without a usable face") }
        /// Inherits an already-lit light from a superseded cycle rather than re-measuring a room the light itself brightened.
        var edgeLight = EdgeLightDecider(alreadyOn: EdgeLightController.shared.isShown)

        while Date() < deadline, !Task.isCancelled,
              !requireOverlayScanning || NotchOverlayController.shared.phase == .scanning {
            guard LockMonitor.isScreenActuallyLocked() else { return .noResolution }

            guard let frame = camera.currentFrame, frame.id != lastProcessedFrameID else {
                // 20ms keeps the liveness window's sample count high while staying close to the camera's native ~33ms cadence.
                try? await Task.sleep(nanoseconds: 20_000_000)
                continue
            }
            lastProcessedFrameID = frame.id

            // Measured before recognition, which fails outright in the dark — exactly when this matters.
            if AmysFaceIDSettings.shared.edgeLightEnabled, edgeLight.wantsSample {
                let image = frame.image
                let luma = await Task.detached(priority: .userInitiated) { EdgeLightController.averageLuma(of: image) }.value
                guard generation == scanGeneration else { return .noResolution }
                if edgeLight.record(luma: luma, threshold: AmysFaceIDSettings.shared.edgeLightSensitivity.lumaThreshold) {
                    EdgeLightController.shared.show()
                }
            }

            let pipeline = self.pipeline
            let previousBoundingBox = lastFaceBoundingBox
            let people = FaceEnrollmentStore.shared.activeIdentities
            let threshold = matchThreshold
            let outcome = await Task.detached(priority: .userInitiated) { () -> (FaceRecognitionResult, LivenessFrame)? in
                guard let result = try? pipeline.recognize(in: frame, preferNear: previousBoundingBox) else { return nil }
                let faceCrop = CameraManager.renderCrop(from: frame, imageRect: result.face.boundingBox)
                return (result, LivenessFeatureExtractor.extract(from: result, frame: frame.image, faceCrop: faceCrop, using: pipeline.embedder) {
                    pipeline.isKnown($0, masked: $1, among: people, threshold: threshold)
                })
            }.value

            guard let (result, livenessFrame) = outcome else {
                facelessFrames += 1
                wrongFaceStartedAt = nil
                lastFaceBoundingBox = nil
                NotchOverlayController.shared.lookAt(nil)
                try? await Task.sleep(nanoseconds: 20_000_000)
                continue
            }
            lastFaceBoundingBox = result.face.normalizedBoundingBox
            if requireOverlayScanning {
                NotchOverlayController.shared.lookAt(result.face.normalizedBoundingBox)
                // On the side: dressing up the mochi must never hold up the unlock.
                if !NotchOverlayController.shared.mochiWear.contains(.glasses), ContinuousClock.now >= nextGlassesCheck {
                    nextGlassesCheck = .now + .milliseconds(700)
                    Task.detached(priority: .utility) {
                        guard FaceDetector.wearsGlasses(result.face, in: frame.image) else { return }
                        await NotchOverlayController.shared.putOn(.glasses)
                    }
                }
            }

            // Fed regardless of match, so liveness stays a genuinely independent gate rather than one starved by recognition confidence.
            var confirmingCue: LivenessCue?
            if livenessEnabled {
                let snapshot = liveness.observe(livenessFrame)
                switch snapshot.decision {
                case .denied:
                    // Overrides everything, including a match and any confirmation that already happened.
                    lastOutcome = snapshot.decision.denialReason
                    Self.log.notice("Denied: \(snapshot.decision.denialReason ?? "", privacy: .public)")
                    guard FaceRecognitionPipeline.isAtTheMac(result.face) else { return .noResolution }
                    return .spoofSuspected(FaceDetector.crop(result.face, from: frame.image, paddingFraction: 0.4))
                case .confirmed(let cue):
                    livenessConfirmed = true
                    confirmingCue = cue
                case .pending:
                    break
                }
            }

            // `activeIdentities`, not `identities`: someone switched off on the Your Face page stays enrolled but must not unlock.
            let match = await pipeline.match(
                result, against: FaceEnrollmentStore.shared.activeIdentities, threshold: matchThreshold
            )
            let matched = match.identity
            if matched == nil {
                Self.log.notice("No match: closest \(match.closest, privacy: .public), mask \(match.wearsMask, privacy: .public), turned \(result.face.yaw ?? 0, privacy: .public), width \(result.face.normalizedBoundingBox.width, privacy: .public)")
                if !match.wearsMask, unreadFrames < 5 {
                    unreadFrames += 1
                    Self.log.notice("No mask read: looks masked \(pipeline.isCovered(result), privacy: .public), aligned by \(String(describing: result.alignmentTier), privacy: .public)")
                }
            }
            maskSightings = match.wearsMask ? maskSightings + 1 : 0
            if requireOverlayScanning, match.wearsMask, matched != nil || maskSightings >= 2 {
                NotchOverlayController.shared.putOn(.mask)
            }

            if let matched {
                wrongFaceStartedAt = nil
                readyMatch = matched
            } else {
                readyMatch = nil
                if !FaceRecognitionPipeline.isAtTheMac(result.face) {
                    // Keeps looking until time runs out.
                    wrongFaceStartedAt = nil
                } else if wrongFaceStartedAt == nil {
                    wrongFaceStartedAt = .now
                }
                if let wrongFaceStartedAt, ContinuousClock.now - wrongFaceStartedAt >= wrongFaceGraceDuration {
                    return .consistentlyWrongFace(FaceDetector.crop(result.face, from: frame.image, paddingFraction: 0.4))
                }
            }

            if let readyMatch, livenessConfirmed {
                // Cancellation is cooperative, so a superseded cycle can still land a match in this iteration. Only the
                // current cycle may type — `injectStoredPassword` also refuses a second injection, this just avoids trying.
                guard !Task.isCancelled, generation == scanGeneration else { return .noResolution }
                // The gate can close mid-scan (left the trusted network); never type the password after that.
                guard placesMonitor.allowsUnlock else { return .noResolution }
                statusMessage = "Recognized — unlocking…"
                Self.log.notice("Matched at \(readyMatch.centroidSimilarity, privacy: .public), mask \(match.wearsMask, privacy: .public), width \(result.face.normalizedBoundingBox.width, privacy: .public)")
                let livenessNote = livenessEnabled
                    ? (confirmingCue.map { "live via \($0.title)" } ?? "liveness clear")
                    : "liveness off"
                lastOutcome = "Matched \(readyMatch.identity.name) at \(String(format: "%.3f", readyMatch.centroidSimilarity)), \(livenessNote)."
                // Stop before typing
                suppressSpaceMonitorUntilUnlocked = true
                spaceKeyMonitor.stop()
                UnlockSound.armIfEnabled()
                if !(await pocController.injectStoredPassword(requireAuthoritativeLock: true)) {
                    UnlockSound.disarm()
                    // Still locked means nothing was typed. (Otherwise it was unlocked another way in the meantime.)
                    if LockMonitor.isScreenActuallyLocked() {
                        Self.log.notice("Couldn't type the password: \(self.pocController.statusMessage, privacy: .public)")
                        suppressSpaceMonitorUntilUnlocked = false
                        updateSpaceMonitor()
                        return .couldNotType
                    }
                }
                return .matched
            }

            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return .noResolution
    }
}
