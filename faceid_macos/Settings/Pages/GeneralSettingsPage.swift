//
//  GeneralSettingsPage.swift
//  faceid_macos
//

import OSLog
import SwiftUI

struct GeneralSettingsPage: View {
    @Bindable var coordinator: FaceUnlockCoordinator
    @Bindable var pocController: POCController
    var permissionMonitor: PermissionMonitor
    @Bindable private var settings = FaceIDMacOSSettings.shared

    @State private var launchAtLoginEnabled = LaunchAtLogin.isEnabled
    @State private var launchAtLoginError: String?
    /// Refreshed on `didChangeScreenParametersNotification` so the picker
    /// reflects displays connecting/disconnecting while Settings is open.
    @State private var screens: [NSScreen] = NSScreen.screens
    /// Refreshed when the app regains focus, so granting the permission in
    /// System Settings clears the prompt below without a relaunch.
    @State private var inputMonitoring = SpaceKeyMonitor.inputMonitoringAccess
    @State private var isUnlocking = false
    @State private var sessionError: String?

    /// Read from `POCController`, not a local copy — the session can be
    /// auto-locked while this page is visible.
    private var isSessionUnlocked: Bool { pocController.isSessionUnlocked }

    private var needsInputMonitoring: Bool {
        settings.unlockTriggers.contains(.onSpace) && inputMonitoring != .granted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.rowSpacing) {
            // Absent entirely (not just empty) when nothing is missing. Outside the lock ZStack so it also shows while locked.
            if !permissionMonitor.missing.isEmpty {
                missingPermissionsBanner
            }

            ZStack(alignment: .top) {
                lockedState
                    .opacity(isSessionUnlocked ? 0 : 1)
                    .allowsHitTesting(!isSessionUnlocked)
                    .accessibilityHidden(isSessionUnlocked)

                unlockedState
                    .opacity(isSessionUnlocked ? 1 : 0)
                    .allowsHitTesting(isSessionUnlocked)
                    .accessibilityHidden(!isSessionUnlocked)
            }
        }
        .animation(SettingsMetrics.stateTransitionAnimation, value: isSessionUnlocked)
        .animation(SettingsMetrics.stateTransitionAnimation, value: permissionMonitor.missing)
        .onAppear {
            pocController.refreshCredentialStatus()
            permissionMonitor.refresh()
        }
        // The password prompt runs in the notch, outside this view's hierarchy,
        // so refresh the session state when that flow finishes.
        .onChange(of: NotchOverlayController.shared.phase) { _, newPhase in
            guard newPhase == .closed else { return }
            pocController.refreshCredentialStatus()
        }
    }

    // MARK: - Missing permissions

    private var missingPermissionsBanner: some View {
        SettingsGroup {
            ForEach(Array(permissionMonitor.missing.enumerated()), id: \.element) { index, permission in
                if index > 0 { SettingsGroupDivider() }
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(FaceIDMacOSTheme.statusDenied)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(permission.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(SettingsMetrics.textPrimary)
                        Text(permission.detail)
                            .font(.system(size: 12))
                            .foregroundStyle(SettingsMetrics.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    SettingsActionButton(title: tr("Open Settings")) {
                        permissionMonitor.grant(permission)
                    }
                }
                .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
                .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Locked

    private var lockedState: some View {
        FaceIDMacOSOffStateView(isUnlocking: isUnlocking, error: sessionError, action: unlock)
    }

    // MARK: - Unlocked

    private var unlockedState: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.rowSpacing) {
            FaceUnlockCard(isOn: $coordinator.isEnabled)

            SettingsGroup {
                UnlockTriggerPicker(selection: $settings.unlockTriggers, isEnabled: coordinator.isEnabled)
                SettingsGroupDivider()
                displayPicker()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
                screens = NSScreen.screens
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                inputMonitoring = SpaceKeyMonitor.inputMonitoringAccess
            }
            .onChange(of: settings.unlockTriggers) { oldValue, newValue in
                // Only prompt on the transition into selecting "On space".
                SpaceKeyMonitor.log.info("unlockTriggers changed: old=\(String(describing: oldValue), privacy: .public) new=\(String(describing: newValue), privacy: .public) state=\(String(describing: inputMonitoring), privacy: .public)")
                if newValue.contains(.onSpace), !oldValue.contains(.onSpace), inputMonitoring != .granted {
                    SpaceKeyMonitor.requestInputMonitoringAccess()
                    // tccd flips notDetermined -> denied just after the call
                    // returns, so re-read on the next beat rather than inline.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        inputMonitoring = SpaceKeyMonitor.inputMonitoringAccess
                    }
                }
            }
            if needsInputMonitoring {
                inputMonitoringNotice()
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle(text: tr("Behaviour"))
                SettingsGroup {
                    SettingsRowContent(title: tr("Retry on notch hover"), icon: "cursorarrow.motionlines") {
                        FaceIDMacOSToggle(isOn: $settings.retryOnHover)
                    }
                    SettingsGroupDivider()
                    SettingsRowContent(title: tr("Auto retry once after failure"), icon: "arrow.clockwise") {
                        FaceIDMacOSToggle(isOn: $settings.autoRetryOnce)
                    }
                    SettingsGroupDivider()
                    SettingsRowContent(title: tr("Haptic feedback"), icon: "hand.tap.fill") {
                        FaceIDMacOSToggle(isOn: $settings.hapticFeedbackEnabled)
                    }
                    SettingsGroupDivider()
                    SettingsRowContent(title: tr("Play sound on unlock"), icon: "speaker.wave.2.fill") {
                        FaceIDMacOSToggle(isOn: $settings.playUnlockSound)
                    }
                    SettingsGroupDivider()
                    SettingsSteppedSliderRowContent(
                        title: tr("Face detection duration"),
                        icon: "timer",
                        valueLabel: "\(settings.faceDetectionSeconds)s",
                        index: Binding(
                            get: { Double(settings.faceDetectionSeconds - FaceIDMacOSSettings.faceDetectionRange.lowerBound) },
                            set: { settings.faceDetectionSeconds = FaceIDMacOSSettings.faceDetectionRange.lowerBound + Int($0.rounded()) }
                        ),
                        stopCount: FaceIDMacOSSettings.faceDetectionRange.count
                    )
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle(text: tr("When you leave"))
                SettingsGroup {
                    SettingsRowContent(
                        title: tr("Lock when I'm away"),
                        icon: "figure.walk.departure",
                        subtitle: tr("After a while without mouse or keyboard use, checks the camera and locks if you're not there. The camera light turns on briefly each time.")
                    ) {
                        FaceIDMacOSToggle(isOn: $settings.locksWhenAway)
                    }
                    SettingsGroupDivider()
                    SettingsSteppedSliderRowContent(
                        title: tr("Check after"),
                        icon: "hourglass",
                        valueLabel: tr("%@ min", "\(settings.awayMinutes)"),
                        index: Binding(
                            get: { Double(FaceIDMacOSSettings.awayMinuteChoices.firstIndex(of: settings.awayMinutes) ?? 1) },
                            set: { settings.awayMinutes = FaceIDMacOSSettings.awayMinuteChoices[Int($0.rounded())] }
                        ),
                        stopCount: FaceIDMacOSSettings.awayMinuteChoices.count
                    )
                    .disabled(!settings.locksWhenAway)
                    .opacity(settings.locksWhenAway ? 1 : 0.4)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle(text: tr("Animation"))
                SettingsGroup {
                    SettingsRowContent(title: tr("Show animation"), icon: "sparkles") {
                        FaceIDMacOSToggle(isOn: $settings.showUnlockAnimation)
                    }
                    SettingsGroupDivider()
                    UnlockAnimationPicker(
                        selection: $settings.unlockAnimationStyle,
                        isEnabled: settings.showUnlockAnimation
                    )
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle(text: tr("App"))
                SettingsGroup {
                    SettingsRowContent(title: tr("Language"), icon: "globe") {
                        SettingsMenuPickerPill(label: AppLanguage.current.name) {
                            ForEach(AppLanguage.allCases) { language in
                                Button(language.name) { AppLanguage.current = language }
                            }
                        }
                    }
                    SettingsGroupDivider()
                    SettingsRowContent(title: tr("Launch at login"), icon: "power") {
                        FaceIDMacOSToggle(isOn: Binding(
                            get: { launchAtLoginEnabled },
                            set: { newValue in
                                launchAtLoginEnabled = newValue
                                do {
                                    try LaunchAtLogin.setEnabled(newValue)
                                    launchAtLoginError = nil
                                } catch {
                                    launchAtLoginEnabled = !newValue
                                    launchAtLoginError = error.localizedDescription
                                }
                            }
                        ))
                    }
                    SettingsGroupDivider()
                    SettingsRowContent(title: tr("Show in menu bar"), icon: "menubar.rectangle") {
                        FaceIDMacOSToggle(isOn: $settings.showsInMenuBar)
                    }
                }
                if let launchAtLoginError {
                    SettingsCaption(text: launchAtLoginError)
                }
            }
        }
    }

    private func unlock() {
        isUnlocking = true
        sessionError = nil
        Task {
            await pocController.unlockSession()
            sessionError = pocController.sessionError
            isUnlocking = false
        }
    }

    /// Shown while "On space" is selected but Input Monitoring isn't granted.
    private func inputMonitoringNotice() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsCaption(text: tr("“On space” reads the keyboard directly to see the space key on the lock screen, which needs Accessibility — the same permission faceid_macos uses to type your password. Switch faceid_macos on under Privacy & Security → Accessibility, then quit and reopen faceid_macos."))
            Button(tr("Open Accessibility settings")) {
                // Covers the rare install with no Accessibility grant at all.
                SpaceKeyMonitor.requestInputMonitoringAccess()
                openSystemSettings(pane: "Privacy_Accessibility")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    inputMonitoring = SpaceKeyMonitor.inputMonitoringAccess
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(FaceIDMacOSTheme.accent)
        }
    }

    private func openSystemSettings(pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func displayPicker() -> some View {
        SettingsRowContent(title: tr("Display on"), icon: "display") {
            SettingsMenuPickerPill(label: displayLabel) {
                Button(tr("Main display")) {
                    settings.preferredDisplayID = nil
                    settings.preferredDisplayName = nil
                }
                ForEach(screens.compactMap(NamedScreen.init), id: \.id) { screen in
                    Button(screen.name) {
                        settings.preferredDisplayID = screen.id
                        settings.preferredDisplayName = screen.name
                    }
                }
            }
        }
    }

    /// A connected screen with its stable ID already unwrapped, so the
    /// picker's `ForEach` doesn't need to filter/force-unwrap inline.
    private struct NamedScreen {
        let id: String
        let name: String

        init?(_ screen: NSScreen) {
            guard let id = screen.stableDisplayID else { return nil }
            self.id = id
            self.name = screen.localizedName
        }
    }

    private var displayLabel: String {
        guard let targetID = settings.preferredDisplayID else { return tr("Main display") }
        if let connected = screens.first(where: { $0.matches(storedDisplayID: targetID) }) {
            return connected.localizedName
        }
        // Picked, but not currently connected — say so rather than showing
        // a bare ID or falling back to another display's name.
        guard let name = settings.preferredDisplayName else { return tr("Selected display (disconnected)") }
        return tr("%@ (disconnected)", name)
    }
}

/// The page's headline: whether Face Unlock is on, and the switch for it.
private struct FaceUnlockCard: View {
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "faceid")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(isOn ? .white : SettingsMetrics.textTertiary)
                .frame(width: 52, height: 52)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    if isOn {
                        shape.fill(FaceIDMacOSTheme.accentFill)
                    } else {
                        shape.fill(SettingsMetrics.neutralButtonFill)
                    }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Face Unlock"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(SettingsMetrics.textPrimary)
                Text(isOn ? tr("Look at your Mac to unlock it.") : tr("Off. Your Mac asks for its password as usual."))
                    .font(.system(size: 12))
                    .foregroundStyle(SettingsMetrics.textSecondary)
            }
            Spacer(minLength: 8)
            Toggle(tr("Face Unlock"), isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(FaceIDMacOSTheme.accent)
        }
        .padding(14)
        .background(SettingsMetrics.rowColor, in: RoundedRectangle(cornerRadius: SettingsMetrics.rowRadius))
        .overlay(
            RoundedRectangle(cornerRadius: SettingsMetrics.rowRadius)
                .strokeBorder(SettingsMetrics.rowBorder, lineWidth: SettingsMetrics.rowBorderWidth)
        )
        .animation(SettingsMetrics.stateTransitionAnimation, value: isOn)
    }
}
