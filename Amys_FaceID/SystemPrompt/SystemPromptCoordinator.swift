//
//  SystemPromptCoordinator.swift
//  Amys_FaceID
//
//  Offers face recognition on macOS's password dialogs (installing software, changing protected settings…). A small button
//  appears under the dialog; nothing is scanned or typed until it's clicked. That click matters: these dialogs grant admin
//  rights and any app can raise one, so merely sitting in front of the Mac must never be enough to approve it.
//

import AppKit
import Observation
import SwiftUI

@Observable
@MainActor
final class SystemPromptCoordinator {
    enum State: Equatable {
        case ready, scanning, filled
        case failed(String)
    }

    private(set) var state: State = .ready

    private let faceUnlock: FaceUnlockCoordinator
    private let camera = CameraManager()
    @ObservationIgnored private var prompt: SystemPasswordPrompt?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var failedAttempts = 0

    private let pollInterval: Duration = .seconds(1)
    private let scanDuration: Duration = .seconds(8)
    private let wrongFaceGrace: Duration = .seconds(2)
    /// After this many misses the button goes away until a new dialog appears.
    private let maximumAttempts = 3

    init(faceUnlock: FaceUnlockCoordinator) {
        self.faceUnlock = faceUnlock
        followSetting()
    }

    /// Watches only while the option is on. `withObservationTracking` fires once, so it re-subscribes each time.
    private func followSetting() {
        let isOn = withObservationTracking {
            AmysFaceIDSettings.shared.fillsSystemPrompts
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followSetting() }
        }
        watchTask?.cancel()
        watchTask = nil
        guard isOn else {
            update(nil)
            return
        }
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.pollInterval else { return }
                let found = self?.canOffer == true
                    ? await Task.detached(priority: .utility) { SystemPasswordPrompt.current() }.value
                    : nil
                guard !Task.isCancelled else { return }
                self?.update(found)
                try? await Task.sleep(for: interval, tolerance: .milliseconds(300))
            }
        }
    }

    private var canOffer: Bool {
        SecureCredentialManager.isSessionUnlocked
            && KeystrokeInjector.isAccessibilityTrusted()
            && !LockMonitor.isScreenActuallyLocked()
            && faceUnlock.placesMonitor.allowsUnlock
            && !FaceEnrollmentStore.shared.activeIdentities.isEmpty
    }

    private func update(_ found: SystemPasswordPrompt?) {
        if found?.windowID != prompt?.windowID {
            cancelScan()
            state = .ready
            failedAttempts = 0
        }
        prompt = found
        guard let found, failedAttempts < maximumAttempts else {
            panel?.orderOut(nil)
            return
        }
        showPanel(below: found.bounds)
    }

    // MARK: - Scanning

    func scan() {
        guard let prompt, state != .scanning, state != .filled, canOffer else { return }
        state = .scanning
        scanTask = Task { [weak self] in
            guard let self else { return }
            let failure = await self.recognize()
            self.camera.stop()
            EdgeLightController.shared.hide()
            guard !Task.isCancelled, self.prompt?.windowID == prompt.windowID else { return }
            if let failure {
                self.fail(failure)
                return
            }
            do {
                try await Task.detached(priority: .userInitiated) { try prompt.fill() }.value
                self.state = .filled
            } catch {
                self.fail(tr("Couldn't fill this in"))
            }
        }
    }

    private func fail(_ message: String) {
        failedAttempts += 1
        state = .failed(message)
    }

    private func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        camera.stop()
        EdgeLightController.shared.hide()
    }

    /// - Returns: `nil` once a live, enrolled face is confirmed, otherwise why it wasn't. Liveness is always on and always
    ///   Heavy here, whatever the lock screen uses: a photo must not be able to approve an admin request.
    private func recognize() async -> String? {
        await camera.start()
        if camera.errorMessage != nil { return tr("Camera unavailable") }

        let pipeline = faceUnlock.pipeline
        let liveness = LivenessAnalyzer()
        liveness.modeProvider = { .heavy }
        let deadline = ContinuousClock.now + scanDuration
        var isLive = false
        var sawFace = false
        var wrongFaceSince: ContinuousClock.Instant?
        var lastBox: CGRect?
        var lastFrameID: UInt64?
        var edgeLight = EdgeLightDecider(alreadyOn: EdgeLightController.shared.isShown)

        while ContinuousClock.now < deadline, !Task.isCancelled {
            guard let frame = camera.currentFrame, frame.id != lastFrameID else {
                try? await Task.sleep(for: .milliseconds(20))
                continue
            }
            lastFrameID = frame.id
            EdgeLightController.shared.showIfDark(frame.image, decider: &edgeLight)
            let previousBox = lastBox
            let people = FaceEnrollmentStore.shared.activeIdentities
            let threshold = faceUnlock.matchThreshold
            let outcome = await Task.detached(priority: .userInitiated) { () -> (FaceRecognitionResult, LivenessFrame)? in
                guard let result = try? pipeline.recognize(in: frame.image, preferNear: previousBox) else { return nil }
                let crop = CameraManager.renderCrop(from: frame, imageRect: result.face.boundingBox)
                return (result, LivenessFeatureExtractor.extract(from: result, frame: frame.image, faceCrop: crop, using: pipeline.embedder) {
                    pipeline.isKnownInMask($0, among: people, threshold: threshold)
                })
            }.value
            guard let (result, livenessFrame) = outcome else {
                // Whoever comes back into view has to prove they're live again.
                lastBox = nil
                wrongFaceSince = nil
                isLive = false
                liveness.reset()
                continue
            }
            sawFace = true
            lastBox = result.face.normalizedBoundingBox

            switch liveness.observe(livenessFrame).decision {
            case .denied: return tr("Couldn't confirm a live face")
            case .confirmed: isLive = true
            case .pending: break
            }

            let matched = await pipeline.match(
                result, in: frame.image, against: FaceEnrollmentStore.shared.activeIdentities, threshold: faceUnlock.matchThreshold
            )
            if matched.identity != nil {
                wrongFaceSince = nil
                if isLive { return canOffer ? nil : tr("Not available right now") }
            } else {
                let since = wrongFaceSince ?? .now
                wrongFaceSince = since
                if ContinuousClock.now - since >= wrongFaceGrace { return tr("Face not recognized") }
            }
        }
        return sawFace ? tr("Blink or move a little, then retry") : tr("No face found")
    }

    // MARK: - Panel

    private static let panelSize = CGSize(width: 260, height: 52)

    /// Non-activating, so clicking it leaves the system dialog focused.
    private func showPanel(below bounds: CGRect) {
        let panel = self.panel ?? {
            let panel = NSPanel(
                contentRect: CGRect(origin: .zero, size: Self.panelSize),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.contentView = NSHostingView(rootView: SystemPromptButton(coordinator: self))
            self.panel = panel
            return panel
        }()
        // Window list coordinates run down from the top of the primary screen; AppKit's run up from its bottom.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let origin = CGPoint(
            x: bounds.midX - Self.panelSize.width / 2,
            y: primaryHeight - bounds.maxY - 8 - Self.panelSize.height
        )
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

struct SystemPromptButton: View {
    let coordinator: SystemPromptCoordinator
    @State private var isHovering = false

    private var label: String {
        switch coordinator.state {
        case .ready: return tr("Use Face")
        case .scanning: return tr("Look at the camera and blink")
        case .filled: return tr("Done")
        case .failed(let reason): return reason
        }
    }

    /// `nil` shows the mochi.
    private var icon: String? {
        switch coordinator.state {
        case .ready, .scanning: return nil
        case .filled: return "checkmark.circle.fill"
        case .failed: return "arrow.clockwise"
        }
    }

    var body: some View {
        Button { coordinator.scan() } label: {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(coordinator.state == .filled ? AmysFaceIDTheme.capture : AmysFaceIDTheme.statusDenied)
                } else {
                    MochiView(isActive: coordinator.state == .scanning).frame(width: 26, height: 26)
                }
                Text(label)
                    .font(AmysFaceIDTheme.Font.button)
                    .foregroundStyle(AmysFaceIDTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background(isHovering ? AmysFaceIDTheme.surfaceRaised : AmysFaceIDTheme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.25), value: coordinator.state)
    }
}
