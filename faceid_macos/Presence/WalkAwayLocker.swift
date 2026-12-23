//
//  WalkAwayLocker.swift
//  faceid_macos
//
//  Locks the Mac once its owner has left. After a while with no mouse or keyboard use it takes one short look through the
//  camera and locks unless it sees them. Off by default: the camera light comes on for every look.
//

import AppKit
import Observation

@MainActor
final class WalkAwayLocker {
    private let faceUnlock: FaceUnlockCoordinator
    private let camera = CameraManager()
    private var watchTask: Task<Void, Never>?

    /// Long enough for the camera to warm up and for someone looking down to look back up.
    private let lookDuration: Duration = .seconds(5)
    /// A camera image darker than this says nothing about who is there.
    private let darkLuma = 0.05
    /// Turned further than this, a face is too side-on to compare — someone reading a second screen, say.
    private let comparableYaw: Float = 0.45

    init(faceUnlock: FaceUnlockCoordinator) {
        self.faceUnlock = faceUnlock
        followSettings()
    }

    /// Runs only while the option is on. `withObservationTracking` fires once, so it re-subscribes each time.
    private func followSettings() {
        let (isOn, minutes) = withObservationTracking {
            (FaceIDMacOSSettings.shared.locksWhenAway, FaceIDMacOSSettings.shared.awayMinutes)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followSettings() }
        }
        watchTask?.cancel()
        watchTask = nil
        camera.stop()
        guard isOn else { return }
        watchTask = Task { [weak self] in await self?.watch(limit: TimeInterval(minutes * 60)) }
    }

    /// Sleeps until the idle limit could next be reached rather than polling for it.
    private func watch(limit: TimeInterval) async {
        var lastLook = Date.distantPast
        while !Task.isCancelled {
            let unused = min(Self.secondsSinceInput(), Date().timeIntervalSince(lastLook))
            guard unused >= limit else {
                try? await Task.sleep(for: .seconds(max(limit - unused, 1)), tolerance: .seconds(2))
                continue
            }
            lastLook = Date()
            guard canLook else { continue }
            let isHere = await ownerIsHere(limit: limit)
            camera.stop()
            guard !Task.isCancelled, isHere == false, canLook, Self.secondsSinceInput() >= limit else { continue }
            await ScreenLocker.lock()
        }
    }

    private var canLook: Bool {
        !LockMonitor.isScreenActuallyLocked()
            && CGDisplayIsAsleep(CGMainDisplayID()) == 0
            && NotchOverlayController.shared.phase == .closed
    }

    /// `nil` when the camera can't tell.
    private func ownerIsHere(limit: TimeInterval) async -> Bool? {
        await camera.start()
        guard camera.errorMessage == nil else { return nil }

        let pipeline = faceUnlock.pipeline
        let deadline = ContinuousClock.now + lookDuration
        var lastFrameID: UInt64?
        var brightest = 0.0
        while ContinuousClock.now < deadline, !Task.isCancelled {
            guard Self.secondsSinceInput() >= limit else { return true }
            guard let frame = camera.currentFrame, frame.id != lastFrameID else {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            lastFrameID = frame.id
            let (luma, faces) = await Task.detached(priority: .utility) {
                (EdgeLightController.averageLuma(of: frame.image), (try? FaceDetector.detectFaces(in: frame.image)) ?? [])
            }.value
            brightest = max(brightest, luma)

            // Read each time: faces can only be compared while the session is on.
            let identities = FaceEnrollmentStore.shared.activeIdentities
            for face in faces {
                if identities.isEmpty || abs(face.yaw ?? 0) > comparableYaw { return true }
                guard let result = await Task.detached(priority: .utility, operation: { try? pipeline.recognize(face, in: frame.image) }).value
                else { continue }
                let match = await pipeline.match(result, in: frame.image, against: identities, threshold: faceUnlock.matchThreshold)
                if match.identity != nil { return true }
            }
            // A few looks a second are plenty.
            try? await Task.sleep(for: .milliseconds(200))
        }
        return brightest < darkLuma ? nil : false
    }

    private static func secondsSinceInput() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }
}

enum ScreenLocker {
    /// macOS has no public call for this. The system's own function first, then the Lock Screen shortcut (⌃⌘Q) if a
    /// macOS update ever removes it.
    static func lock() async {
        typealias LockNow = @convention(c) () -> Int32
        if let framework = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let symbol = dlsym(framework, "SACLockScreenImmediate") {
            _ = unsafeBitCast(symbol, to: LockNow.self)()
            try? await Task.sleep(for: .seconds(1))
            if LockMonitor.isScreenActuallyLocked() { return }
        }
        let qKey: CGKeyCode = 12
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: qKey, keyDown: isDown)
            event?.flags = [.maskCommand, .maskControl]
            event?.post(tap: .cghidEventTap)
        }
    }
}
