//
//  VisitorsSettingsPage.swift
//  faceid_macos
//

import SwiftUI

struct VisitorsSettingsPage: View {
    @Bindable var pocController: POCController
    @Bindable private var settings = FaceIDMacOSSettings.shared
    private let log = VisitorLog.shared

    @State private var isUnlocking = false
    @State private var sessionError: String?

    var body: some View {
        Group {
            if pocController.isSessionUnlocked {
                unlockedState
            } else {
                FaceIDMacOSOffStateView(isUnlocking: isUnlocking, error: sessionError, action: unlock)
            }
        }
        .onAppear {
            pocController.refreshCredentialStatus()
            log.reload()
        }
    }

    private var unlockedState: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.rowSpacing) {
            SettingsGroup {
                SettingsRowContent(
                    title: tr("Remember failed attempts"),
                    icon: "clock.arrow.circlepath",
                    subtitle: tr("Notes the time when a face couldn't unlock this Mac. Your own misses count too.")
                ) {
                    FaceIDMacOSToggle(isOn: $settings.logsVisitors)
                }
                SettingsGroupDivider()
                SettingsRowContent(
                    title: tr("Take a photo"),
                    icon: "camera.fill",
                    subtitle: tr("Keeps a small photo of the face with each attempt.")
                ) {
                    FaceIDMacOSToggle(isOn: $settings.photographsVisitors)
                }
                .disabled(!settings.logsVisitors)
                .opacity(settings.logsVisitors ? 1 : 0.4)
            }
            SettingsCaption(text: tr("Encrypted on this Mac, never sent anywhere, and deleted after 30 days. If other people use this Mac, tell them before you turn photos on."))

            if log.visits.isEmpty {
                emptyState
            } else {
                HStack(alignment: .bottom) {
                    SettingsSectionTitle(text: tr("Attempts"))
                    Spacer()
                    HoldToConfirmButton(title: tr("Clear"), action: log.removeAll)
                }
                SettingsGroup {
                    ForEach(log.visits) { visit in
                        if visit.id != log.visits.first?.id { SettingsGroupDivider() }
                        VisitRow(visit: visit) { log.remove(visit) }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            MochiView(isActive: true).frame(width: 72, height: 72)
            Text(tr("Nobody has tried yet"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SettingsMetrics.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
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
}

private struct VisitRow: View {
    let visit: Visit
    let onDelete: () -> Void
    @State private var isPhotoShown = false

    private var photo: NSImage? { visit.photo.flatMap(NSImage.init(data:)) }

    var body: some View {
        HStack(spacing: 12) {
            if let photo {
                Button { isPhotoShown = true } label: {
                    Image(nsImage: photo).resizable().scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Show photo"))
                .popover(isPresented: $isPhotoShown) {
                    Image(nsImage: photo).resizable().scaledToFit().frame(width: 260, height: 260)
                }
            } else {
                Image(systemName: visit.reason == .notLive ? "photo" : "person.fill.questionmark")
                    .font(.system(size: 15))
                    .foregroundStyle(SettingsMetrics.textSecondary)
                    .frame(width: 40, height: 40)
                    .background(SettingsMetrics.neutralButtonFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(visit.reason == .notLive ? tr("Maybe a photo or a screen") : tr("Face not recognized"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(SettingsMetrics.textPrimary)
                Text(visit.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: AppLanguage.current.rawValue))))
                    .font(.system(size: 12))
                    .foregroundStyle(SettingsMetrics.textSecondary)
            }
            Spacer(minLength: 8)
            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SettingsMetrics.textSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Delete"))
        }
        .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
        .padding(.vertical, 8)
    }
}
