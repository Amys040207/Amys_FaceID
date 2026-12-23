//
//  AppEnvironment.swift
//  faceid_macos
//
//  Owns app-wide, long-lived controllers so Settings pages share one instance instead of racing duplicates.
//

import Foundation
import Observation

@Observable
@MainActor
final class AppEnvironment {
    let pocController = POCController()
    let faceUnlockCoordinator: FaceUnlockCoordinator
    /// Held for the same reason as the auto-locker: it owns the loop watching for password dialogs.
    let systemPromptCoordinator: SystemPromptCoordinator
    /// Held for the same reason: it owns the loop that notices the owner has left.
    let walkAwayLocker: WalkAwayLocker
    /// Held, not just constructed — owns a repeating timer that would silently stop enforcing auto-lock if deallocated.
    let sessionAutoLocker: SessionAutoLocker
    /// Constructed here (not started) so the About page and `AppDelegate` share one instance; `AppDelegate` calls `updater.start()`.
    let updater = UpdaterController()
    /// Re-checks Camera/Accessibility for the app's whole life; feeds the Settings banner and the menu bar error state.
    let permissionMonitor = PermissionMonitor()
    /// Places gate. Shared by the coordinator (which reads it before arming), the Places page, and the menu bar.
    let placesMonitor = PlacesMonitor()

    /// Revealed by tapping the app icon 5 times on the About page. Plain in-memory `var` so it resets on every relaunch.
    var isDebugSectionRevealed = false

    init() {
        faceUnlockCoordinator = FaceUnlockCoordinator(pocController: pocController, placesMonitor: placesMonitor)
        systemPromptCoordinator = SystemPromptCoordinator(faceUnlock: faceUnlockCoordinator)
        _ = VisitorLog.shared // starts its daily clean-up
        walkAwayLocker = WalkAwayLocker(faceUnlock: faceUnlockCoordinator)
        sessionAutoLocker = SessionAutoLocker(pocController: pocController)
    }
}
