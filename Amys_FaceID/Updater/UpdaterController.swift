//
//  UpdaterController.swift
//  Amys_FaceID
//
//  Thin wrapper around Sparkle's `SPUUpdater`: the app says when there's a new version, and one click does the rest.
//  Split into two types because Sparkle's `@objc` delegate protocols need an `NSObject` conformer, which doesn't mix with
//  `@Observable`: `UpdaterController` is what the app touches; `UpdatePresentationDelegate` only relays Sparkle's show/hide callbacks.
//

import AppKit
import Observation
import os
import Sparkle

@Observable
@MainActor
final class UpdaterController {
    /// Only the downloadable build has a feed: tools/build_release.sh adds it. Replacing a build signed in Xcode with that one would
    /// lose its Keychain items, so there the updater stays off and the About page hides its rows.
    static let isConfigured = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil

    private let updater: SPUUpdater
    private let presentationDelegate = UpdatePresentationDelegate()

    /// Mirrors `SPUUpdater.canCheckForUpdates` (KVO-only on Sparkle's side, hence the manual observation below).
    private(set) var canCheckForUpdates = false
    private var canCheckForUpdatesObservation: NSKeyValueObservation?

    /// Forwards straight to Sparkle rather than keeping a second stored copy — Sparkle already persists this itself under the
    /// same `UserDefaults` suite `AmysFaceIDSettings` uses.
    var automaticallyChecksForUpdates: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }

    /// True while Sparkle is showing anything, so `AppDelegate.windowWillClose` doesn't drop the Dock icon to `.accessory` mid-update.
    var isPresentingUpdateUI: Bool { presentationDelegate.isPresentingUpdateUI }

    init() {
        // Not started here: `start()` is called explicitly from `AppDelegate.applicationDidFinishLaunching` instead,
        // matching how the rest of `AppEnvironment`'s controllers are wired.
        updater = SPUUpdater(
            hostBundle: .main, applicationBundle: .main,
            userDriver: OneClickUserDriver(hostBundle: .main, delegate: presentationDelegate), delegate: nil
        )

        // Bridges KVO (not Observation-compatible) to the `@Observable` stored property SwiftUI tracks. Hopped through
        // `Task { @MainActor in }` since the KVO closure itself carries no actor isolation the compiler can see.
        canCheckForUpdatesObservation = updater.observe(
            \.canCheckForUpdates, options: [.initial, .new]
        ) { updater, _ in
            // `[weak self]` captured on the Task's closure, not the outer KVO one — Swift 6 flags the latter as unsafe.
            let value = updater.canCheckForUpdates
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = value
            }
        }
    }

    func start() {
        guard Self.isConfigured else { return }
        do {
            try updater.start()
        } catch {
            Logger(subsystem: "com.amys040207.faceid-macos", category: "updater")
                .error("Couldn't start: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// User-initiated "Check for Updates" — shows Sparkle's standard progress UI.
    func checkForUpdates() {
        updater.checkForUpdates()
    }
}

private final class OneClickUserDriver: SPUStandardUserDriver {
    /// "Install Update" was already the answer: no second question once the download is there.
    override func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        reply(.install)
    }

    /// Without a Dock icon, Sparkle leaves the news behind the other windows. Bring it up, without taking the keyboard.
    override func showUpdateFound(
        with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        super.showUpdateFound(with: appcastItem, state: state, reply: reply)
        guard !state.userInitiated else { return }
        NSApp.windows.first { $0.windowController.map { NSStringFromClass(type(of: $0)) } == "SUUpdateAlert" }?.orderFrontRegardless()
    }
}

/// Receives Sparkle's show/hide callbacks to (a) bring the app forward when it's currently `.accessory`/windowless, and
/// (b) expose `isPresentingUpdateUI`. Only the three methods needed here are implemented; the rest of the protocol is optional.
@MainActor
private final class UpdatePresentationDelegate: NSObject, SPUStandardUserDriverDelegate {
    private(set) var isPresentingUpdateUI = false

    /// Fires before any modal alert, including the plain "You're up to date" sheet from a manual check.
    func standardUserDriverWillShowModalAlert() {
        beginPresenting()
    }

    /// Fires before Sparkle shows an actual found-update window, covering the real update path once releases exist.
    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        // One found in the background mustn't interrupt whatever is being typed.
        if state.userInitiated { beginPresenting() } else { isPresentingUpdateUI = true }
    }

    /// Fires for every way an update session can end (dismissed, skipped, errored, installed) — the one place to clear the flag.
    func standardUserDriverWillFinishUpdateSession() {
        isPresentingUpdateUI = false
    }

    private func beginPresenting() {
        isPresentingUpdateUI = true
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}
