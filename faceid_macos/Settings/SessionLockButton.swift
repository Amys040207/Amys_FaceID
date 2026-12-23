//
//  SessionLockButton.swift
//  faceid_macos
//
//  The sidebar's bottom row: shows whether the Settings session is
//  unlocked, and doubles as its on/off switch — unlocks while locked, locks
//  while unlocked.
//

import SwiftUI

struct SessionLockButton: View {
    @Bindable var pocController: POCController

    @State private var isUnlocking = false

    var body: some View {
        Button(action: toggleSession) {
            HStack(spacing: 9) {
                Circle()
                    .fill(pocController.isSessionUnlocked ? FaceIDMacOSTheme.statusGranted : SettingsMetrics.textTertiary)
                    .frame(width: 8, height: 8)
                Text(label)
                    .font(SettingsMetrics.headerButtonFont)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Spacer(minLength: 4)
                Image(systemName: pocController.isSessionUnlocked ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(SettingsMetrics.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .foregroundStyle(SettingsMetrics.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(SettingsMetrics.pickerPillFill, in: RoundedRectangle(cornerRadius: SettingsMetrics.sidebarItemRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(pocController.isSessionUnlocked ? tr("Turn faceid_macos off") : tr("Turn faceid_macos on"))
        // Only disabled mid-authentication — a tap then would double up the
        // Touch ID prompt or race the unresolved lock.
        .disabled(isUnlocking)
        .animation(SettingsMetrics.stateTransitionAnimation, value: pocController.isSessionUnlocked)
        .animation(SettingsMetrics.stateTransitionAnimation, value: isUnlocking)
        .onAppear { pocController.refreshCredentialStatus() }
        // Some unlock paths call SecureCredentialManager directly rather
        // than through this pocController, so this doesn't update
        // reactively on its own — refresh after the notch closes, same as
        // every gated page.
        .onChange(of: NotchOverlayController.shared.phase) { _, newPhase in
            guard newPhase == .closed else { return }
            pocController.refreshCredentialStatus()
        }
    }

    private var label: String {
        if pocController.isSessionUnlocked { return tr("Turned on") }
        return isUnlocking ? tr("Authenticating…") : tr("Turned off")
    }

    private func toggleSession() {
        if pocController.isSessionUnlocked {
            pocController.lockSession()
            return
        }
        isUnlocking = true
        Task {
            await pocController.unlockSession()
            isUnlocking = false
        }
    }
}
