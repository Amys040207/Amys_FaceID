//
//  OnboardingController.swift
//  Amys_FaceID
//
//  State machine behind the notch-hosted guided onboarding flow: permissions, guided
//  nine-pose face enrollment, and password setup. Reuses the same camera/detection/
//  embedding/storage pieces as the Face Lab debug tab rather than reimplementing them.
//
//  Still not milestone G: finishing onboarding stores an encrypted password and a face
//  template, but nothing here triggers an unlock.
//

import Foundation
import Observation
import AVFoundation
import AppKit
import SwiftUI

/// `String`-backed so `AmysFaceIDSettings.onboardingResumeStep` can persist it directly by name.
enum OnboardingStep: String, CaseIterable {
    case intro
    case permissions
    case securityNotice
    case preSetup
    case selectCamera
    case enroll
    case name
    case password
    case looks
    case liveness
    case animationStyle
    case triggers
    case complete

    var previous: OnboardingStep? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index > 0 else { return nil }
        return all[index - 1]
    }

    /// Whether this step shows the Back/primary button pair; enroll is close-control
    /// only, and complete/intro have just one side.
    var showsBackButton: Bool {
        switch self {
        case .securityNotice, .permissions, .preSetup, .selectCamera, .name, .password, .looks, .liveness,
             .animationStyle, .triggers:
            return true
        case .intro, .enroll, .complete: return false
        }
    }

    /// Where a first-run flow should resume if the app quit on this step. `.enroll`,
    /// `.name`, and `.password` all depend on in-memory state a fresh launch doesn't
    /// have, so they collapse back to `.preSetup` rather than resuming into a step
    /// whose prerequisites no longer exist. `.liveness`, `.animationStyle` and `.triggers`
    /// only edit `AmysFaceIDSettings`, so they resume in place.
    var resumeTarget: OnboardingStep {
        switch self {
        case .enroll, .name, .password: return .preSetup
        // Saving a look needs the session this launch unlocked.
        case .looks: return .liveness
        case .intro, .securityNotice, .permissions, .preSetup, .selectCamera, .liveness, .animationStyle,
             .triggers, .complete:
            return self
        }
    }
}

enum CameraPermissionState {
    case notDetermined
    case granted
    case denied
}

@Observable
@MainActor
final class OnboardingController {
    let camera = CameraManager()
    let pipeline = FaceRecognitionPipeline()
    private let store = FaceEnrollmentStore.shared

    /// Persists the resume point for a true first-run flow on every step change, so
    /// `AppDelegate` can drop a relaunched, mid-onboarding user back where they left off.
    /// Settings-triggered flows never touch this.
    private(set) var step: OnboardingStep = .intro {
        didSet {
            guard isFirstRunFlow else { return }
            if step == .complete {
                AmysFaceIDSettings.shared.hasCompletedOnboarding = true
                // Normal onboarding now passes through `.securityNotice` on its own —
                // completing it here means the standalone post-update notice never needs to.
                AmysFaceIDSettings.shared.hasAcknowledgedSecurityNotice = true
                AmysFaceIDSettings.shared.onboardingResumeStep = nil
                AmysFaceIDSettings.shared.onboardingSavedFaceID = nil
            } else {
                AmysFaceIDSettings.shared.onboardingResumeStep = scanningLook == nil ? step.resumeTarget : .liveness
            }
        }
    }

    /// Fires exactly once, after the "You're all set" screen dismisses — either the true
    /// first-run flow (so `AppDelegate` can open Settings only once onboarding UI is gone)
    /// or the standalone post-update notice (so it can resume startup). `nil` otherwise.
    var onFirstRunComplete: (() -> Void)?

    /// True when started by `startEnrollmentOnly()` — shows only the guided pose-capture
    /// step and saves samples directly instead of continuing to the password step.
    private let isEnrollmentOnly: Bool

    /// True when started by `startPasswordOnly()` — jumps straight to `.password` and
    /// treats Back as "cancel" rather than a setup flow that isn't running.
    private let isPasswordOnly: Bool

    /// True when started by `startPostUpdateNotice()` — a standalone replay of just the
    /// security-notice step for users who completed onboarding before it existed. Skips
    /// straight to `.complete` on acknowledgment; every other step is unreachable. Read by
    /// `SecurityNoticeStepView` to swap its Back button for "No thanks."
    let isPostUpdateNotice: Bool

    /// True only for the genuine first-run flow (also true when replayed via Face Lab's
    /// "Start Onboarding" debug button). Gates whether `step`'s `didSet` persists a resume point.
    private var isFirstRunFlow: Bool { !isEnrollmentOnly && !isPasswordOnly && !isPostUpdateNotice }


    /// Who this run is enrolling. Recapture is keyed by `id` rather than name so the
    /// naming step can rename an identity without orphaning it under its old name.
    enum EnrollmentTarget: Equatable {
        case newIdentity
        case replacing(UUID)

        var identityID: UUID? {
            if case .replacing(let id) = self { return id }
            return nil
        }
    }

    private let enrollmentTarget: EnrollmentTarget

    // MARK: - Looks

    /// The look being scanned, or `nil` while scanning a plain face.
    private(set) var scanningLook: FaceLook?
    /// Looks saved during this first-run setup.
    private(set) var savedLooks: Set<FaceLook> = []
    private(set) var lookError: String?
    /// The plain face, set aside while a look is scanned: going back to the password step saves it again.
    private var plainCapture: EnrollmentCapture?

    /// The identity this flow has already saved, if any. First-run setup commits the face
    /// at the password step, but the liveness step after it can still go Back — so a
    /// second Confirm (or a rename on the name step) must update that identity in place
    /// rather than save a duplicate, or trip over its own name in `nameIsTaken`.
    ///
    /// Persisted for the first-run flow, so a user who quits after going Back and restarts
    /// enrollment from `.preSetup` still overwrites that face (see `startFlow`).
    private var committedIdentityID: UUID? {
        didSet {
            guard isFirstRunFlow else { return }
            AmysFaceIDSettings.shared.onboardingSavedFaceID = committedIdentityID
        }
    }

    /// What a commit should overwrite, and what name checks should ignore.
    private var replacementIdentityID: UUID? { committedIdentityID ?? enrollmentTarget.identityID }

    enum NavDirection { case forward, backward }
    /// Which way the step just changed — read by OnboardingNotchView to
    /// pick the scroll direction for the blur transition.
    private(set) var navDirection: NavDirection = .forward

    /// Entry point used by Face Lab's "Start Onboarding" button, and by `AppDelegate` at
    /// first launch and whenever the user tries to reach Settings before onboarding is done.
    ///
    /// - Parameter resumingAt: where a previously-quit first-run flow left off, or `nil`
    ///   to start fresh at `.intro`. `.permissions` is the one resumable step with a side
    ///   effect (live polling) that jumping straight past `advance()` would otherwise skip.
    /// - Parameter onFirstRunComplete: see the property of the same name.
    static func startFlow(resumingAt step: OnboardingStep? = nil, onFirstRunComplete: (() -> Void)? = nil) {
        let controller = OnboardingController()
        controller.pendingName = defaultName
        controller.onFirstRunComplete = onFirstRunComplete
        // A previous launch may have saved a face before quitting — re-enrolling replaces it.
        controller.committedIdentityID = AmysFaceIDSettings.shared.onboardingSavedFaceID
        if let step, step != .intro {
            controller.step = step
            if step == .permissions {
                controller.startPermissionsPolling()
            }
        }
        NotchOverlayController.shared.presentOnboarding(controller)
    }

    /// Entry point used by Settings' "Set up Face Unlock" / "Redo Face Enrollment" — presents
    /// the guided pose-capture plus naming step and saves directly once done.
    ///
    /// The Your Face page is still single-identity, so this keeps targeting
    /// `identities.first`: "redo" replaces it in place, or enrolls someone new.
    static func startEnrollmentOnly() {
        Task { @MainActor in
            guard await unlockForEnrollment(reason: tr("Authenticate to re-enroll your face")) else { return }
            let store = FaceEnrollmentStore.shared
            store.reloadIfUnlocked()
            let existing = store.identities.first
            present(
                target: existing.map { .replacing($0.id) } ?? .newIdentity,
                prefillName: existing?.name ?? defaultName
            )
        }
    }

    /// Entry point used by Face Lab's "Add Identity" — always enrolls a *new* person
    /// alongside whoever is already enrolled; name starts empty rather than `defaultName`.
    static func startAddIdentity() {
        Task { @MainActor in
            guard await unlockForEnrollment(reason: tr("Authenticate to enroll another face")) else { return }
            FaceEnrollmentStore.shared.reloadIfUnlocked()
            present(target: .newIdentity, prefillName: "")
        }
    }

    /// Entry point used by Face Lab's per-identity "Recapture" — replaces that identity's
    /// samples wholesale, keeping its id and enrollment date.
    static func startRecapture(of identity: FaceIdentity) {
        Task { @MainActor in
            guard await unlockForEnrollment(reason: tr("Authenticate to re-enroll this face")) else { return }
            FaceEnrollmentStore.shared.reloadIfUnlocked()
            present(target: .replacing(identity.id), prefillName: identity.name, look: FaceLook.look(ofName: identity.name))
        }
    }

    /// Entry point used by a face's "Also scan with" buttons in Settings. Scanning the same look again replaces it.
    static func startAddLook(_ look: FaceLook, for person: FaceIdentity) {
        Task { @MainActor in
            guard await unlockForEnrollment(reason: tr("Authenticate to scan your face")) else { return }
            let store = FaceEnrollmentStore.shared
            store.reloadIfUnlocked()
            let name = look.name(for: person.name)
            let existing = store.identities.first { $0.name == name }
            present(target: existing.map { .replacing($0.id) } ?? .newIdentity, prefillName: name, look: look)
        }
    }

    /// Enrollment-only flows persist as soon as naming is confirmed, so Touch ID has to
    /// happen up front — there's no later password step to unlock the session.
    private static func unlockForEnrollment(reason: String) async -> Bool {
        guard !SecureCredentialManager.isSessionUnlocked else { return true }
        do {
            try await Task.detached(priority: .userInitiated) {
                try await SecureCredentialManager.unlockSession(reason: reason)
            }.value
            return true
        } catch {
            return false
        }
    }

    private static func present(target: EnrollmentTarget, prefillName: String, look: FaceLook? = nil) {
        let controller = OnboardingController(isEnrollmentOnly: true, enrollmentTarget: target)
        controller.pendingName = prefillName
        controller.scanningLook = look
        NotchOverlayController.shared.presentOnboarding(controller)
    }

    /// Entry point used by Settings' "Change password" — presents only the password step,
    /// reusing the same field, validation and save path as first-run setup.
    ///
    /// No Touch ID prompt here: the only caller already has a live session, and
    /// `finish(password:)` re-asserts that anyway.
    static func startPasswordOnly() {
        Task { @MainActor in
            let controller = OnboardingController(isPasswordOnly: true)
            NotchOverlayController.shared.presentOnboarding(controller)
        }
    }

    /// Entry point used by `AppDelegate` at launch for users who completed onboarding
    /// before the security-notice step existed — a standalone replay of just that step, so
    /// they still see it once. Everything else is already done, so acknowledging it jumps
    /// straight to `.complete` (see `advance()`) rather than resuming the full flow.
    static func startPostUpdateNotice(onComplete: (() -> Void)? = nil) {
        let controller = OnboardingController(isPostUpdateNotice: true)
        controller.onFirstRunComplete = onComplete
        NotchOverlayController.shared.presentOnboarding(controller)
    }

    // MARK: - Panel sizing (read by NotchOverlayView)

    /// Read fresh off the preferred screen each time rather than cached, so it stays
    /// correct across a display change mid-flow.
    private var currentPanelStyle: NotchPanelStyle {
        NotchGeometry.preferredScreen().map(NotchGeometry.forScreen)?.style ?? .notch
    }

    var panelSize: CGSize { OnboardingMetrics.panelSize(for: step, style: currentPanelStyle) }
    var panelBottomRadius: CGFloat { OnboardingMetrics.panelBottomRadius(for: step) }

    // MARK: - Permissions

    private(set) var accessibilityGranted = false
    private(set) var cameraPermission: CameraPermissionState = .notDetermined
    var bothPermissionsGranted: Bool { accessibilityGranted && cameraPermission == .granted }

    private var permissionsPollTask: Task<Void, Never>?

    // MARK: - Enrollment

    /// Once the camera fades in, wait this long before capturing anything, so people get a
    /// moment to see themselves and settle. Detection (and its prompts) still run meanwhile.
    private let initialCaptureDelay: Duration = .milliseconds(500)
    /// The opening title stays alone on screen at least this long, while the
    /// camera spins up behind it.
    private let titleHoldDuration: Duration = .milliseconds(800)
    /// If the camera still hasn't produced a frame by then, reveal anyway rather than strand
    /// the user on the title.
    private let cameraRevealTimeout: Duration = .seconds(5)
    /// Shown alone at the start, then as the center instruction once the camera is up.
    private var centerInstruction: String { scanningLook?.scanInstruction ?? tr("Position your face in the frame") }

    // Enrollment distance — fixed, deliberately independent of the unlock "Detection
    // distance" setting so people can enroll from where they actually sit. Frames are
    // downscaled to 640px for recognition, so ~0.14 of frame width (~90px) is about the
    // smallest face that still fills ArcFace's 112px aligned crop without upscaling.
    // Two thresholds (hysteresis) so the box shrinking slightly mid-turn can't flicker
    // the "move closer" prompt.
    private let tooFarEnterWidth: Float = 0.085
    private let tooFarExitWidth: Float = 0.095

    /// Vision drops the face for the odd frame, mostly mid-turn. Gaps shorter than this are
    /// ignored so the ring doesn't blink off and motion tracking doesn't restart.
    private let faceLossGrace: Duration = .milliseconds(350)

    /// Which frames to keep, and how far around the ring we are.
    private var capture = EnrollmentCapture()

    private(set) var faceDetected = false
    /// Whether the last-seen face read as too small to enroll reliably — swaps the pose
    /// instruction for a "move closer" prompt while true.
    private(set) var isTooFar = false
    /// While center is uncaptured and the head is outside the center window, which way to
    /// correct — the only feedback center has, since it has no ring sector to point at.
    private(set) var centerCorrection: CenterCorrection?
    private(set) var enrollmentComplete = false

    enum CenterCorrection: Equatable {
        case turnRight, turnLeft, chinUp, chinDown

        var instruction: String {
            switch self {
            case .turnRight: return tr("Turn your head a little to the right")
            case .turnLeft: return tr("Turn your head a little to the left")
            case .chinUp: return tr("Raise your chin a little")
            case .chinDown: return tr("Lower your chin a little")
            }
        }
    }

    /// Sectors already captured — read by EnrollmentRingView to decide which
    /// ticks are lit.
    var capturedPoses: Set<EnrollmentPose> { capture.coveredPoses }
    /// The sector being asked for by name because progress has stalled.
    private(set) var hintedPose: EnrollmentPose?
    /// False during the opening title — text alone, centered — while the camera starts in
    /// the background. Flipping it slides the text down and fades the camera in.
    private(set) var cameraRevealed = false
    private var revealTask: Task<Void, Never>?

    /// Whether pose instructions should be visible in the enroll panel —
    /// false once enrollment completes, ahead of the checkmark sequence.
    private(set) var guideVisible = false
    /// Whether the camera preview should be visible — faded out as part of
    /// the camera-complete sequence.
    private(set) var cameraPreviewVisible = true
    /// Turns on a beat after `enrollmentComplete` — drives the ticks merging into a ring.
    private(set) var completionRingVisible = false
    /// Whether the completion checkmark should be drawing/shown.
    private(set) var showCheckmark = false

    /// Last frame with a usable face, for `faceLossGrace`.
    private var lastFaceAt: ContinuousClock.Instant?
    private var isProcessingFrame = false
    /// While scanning a masked look: when a mask with clear eyes above it was last seen.
    private var maskSeenAt: ContinuousClock.Instant = .now
    private var isMaskUnseen = false
    /// Set once in `beginEnrollment()` so only the very start is held back.
    private var captureReadyAt: ContinuousClock.Instant = .now

    private var centerCaptured: Bool { capture.neutral != nil }

    /// The tick ring only appears once center is captured — before that there's nothing
    /// for it to show.
    var ticksRevealed: Bool { centerCaptured }

    /// Copy shown under the camera: pose guidance, a closer-up prompt, or the
    /// completion line.
    var enrollmentInstruction: String {
        if enrollmentComplete { return tr("Face captured") }
        guard cameraRevealed else { return centerInstruction }
        if capture.isTooFarTurned { return tr("Ease back a little") }
        if isTooFar { return tr("Bring your face closer") }
        if capture.isMasked {
            return isMaskUnseen ? tr("Put your mask on\nand keep both eyes clear") : centerInstruction
        }
        guard centerCaptured else {
            return centerCorrection?.instruction ?? centerInstruction
        }
        return hintedPose?.hint ?? tr("Move your head slowly\nto complete the circle")
    }

    /// Where the head is currently turned, for the ring's live indicator.
    struct HeadTurn: Equatable {
        /// Compass angle (0 = up, clockwise) — same frame as `EnrollmentPose.compassAngle`.
        let angle: Double
        /// How far the turn has gone relative to the fill distance: 1 is exactly far
        /// enough, larger keeps growing (up to `maxProgress`) so a big turn reads as big.
        let progress: Double
        /// Past the "Too far" limit — the ring keeps pointing but tips the band red.
        let isExcessive: Bool

        static let maxProgress: Double = 1.8
    }

    /// Below this fraction of the fill distance the direction is mostly sensor noise.
    private let headTurnDeadzone: Double = 0.15

    /// Live head direction relative to the neutral pose, or `nil` when there's nothing to
    /// point at. `progress` hits 1 at the distance a sector needs. Stays on while the turn
    /// is too far (flagged, and pinned to full length) so the ring can show it in red.
    var headTurn: HeadTurn? {
        guard step == .enroll, !enrollmentComplete, faceDetected, !isTooFar,
              let turn = capture.turn(at: .now) else { return nil }

        let magnitude = Double((turn * turn).sum().squareRoot())
        guard magnitude > headTurnDeadzone else { return nil }

        let degrees = atan2(Double(turn.x), Double(turn.y)) * 180 / .pi
        let isExcessive = capture.isTooFarTurned
        return HeadTurn(
            angle: degrees < 0 ? degrees + 360 : degrees,
            progress: isExcessive ? HeadTurn.maxProgress : min(magnitude, HeadTurn.maxProgress),
            isExcessive: isExcessive
        )
    }

    private enum EnrollFrameOutcome: Sendable {
        case noFace
        case tooFar
        case face(DetectedFace)
    }

    /// Position in the first-run flow for the step indicator, or `nil` where it doesn't apply
    /// (single-step flows, the opening and closing screens, and the camera).
    var setupProgress: (index: Int, count: Int)? {
        let steps: [OnboardingStep] = [
            .permissions, .securityNotice, .preSetup, .selectCamera, .name, .password, .looks, .liveness, .animationStyle,
            .triggers,
        ]
        guard isFirstRunFlow, let index = steps.firstIndex(of: step) else { return nil }
        return (index, steps.count)
    }

    // MARK: - Naming

    /// Bound directly by `NameStepView`; pre-filled by whichever entry point started the flow.
    var pendingName: String = ""
    private(set) var nameError: String?

    /// Naming is the last input in an add/recapture flow, but only the
    /// halfway point of first-run setup, where the password still follows.
    var nameStepPrimaryTitle: String { isEnrollmentOnly ? tr("Save") : tr("Continue") }

    // MARK: - Password

    private(set) var passwordError: String?
    private(set) var isSavingPassword = false

    init(
        isEnrollmentOnly: Bool = false,
        isPasswordOnly: Bool = false,
        isPostUpdateNotice: Bool = false,
        enrollmentTarget: EnrollmentTarget = .newIdentity
    ) {
        self.isEnrollmentOnly = isEnrollmentOnly
        self.isPasswordOnly = isPasswordOnly
        self.isPostUpdateNotice = isPostUpdateNotice
        self.enrollmentTarget = enrollmentTarget
        observeFrames()
        if isEnrollmentOnly {
            step = .enroll
            // Deferred a tick for the same reason `advance()` defers it — see comment there.
            Task { @MainActor [weak self] in self?.beginEnrollment() }
        } else if isPasswordOnly {
            // No deferral needed: the password step starts nothing heavy.
            step = .password
        } else if isPostUpdateNotice {
            step = .securityNotice
        }
    }

    // MARK: - Navigation

    func advance() {
        navDirection = .forward
        let leavingStep = step
        withAnimation(OnboardingMetrics.stepAnimation) {
            if isPostUpdateNotice {
                // The only transition this flow has: notice seen, done.
                step = .complete
            } else {
                switch step {
                case .intro: step = .permissions
                case .permissions: step = .securityNotice
                case .securityNotice: step = .preSetup
                case .preSetup: step = .selectCamera
                case .selectCamera: step = .enroll
                case .enroll: break // advances automatically on completion
                case .name: break // handled by confirmName()
                case .password: break // handled by finish(password:)
                case .looks: step = .liveness
                case .liveness: step = .animationStyle
                case .animationStyle: step = .triggers
                case .triggers: step = .complete
                case .complete: break
                }
            }
        }
        if leavingStep == .permissions { stopPermissionsPolling() }
        switch step {
        case .permissions: startPermissionsPolling()
        case .enroll:
            // Deferred a tick so the heavy camera start doesn't land in the same runloop
            // turn as the panel-resize transition, stealing frames from the spring animation.
            Task { @MainActor [weak self] in self?.beginEnrollment() }
        case .complete where isPostUpdateNotice:
            AmysFaceIDSettings.shared.hasAcknowledgedSecurityNotice = true
            scheduleCompletionDismiss()
        case .complete where leavingStep == .triggers:
            scheduleCompletionDismiss()
        default: break
        }
    }

    /// "No thanks" on the post-update notice. Declining isn't a real option — the app
    /// requires acknowledgment before it'll run — so this quits rather than dismissing back
    /// into use.
    func declinePostUpdateNotice() {
        NSApp.terminate(nil)
    }

    /// Steps backward. The enroll close control also lands here: a retreat to pre-setup
    /// in the full setup flow, a cancel in add/recapture.
    func back() {
        navDirection = .backward
        // No earlier step to return to in the password-only flow — Back is a plain cancel.
        if isPasswordOnly {
            teardown()
            NotchOverlayController.shared.dismissOnboarding()
            return
        }
        switch step {
        case .enroll where isEnrollmentOnly:
            // Nothing precedes enrollment in add/recapture flows — Close is a cancel.
            teardown()
            NotchOverlayController.shared.dismissOnboarding()
        case .enroll where scanningLook != nil:
            camera.stop()
            returnToLooks()
        case .enroll:
            // Camera has to stop here; `.enroll` is the only step that owns it.
            resetEnrollmentState()
            camera.stop()
            withAnimation(OnboardingMetrics.stepAnimation) { step = .selectCamera }
        case .looks:
            // Password and face are already saved; confirming again updates them in
            // place (see `committedIdentityID`).
            isSavingPassword = false
            passwordError = nil
            withAnimation(OnboardingMetrics.stepAnimation) { step = .password }
        case .password:
            // Deliberately *without* resetting: samples and typed name survive so a typo
            // fix doesn't mean re-doing nine poses.
            nameError = nil
            withAnimation(OnboardingMetrics.stepAnimation) { step = .name }
        case .name where isEnrollmentOnly:
            // Nothing precedes naming in add/recapture flows — Back is a cancel.
            teardown()
            NotchOverlayController.shared.dismissOnboarding()
        case .name:
            // `.enroll` can't be resumed halfway, so backing past it discards the capture.
            resetEnrollmentState()
            withAnimation(OnboardingMetrics.stepAnimation) { step = .selectCamera }
        default:
            guard let previous = step.previous else { return }
            withAnimation(OnboardingMetrics.stepAnimation) { step = previous }
            if step == .permissions {
                startPermissionsPolling()
            }
        }
    }

    /// Note `pendingName` deliberately survives — no reason to make the user retype it.
    private func resetEnrollmentState() {
        EdgeLightController.shared.hide()
        nameError = nil
        capture = EnrollmentCapture()
        hintedPose = nil
        lastFaceAt = nil
        isTooFar = false
        isMaskUnseen = false
        centerCorrection = nil
        enrollmentComplete = false
        completionRingVisible = false
        revealTask?.cancel()
        revealTask = nil
        cameraRevealed = false
        guideVisible = false
        cameraPreviewVisible = true
        showCheckmark = false
        passwordError = nil
    }

    /// Lights the user's face when the room is too dark to scan it.
    @ObservationIgnored private var edgeLight = EdgeLightDecider(alreadyOn: false)

    private func beginEnrollment() {
        guard step == .enroll else { return }
        guideVisible = true
        cameraPreviewVisible = true
        showCheckmark = false
        capture = EnrollmentCapture(isMasked: scanningLook?.coversMouth == true)
        maskSeenAt = .now
        hintedPose = nil
        lastFaceAt = nil
        centerCorrection = nil
        cameraRevealed = false
        edgeLight = EdgeLightDecider(alreadyOn: EdgeLightController.shared.isShown)
        Task { await camera.start() }
        // First inference compiles the model; do it behind the title, not on the first pose.
        Task.detached(priority: .userInitiated) { [pipeline] in pipeline.warmUp() }

        // Title first, camera behind it; reveal once both the title has had its moment and
        // the camera is actually delivering frames (so it fades in live, not black).
        revealTask?.cancel()
        revealTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let startedAt = ContinuousClock.now
            try? await Task.sleep(for: titleHoldDuration)
            while !Task.isCancelled, camera.currentFrame == nil,
                  ContinuousClock.now - startedAt < cameraRevealTimeout {
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard !Task.isCancelled, step == .enroll, !enrollmentComplete else { return }
            cameraRevealed = true
            captureReadyAt = .now + initialCaptureDelay
            capture.beginCapture(at: captureReadyAt)
            revealTask = nil
        }
    }

    /// Tears down everything onboarding spun up: camera
    /// and permissions polling. Idempotent.
    func teardown() {
        // Onboarding's display override ends with onboarding; Face Unlock goes back to the "Display on" setting.
        NotchGeometry.onboardingScreenOverrideID = nil
        stopPermissionsPolling()
        revealTask?.cancel()
        revealTask = nil
        camera.stop()
        EdgeLightController.shared.hide()
    }

    // MARK: - Permissions

    private func startPermissionsPolling() {
        refreshPermissions()
        permissionsPollTask?.cancel()
        permissionsPollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self.refreshPermissions()
            }
        }
    }

    private func stopPermissionsPolling() {
        permissionsPollTask?.cancel()
        permissionsPollTask = nil
    }

    private func refreshPermissions() {
        accessibilityGranted = KeystrokeInjector.isAccessibilityTrusted()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: cameraPermission = .granted
        case .notDetermined: cameraPermission = .notDetermined
        default: cameraPermission = .denied
        }
    }

    private var hasPromptedAccessibility = false

    func grantAccessibility() {
        guard !hasPromptedAccessibility else {
            openSystemSettings(pane: "Privacy_Accessibility")
            return
        }
        hasPromptedAccessibility = true
        KeystrokeInjector.promptForAccessibility()
        refreshPermissions()
    }

    func grantCamera() {
        Task {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                refreshPermissions()
            } else {
                openSystemSettings(pane: "Privacy_Camera")
            }
        }
    }

    private func openSystemSettings(pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Camera selection

    /// Devices offered by the picker — refreshed when the step appears, since a camera
    /// can be plugged in after the app launched.
    private(set) var cameraDevices: [CameraDevice] = []

    func refreshCameraDevices() {
        cameraDevices = CameraDeviceCatalog.availableDevices()
    }

    /// Text shown inside the pill: the explicitly chosen device's name, or the resolved
    /// system default's name suffixed "(Default)" when nothing's been picked yet.
    var cameraSelectionLabel: String {
        if let id = AmysFaceIDSettings.shared.defaultCameraID,
           let device = cameraDevices.first(where: { $0.id == id }) {
            return device.name
        }
        guard let name = resolveDefaultCameraDevice()?.localizedName else { return tr("System default") }
        return tr("%@ (Default)", name)
    }

    /// Writes the pick straight into Settings — the same `defaultCameraID` the Camera
    /// settings page and `CameraDeviceCatalog.resolvedDevice()` read — then re-checks
    /// whether the panel should follow the built-in display.
    func selectCamera(id: String?) {
        AmysFaceIDSettings.shared.defaultCameraID = id
        applyDisplayPinForCameraSelection()
    }

    /// Keeps the onboarding panel on the MacBook's own screen while the built-in camera
    /// is selected (auto-resolved or explicitly chosen), and releases that otherwise. Only
    /// for the length of onboarding (`NotchGeometry.onboardingScreenOverrideID`, cleared in
    /// `teardown()`) — it never writes the user's "Display on" setting, so Face Unlock keeps
    /// using the main display (or whatever they pick) afterwards. Only meaningful with more
    /// than one screen connected — nothing to move on just one.
    /// Called whenever the pick changes and again when the step first appears, so an
    /// untouched system-default choice that happens to resolve to the built-in camera
    /// still moves the panel.
    func applyDisplayPinForCameraSelection() {
        guard NSScreen.screens.count > 1 else { return }
        let isBuiltIn = resolveSelectedCameraDevice()?.deviceType == .builtInWideAngleCamera
        if isBuiltIn {
            guard let builtInScreen = NSScreen.screens.first(where: { $0.isBuiltIn }) else { return }
            NotchGeometry.onboardingScreenOverrideID = builtInScreen.stableDisplayID
        } else {
            NotchGeometry.onboardingScreenOverrideID = nil
        }
    }

    private func resolveSelectedCameraDevice() -> AVCaptureDevice? {
        if let id = AmysFaceIDSettings.shared.defaultCameraID {
            return AVCaptureDevice(uniqueID: id)
        }
        return resolveDefaultCameraDevice()
    }

    /// Same fallback `CameraDeviceCatalog.resolvedDevice()` uses once no override applies.
    private func resolveDefaultCameraDevice() -> AVCaptureDevice? {
        CameraDeviceCatalog.fallbackDevice()
    }

    // MARK: - Guided enrollment

    private func observeFrames() {
        withObservationTracking {
            _ = camera.currentFrame
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeFrames()
                await self?.processEnrollFrame()
            }
        }
    }

    private func processEnrollFrame() async {
        guard step == .enroll, !enrollmentComplete, !isProcessingFrame,
              let cameraFrame = camera.currentFrame else { return }
        isProcessingFrame = true
        defer { isProcessingFrame = false }
        EdgeLightController.shared.showIfDark(cameraFrame.image, decider: &edgeLight)

        let minimumWidth = isTooFar ? tooFarExitWidth : tooFarEnterWidth
        let image = cameraFrame.image
        let outcome = await Task.detached(priority: .userInitiated) {
            guard let faces = try? FaceDetector.detectFaces(in: image),
                  let face = FaceRecognitionPipeline.largestFace(in: faces) else {
                return EnrollFrameOutcome.noFace
            }
            return Float(face.normalizedBoundingBox.width) < minimumWidth ? .tooFar : .face(face)
        }.value
        guard step == .enroll, !enrollmentComplete else { return }

        let now = ContinuousClock.now
        switch outcome {
        case .noFace:
            loseFace(at: now)
        case .tooFar:
            capture.loseFace()
            centerCorrection = nil
            faceDetected = true
            isTooFar = true
        case .face(let face):
            isTooFar = false
            guard let yaw = face.yaw ?? (capture.isMasked ? 0 : nil), let pitch = face.pitch ?? (capture.isMasked ? 0 : nil) else {
                loseFace(at: now)
                return
            }
            faceDetected = true
            lastFaceAt = now
            capture.track(yaw: yaw, pitch: pitch, at: now)
            centerCorrection = centerCaptured || capture.isMasked ? nil : centerCorrectionDirection()
            hintedPose = capture.stalledPose(at: now)
            await captureSample(of: face, in: cameraFrame, at: now)
        }
    }

    private func loseFace(at now: ContinuousClock.Instant) {
        if let lastFaceAt, now - lastFaceAt < faceLossGrace { return }
        capture.loseFace()
        centerCorrection = nil
        faceDetected = false
        isTooFar = false
    }

    /// Embeds this frame's face if it would help, and lights the ring when it does. The
    /// embedder only runs on frames worth keeping, which leaves the rest of the time to
    /// tracking the head — that's what keeps the ring in step with it.
    private func captureSample(of face: DetectedFace, in frame: CameraFrame, at now: ContinuousClock.Instant) async {
        // Detection above still ran; only capture is held back — during the title, and for
        // a moment after the camera appears.
        guard cameraRevealed, now >= captureReadyAt,
              let pose = capture.wantedPose(quality: face.quality, at: now),
              let yaw = capture.yaw, let pitch = capture.pitch else { return }

        let pipeline = self.pipeline
        if capture.isMasked {
            let embedding = await Task.detached(priority: .userInitiated) { pipeline.maskedEmbedding(of: face, in: frame) }.value
            guard step == .enroll, !enrollmentComplete, capture.isMasked else { return }
            guard let embedding else {
                if now - maskSeenAt > .seconds(2) { isMaskUnseen = true }
                return
            }
            maskSeenAt = now
            isMaskUnseen = false
            await keep(EnrollmentCapture.Sample(
                embedding: embedding, pose: pose, quality: face.quality,
                capturedAt: Date(), yaw: yaw, pitch: pitch, isCovered: true, isEyeAligned: true
            ), at: now)
            return
        }
        let outcome = await Task.detached(priority: .userInitiated) { () -> (FaceRecognitionResult, Bool)? in
            guard let result = try? pipeline.recognize(face, in: frame.image, camera: frame) else { return nil }
            return (result, pipeline.isCovered(result))
        }.value
        // Only a 5-point alignment is reliably canonical; a 2-point/padded-crop fallback
        // isn't accepted toward enrollment.
        guard step == .enroll, !enrollmentComplete, let (result, isCovered) = outcome, result.alignmentTier == .fivePoint else { return }

        await keep(EnrollmentCapture.Sample(
            embedding: result.embedding, pose: pose, quality: result.quality,
            capturedAt: Date(), yaw: yaw, pitch: pitch, isCovered: isCovered
        ), at: now)
    }

    private func keep(_ sample: EnrollmentCapture.Sample, at now: ContinuousClock.Instant) async {
        guard capture.add(sample, at: now) else { return }
        centerCorrection = nil
        hintedPose = nil
        if AmysFaceIDSettings.shared.hapticFeedbackEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if capture.isComplete { await finishEnrollment() }
    }

    /// Which way to nudge the head back into the center window, by the larger overshoot.
    private func centerCorrectionDirection() -> CenterCorrection? {
        guard let yaw = capture.yaw, let pitch = capture.pitch else { return nil }
        let yawOvershoot = abs(yaw) / EnrollmentCapture.centerYawWindow
        let pitchOvershoot = abs(pitch) / EnrollmentCapture.centerPitchWindow
        guard max(yawOvershoot, pitchOvershoot) > 1 else { return nil }
        if yawOvershoot >= pitchOvershoot {
            return yaw > 0 ? .turnRight : .turnLeft
        }
        return pitch > 0 ? .chinUp : .chinDown
    }

    /// Runs the camera-complete sequence (instructions fade, preview fades, checkmark
    /// draws) then auto-advances to naming. Samples stay in memory here.
    private func finishEnrollment() async {
        // Capture and the live indicator stop now; the finish animation waits a beat so the
        // last pose registers before everything changes.
        enrollmentComplete = true
        try? await Task.sleep(for: .seconds(OnboardingMetrics.completionBuffer))
        completionRingVisible = true
        try? await Task.sleep(for: .seconds(OnboardingMetrics.guideOverlayFadeOut))

        cameraPreviewVisible = false
        try? await Task.sleep(for: .seconds(OnboardingMetrics.previewFadeOut))

        try? await Task.sleep(for: .seconds(OnboardingMetrics.checkmarkDelay))
        showCheckmark = true

        let elapsed = OnboardingMetrics.completionBuffer + OnboardingMetrics.guideOverlayFadeOut
            + OnboardingMetrics.previewFadeOut + OnboardingMetrics.checkmarkDelay
        let remaining = max(OnboardingMetrics.cameraCompleteToNameDelay - elapsed, 0)
        try? await Task.sleep(for: .seconds(remaining))

        camera.stop()
        EdgeLightController.shared.hide()

        navDirection = .forward
        if let look = scanningLook {
            finishLook(look)
            return
        }
        withAnimation(OnboardingMetrics.stepAnimation) { step = .name }
    }

    // MARK: - Looks

    /// Scans another look from the setup step. It has to be worn already, since capture starts as soon as a face shows.
    func scanLook(_ look: FaceLook) {
        guard step == .looks else { return }
        lookError = nil
        plainCapture = capture
        resetEnrollmentState()
        scanningLook = look
        navDirection = .forward
        withAnimation(OnboardingMetrics.stepAnimation) { step = .enroll }
        Task { @MainActor [weak self] in self?.beginEnrollment() }
    }

    /// Named after its person, so a look needs no naming step.
    private func finishLook(_ look: FaceLook) {
        if isEnrollmentOnly {
            // Lands on the naming step only if saving failed, which is where the reason shows.
            step = .name
            confirmName()
            return
        }
        let name = look.name(for: pendingName.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            store.reloadIfUnlocked()
            try store.commitEnrollment(
                replacing: store.identities.first { $0.name == name }?.id,
                name: name, samples: capturedSamples, embedder: pipeline.embedder
            )
            savedLooks.insert(look)
        } catch {
            lookError = error.localizedDescription
        }
        returnToLooks()
    }

    private func returnToLooks() {
        resetEnrollmentState()
        if let plainCapture { capture = plainCapture }
        plainCapture = nil
        withAnimation(OnboardingMetrics.stepAnimation) { step = .looks }
        scanningLook = nil
    }

    private var capturedSamples: [FaceSample] {
        capture.allSamples.map {
            FaceSample(
                embedding: $0.embedding, pose: $0.pose.name, capturedAt: $0.capturedAt, quality: $0.quality,
                isCovered: $0.isCovered, isEyeAligned: $0.isEyeAligned
            )
        }
    }

    // MARK: - Naming

    /// Confirms the naming step. In an enrollment-only flow the session is already
    /// unlocked, so this is also the commit point. In the full setup flow nothing can be
    /// written yet — see `finish(password:)`.
    func confirmName() {
        let trimmed = pendingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            nameError = tr("Enter a name.")
            return
        }
        // Skipped silently in the full setup flow, where the store is still locked and
        // `identities` is unreadable, not empty. `finish(password:)` re-checks once open.
        guard !store.nameIsTaken(trimmed, excluding: replacementIdentityID) else {
            nameError = tr("A face named \"%@\" is already enrolled.", trimmed)
            return
        }
        nameError = nil

        guard isEnrollmentOnly else {
            navDirection = .forward
            withAnimation(OnboardingMetrics.stepAnimation) { step = .password }
            return
        }

        store.reloadIfUnlocked()
        do {
            try commitEnrollment(name: trimmed)
        } catch {
            // Realistically a session that lapsed between the entry point's Touch ID
            // prompt and now. Stay on this step rather than showing "You're all set"
            // over a save that didn't happen.
            nameError = error.localizedDescription
            return
        }
        navDirection = .forward
        withAnimation(OnboardingMetrics.stepAnimation) { step = .complete }
        scheduleCompletionDismiss()
    }

    /// The single place guided-enrollment samples are persisted. Requires an
    /// unlocked session; in the full setup flow that only exists once
    /// `finish(password:)` has called `SecureCredentialManager.unlockSession`.
    private func commitEnrollment(name: String) throws {
        let committed = try store.commitEnrollment(
            replacing: replacementIdentityID,
            name: name,
            samples: capturedSamples,
            embedder: pipeline.embedder
        )
        if let committed { committedIdentityID = committed.id }
    }

    /// Only a pre-fill for the first-run flow's naming step — never the
    /// stored name, which the user now always chooses themselves.
    static let defaultName: String = {
        let name = NSFullUserName()
        return name.isEmpty ? tr("Owner") : name
    }()

    // MARK: - Password

    func finish(password: String) async -> Bool {
        // The default Confirm button and the SecureField's Return handler can
        // arrive back-to-back. Keep password replacement and any enrollment
        // commit single-flight even before SwiftUI has redrawn the disabled UI.
        guard !isSavingPassword else { return false }
        let trimmed = password
        guard !trimmed.isEmpty else {
            passwordError = tr("Enter a password.")
            return false
        }
        isSavingPassword = true
        // On success the flag stays set until the password step is shown again (see
        // `back()`): clearing it here would flip the outgoing button from "Saving…" back
        // to an enabled "Confirm" while it is still sliding out.
        var didSucceed = false
        defer { if !didSucceed { isSavingPassword = false } }

        do {
            try await Task.detached(priority: .userInitiated) {
                try await SecureCredentialManager.unlockSession(reason: tr("Set up Amys_FaceID"))
            }.value

            // Only now that the session key exists can samples be encrypted and saved.
            // Empty in the password-only flow, which shares this method.
            store.reloadIfUnlocked()
            if !capture.allSamples.isEmpty {
                let name = pendingName.trimmingCharacters(in: .whitespacesAndNewlines)
                // The naming step couldn't run this check while the store was locked.
                guard !store.nameIsTaken(name, excluding: replacementIdentityID) else {
                    nameError = tr("A face named \"%@\" is already enrolled.", name)
                    navDirection = .backward
                    withAnimation(OnboardingMetrics.stepAnimation) { step = .name }
                    return false
                }
                try commitEnrollment(name: name)
            }

            try await Task.detached(priority: .userInitiated) {
                guard var bytes = trimmed.data(using: .utf8) else {
                    throw SecureCredentialError.emptyPassword
                }
                defer { bytes.resetBytes(in: 0..<bytes.count) }
                try SecureCredentialManager.savePassword(bytes)
            }.value
            passwordError = nil
            didSucceed = true
            navDirection = .forward
            // First-run setup still has choices to make; "Change password"
            // from Settings is done here.
            if isFirstRunFlow {
                withAnimation(OnboardingMetrics.stepAnimation) { step = .looks }
            } else {
                withAnimation(OnboardingMetrics.stepAnimation) { step = .complete }
                scheduleCompletionDismiss()
            }
            return true
        } catch {
            passwordError = error.localizedDescription
            return false
        }
    }

    /// The "You're all set" screen has no controls — it dismisses itself, then hands off
    /// to `onFirstRunComplete` once the notch is gone, for first-run and the post-update
    /// notice alike.
    private func scheduleCompletionDismiss() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(OnboardingMetrics.completeScreenDismissDelay))
            guard let self else { return }
            let shouldFireCompletion = self.isFirstRunFlow || self.isPostUpdateNotice
            let onComplete = self.onFirstRunComplete
            self.teardown()
            NotchOverlayController.shared.dismissOnboarding()
            if shouldFireCompletion {
                onComplete?()
            }
        }
    }
}
