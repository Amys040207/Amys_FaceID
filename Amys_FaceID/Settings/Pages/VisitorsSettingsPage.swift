//
//  VisitorsSettingsPage.swift
//  Amys_FaceID
//

import SwiftUI

struct VisitorsSettingsPage: View {
    @Bindable var pocController: POCController
    @Bindable private var settings = AmysFaceIDSettings.shared
    private let log = VisitorLog.shared

    @State private var isUnlocking = false
    @State private var sessionError: String?

    var body: some View {
        Group {
            if pocController.isSessionUnlocked {
                unlockedState
            } else {
                AmysFaceIDOffStateView(isUnlocking: isUnlocking, error: sessionError, action: unlock)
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
                    AmysFaceIDToggle(isOn: $settings.logsVisitors)
                }
                SettingsGroupDivider()
                SettingsRowContent(
                    title: tr("Take a photo"),
                    icon: "camera.fill",
                    subtitle: tr("Keeps a small photo of the face with each attempt.")
                ) {
                    AmysFaceIDToggle(isOn: $settings.photographsVisitors)
                }
                .disabled(!settings.logsVisitors)
                .opacity(settings.logsVisitors ? 1 : 0.4)
                SettingsGroupDivider()
                VisitorMailRow()
                    .disabled(!settings.logsVisitors)
                    .opacity(settings.logsVisitors ? 1 : 0.4)
            }
            SettingsCaption(text: VisitorMail.shared.account == nil
                ? tr("Encrypted on this Mac, never sent anywhere, and deleted after 30 days. If other people use this Mac, tell them before you turn photos on.")
                : tr("Encrypted on this Mac and deleted after 30 days. Copies in your mailbox stay until you delete them. If other people use this Mac, tell them before you turn photos on."))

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

/// Connects the mailbox attempts are sent to, and says where they go once it is.
private struct VisitorMailRow: View {
    private let mail = VisitorMail.shared

    @State private var isSettingUp = false
    @State private var address = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var problem: String?

    private static let appPasswordPage = URL(string: "https://myaccount.google.com/apppasswords")!

    var body: some View {
        SettingsRowContent(
            title: tr("Email me each attempt"),
            icon: "envelope.fill",
            subtitle: mail.account.map { tr("Goes to %@", $0.address) } ?? tr("With the photo, from your mailbox to itself.")
        ) {
            if mail.account != nil {
                SettingsActionButton(title: tr("Turn off"), isDestructive: true) { mail.disconnect() }
            } else if !isSettingUp {
                SettingsPrimaryButton(title: tr("Set up"), compact: true) { isSettingUp = true }
            }
        }
        if mail.account != nil {
            if let problem = mail.problem { note(problem, isProblem: true) }
        } else if isSettingUp {
            form
        }
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            field { TextField(tr("Your Gmail address"), text: $address).textContentType(.emailAddress) }
            field { SecureField(tr("App password (16 letters)"), text: $password).onSubmit(connect) }
            HStack(spacing: 10) {
                Link(tr("Get an app password"), destination: Self.appPasswordPage)
                    .font(.system(size: 12, weight: .medium))
                Spacer(minLength: 8)
                Button(tr("Cancel")) { close() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SettingsMetrics.textSecondary)
                SettingsPrimaryButton(
                    title: isConnecting ? tr("Sending a test…") : tr("Connect"),
                    isEnabled: !isConnecting && !address.isEmpty && !password.isEmpty, compact: true, action: connect
                )
            }
        }
        .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
        .padding(.bottom, problem == nil ? 12 : 8)
        if let problem { note(problem, isProblem: true) }
        note(tr("Google only gives app passwords to accounts with 2-Step Verification on. iCloud and Yahoo app passwords work too."))
    }

    private func field(_ content: () -> some View) -> some View {
        content()
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(SettingsMetrics.neutralButtonFill, in: Capsule())
            .overlay(Capsule().strokeBorder(SettingsMetrics.rowBorder, lineWidth: SettingsMetrics.rowBorderWidth))
            .disabled(isConnecting)
    }

    private func note(_ text: String, isProblem: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(isProblem ? SettingsMetrics.qualityFairColor : SettingsMetrics.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
            .padding(.bottom, 12)
    }

    private func connect() {
        guard !isConnecting else { return }
        guard let account = MailAccount(address: address, password: password) else {
            problem = tr("That doesn't look like an email address.")
            return
        }
        isConnecting = true
        problem = nil
        Task {
            do {
                try await mail.connect(account)
                close()
            } catch {
                problem = error.localizedDescription
            }
            isConnecting = false
        }
    }

    private func close() {
        isSettingUp = false
        address = ""
        password = ""
        problem = nil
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
                Text(visit.reasonText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(SettingsMetrics.textPrimary)
                Text(visit.dateText)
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
