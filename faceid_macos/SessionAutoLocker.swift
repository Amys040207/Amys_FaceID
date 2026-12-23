//
//  SessionAutoLocker.swift
//  faceid_macos
//
//  Enforces `FaceIDMacOSSettings.autoLockInterval`: re-locks the session once idle past the user's chosen limit.
//

import Foundation
import AppKit
import UserNotifications

@MainActor
final class SessionAutoLocker {
    private let pocController: POCController
    private var timer: Timer?

    /// Coarse on purpose — the shortest selectable limit is a full day, and the decision compares timestamps, not ticks.
    private let checkInterval: TimeInterval = 5 * 60

    init(pocController: POCController) {
        self.pocController = pocController
        // `.common` so the countdown keeps being checked during tracking runloop modes (an open menu, a drag).
        let timer = Timer(timeInterval: checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.evaluate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Also evaluate on wake: no timer fires during sleep, but the elapsed time still counts as idle once compared.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.evaluate() }
        }

        evaluate()
    }

    deinit {
        timer?.invalidate()
    }

    /// Routed through `POCController.lockSession()` rather than `SecureCredentialManager` directly, so the Settings UI's
    /// `isSessionUnlocked` flag doesn't go stale.
    func evaluate() {
        guard SecureCredentialManager.isSessionUnlocked,
              let lastActivityAt = SecureCredentialManager.lastActivityAt
        else { return }

        // A "Never" preference still loses the in-memory session key on app
        // relaunch; it only disables the idle-timeout lock while faceid_macos runs.
        guard let idleLimit = FaceIDMacOSSettings.shared.autoLockInterval.duration else { return }
        guard Date().timeIntervalSince(lastActivityAt) >= idleLimit else { return }

        pocController.lockSession()
        Self.postAutoLockNotice()
    }

    nonisolated static let noticeIdentifier = "faceid_macos.autoLockNotice"

    /// Without this, faceid_macos just silently stops working once the idle limit passes. The menu bar dot is easy to miss, so say
    /// so explicitly. `requestAuthorization` only prompts the first time; afterwards it reports the stored answer.
    private static func postAutoLockNotice() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = tr("faceid_macos turned off")
            content.body = tr("It locked after being idle. Click to turn it back on with Touch ID.")
            center.add(UNNotificationRequest(identifier: noticeIdentifier, content: content, trigger: nil))
        }
    }
}
