//
//  YourFaceSettingsPage.swift
//  Amys_FaceID
//
//  The multi-identity Your Face page. Every enrolled person gets a card:
//  name, an enable switch, per-sample capture-quality ticks, and
//  Recapture/Delete.
//

import SwiftUI

struct YourFaceSettingsPage: View {
    let environment: AppEnvironment
    @Bindable private var store = FaceEnrollmentStore.shared

    @State private var sessionError: String?
    @State private var isUnlocking = false
    @State private var identityPendingDeletion: FaceIdentity?
    /// Surfaced when an encrypted write fails (realistically: the session
    /// lapsed between rendering and tapping). The store rolls back on
    /// failure, so the control snaps back on its own — this explains why.
    @State private var writeError: String?

    /// Locked takes priority over enrollment status: `FaceIdentity` data is
    /// encrypted under the session key, so whether anyone is enrolled is
    /// unknown until the session is unlocked.
    private enum PageStateKind: Equatable {
        case locked
        case unreadable
        case notEnrolled
        case enrolled
    }

    private var stateKind: PageStateKind {
        if store.isLocked { return .locked }
        // Ahead of `.notEnrolled` — a failed decrypt looks like an empty
        // store, and offering "Set up Face Unlock" there would destroy the data.
        if store.loadFailure != nil { return .unreadable }
        return store.identities.isEmpty ? .notEnrolled : .enrolled
    }

    /// The notch hosts one flow at a time, so a second Add/Recapture would
    /// swap the content out from under a capture already in progress.
    private var enrollmentFlowIsRunning: Bool {
        NotchOverlayController.shared.phase == .onboarding
    }

    var body: some View {
        ZStack(alignment: .top) {
            lockedState
                .opacity(stateKind == .locked ? 1 : 0)
                .allowsHitTesting(stateKind == .locked)
                .accessibilityHidden(stateKind != .locked)

            unreadableState
                .opacity(stateKind == .unreadable ? 1 : 0)
                .allowsHitTesting(stateKind == .unreadable)
                .accessibilityHidden(stateKind != .unreadable)

            notEnrolledState
                .opacity(stateKind == .notEnrolled ? 1 : 0)
                .allowsHitTesting(stateKind == .notEnrolled)
                .accessibilityHidden(stateKind != .notEnrolled)

            enrolledState
                .opacity(stateKind == .enrolled ? 1 : 0)
                .allowsHitTesting(stateKind == .enrolled)
                .accessibilityHidden(stateKind != .enrolled)
        }
        .animation(SettingsMetrics.stateTransitionAnimation, value: stateKind)
        .onAppear { store.reloadIfUnlocked() }
        // The enrollment flow runs in the notch, outside this view's
        // hierarchy, so nothing else prompts a re-check once it closes.
        .onChange(of: NotchOverlayController.shared.phase) { _, newPhase in
            guard newPhase == .closed else { return }
            store.reloadIfUnlocked()
        }
        .confirmationDialog(
            tr("Delete this enrolled face?"),
            isPresented: Binding(
                get: { identityPendingDeletion != nil },
                set: { if !$0 { identityPendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: identityPendingDeletion
        ) { identity in
            Button(tr("Delete"), role: .destructive) { delete(identity) }
            Button(tr("Cancel"), role: .cancel) { identityPendingDeletion = nil }
        } message: { identity in
            Text(scannedLooks(of: identity)?.isEmpty == false
                ? tr("\"%@\" will stop being recognized, along with their glasses and mask scans, until you enroll them again.", identity.displayName)
                : tr("\"%@\" will stop being recognized until you enroll them again.", identity.displayName))
        }
    }

    // MARK: - Locked

    private var lockedState: some View {
        AmysFaceIDOffStateView(isUnlocking: isUnlocking, error: sessionError, action: unlock)
    }

    // MARK: - Unreadable

    /// Session open but the encrypted store didn't decrypt. Deliberately
    /// offers no enroll or delete action, since a write here would replace
    /// faces still on disk.
    private var unreadableState: some View {
        VStack(spacing: SettingsMetrics.emptyStateSpacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: SettingsMetrics.emptyStateIconSize, weight: .regular))
                .foregroundStyle(SettingsMetrics.qualityFairColor)

            Text(tr("Enrolled faces couldn't be read"))
                .font(SettingsMetrics.rowFont)
                .foregroundStyle(SettingsMetrics.textSecondary)

            SettingsCaption(text: store.loadFailure ?? tr("The stored data couldn't be decrypted with this session key."))
                .multilineTextAlignment(.center)

            SettingsCaption(text: tr("Nothing has been deleted, and Amys_FaceID will not overwrite it — enrolling is blocked until this resolves. Quit and reopen Amys_FaceID to retry. If it keeps failing, the session key no longer matches this data: remove the stored password on the Password tab to clear both, then set up again."))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: SettingsMetrics.emptyStateMinHeight)
    }

    // MARK: - Not enrolled

    private var notEnrolledState: some View {
        SettingsEmptyStateView(
            icon: SettingsRowIcon.mochi,
            message: tr("Face enrollment"),
            buttonTitle: tr("Set up Face Unlock"),
            isButtonEnabled: !enrollmentFlowIsRunning,
            action: { OnboardingController.startEnrollmentOnly() }
        )
    }

    // MARK: - Enrolled

    private var enrolledState: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.rowSpacing) {
            faceEncryptedCard
            identitiesHeader
            .padding(.bottom, -8)

            ForEach(store.identities) { identity in
                IdentityCard(
                    identity: identity,
                    // Face Lab is a debug-only, lazily-created tool. The live unlock
                    // pipeline is the authoritative embedder for this normal Settings check.
                    isStale: identity.isStale(comparedTo: environment.faceUnlockCoordinator.pipeline.embedder),
                    canStartFlow: !enrollmentFlowIsRunning,
                    isEnabled: enabledBinding(for: identity),
                    scannedLooks: scannedLooks(of: identity),
                    rename: { rename(identity, to: $0) },
                    recapture: { OnboardingController.startRecapture(of: identity) },
                    scanLook: { OnboardingController.startAddLook($0, for: identity) },
                    delete: { identityPendingDeletion = identity }
                )
            }

            if !store.identities.isEmpty && store.activeIdentities.isEmpty {
                SettingsCaption(text: tr("No identities are enabled — face unlock won't recognize anyone until you switch one back on."))
            }

            if let writeError {
                SettingsCaption(text: writeError)
            }
        }
    }

    /// Mirrors the Password page's "Password encrypted" row — both refer to
    /// the same session key.
    private var faceEncryptedCard: some View {
        SettingsGroup {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(tr("Face encrypted"))
                        .font(SettingsMetrics.rowFont)
                        .foregroundStyle(SettingsMetrics.textPrimary)
                    Spacer(minLength: 8)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(SettingsMetrics.textSecondary)
                }

                Text(tr("Your Mac also tries to recognise you in glasses or a mask. If it often misses, scan yourself wearing them. Use + to add another person."))
                    .font(.system(size: 12))
                    .foregroundStyle(SettingsMetrics.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
            .padding(.vertical, 12)
        }
    }

    private var identitiesHeader: some View {
        HStack(spacing: 0) {
            SettingsSectionTitle(text: tr("Identities"))

            Button {
                OnboardingController.startAddIdentity()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SettingsMetrics.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(enrollmentFlowIsRunning)
            .opacity(enrollmentFlowIsRunning ? 0.4 : 1)
            .help(tr("Enroll another face"))
            .padding(.trailing, SettingsMetrics.sectionTitleHorizontalInset)
            .padding(.top, SettingsMetrics.sectionTitleVerticalPadding)
        }
    }

    // MARK: - Actions

    /// Which looks this person already has, or `nil` when `identity` is itself a look.
    private func scannedLooks(of identity: FaceIdentity) -> Set<FaceLook>? {
        guard FaceLook.look(ofName: identity.name) == nil else { return nil }
        return Set(FaceLook.allCases.filter { look in
            store.identities.contains { $0.name == look.name(for: identity.name) }
        })
    }

    /// Reads through to the store so the switch reflects a rolled-back
    /// write instead of the value the user just tapped.
    private func enabledBinding(for identity: FaceIdentity) -> Binding<Bool> {
        Binding(
            get: { store.identities.first { $0.id == identity.id }?.isEnabled ?? true },
            set: { newValue in
                do {
                    try store.setEnabled(newValue, for: identity.id)
                    writeError = nil
                } catch {
                    writeError = error.localizedDescription
                }
            }
        )
    }

    private func rename(_ identity: FaceIdentity, to name: String) {
        do {
            try store.rename(identity.id, to: name)
            writeError = nil
        } catch {
            writeError = error.localizedDescription
        }
    }

    private func delete(_ identity: FaceIdentity) {
        do {
            try store.delete(identity)
            writeError = nil
        } catch {
            writeError = error.localizedDescription
        }
        identityPendingDeletion = nil
    }

    private func unlock() {
        isUnlocking = true
        sessionError = nil
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await SecureCredentialManager.unlockSession(reason: tr("Authenticate to view your enrolled face"))
                }.value
                store.reloadIfUnlocked()
            } catch {
                sessionError = error.localizedDescription
            }
            isUnlocking = false
        }
    }
}

// MARK: - Identity card

/// One enrolled person: name pill and switch on the first line, quality
/// read-out and actions on the second. Built from `SettingsGroup` and the
/// shared row tokens so it matches every other settings page.
private struct IdentityCard: View {
    let identity: FaceIdentity
    let isStale: Bool
    let canStartFlow: Bool
    @Binding var isEnabled: Bool
    let scannedLooks: Set<FaceLook>?
    let rename: (String) -> Void
    let recapture: () -> Void
    let scanLook: (FaceLook) -> Void
    let delete: () -> Void

    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var nameIsFocused: Bool

    private var poorCount: Int {
        identity.samples.filter { $0.qualityTier == .poor }.count
    }

    private var ratedCount: Int {
        identity.samples.filter { $0.qualityTier != .unrated }.count
    }

    /// Share of samples that *aren't* in the red band, e.g. 3 low out of 18
    /// samples is 15/18 good → 83%.
    private var qualityPercentage: Int {
        let total = identity.samples.count
        guard total > 0 else { return 0 }
        return Int((Double(total - poorCount) / Double(total) * 100).rounded())
    }

    /// An enrollment saved before per-sample quality existed reports "not
    /// recorded" rather than a misleading 100%.
    private var qualityCaption: String {
        if identity.samples.isEmpty { return tr("No samples captured") }
        if ratedCount == 0 { return tr("Capture quality • not recorded") }
        return tr("Capture quality • %@%", "\(qualityPercentage)")
    }

    var body: some View {
        SettingsGroup {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    namePill
                    .padding(.leading, -2)
                    renameButton
                    Spacer(minLength: 8)
                    AmysFaceIDToggle(isOn: $isEnabled)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(qualityCaption)
                        .font(.system(size: 12))
                        .foregroundStyle(SettingsMetrics.textTertiary)

                    HStack(alignment: .center, spacing: 8) {
                        QualityTickStrip(samples: identity.samples)
                        .padding(.leading, 2)
                        Spacer(minLength: 12)
                        PillActionButton(title: tr("Recapture"), action: recapture)
                            .disabled(!canStartFlow)
                            .opacity(canStartFlow ? 1 : 0.4)
                        PillIconButton(systemImage: "trash", action: delete)
                            .help(tr("Delete %@", identity.displayName))
                    }
                }
                // Dimmed rather than hidden while switched off: the person
                // is still enrolled, just not being matched against.
                .opacity(isEnabled ? 1 : 0.45)

                if let scannedLooks {
                    HStack(spacing: 8) {
                        Text(tr("Also scan with"))
                            .font(.system(size: 12))
                            .foregroundStyle(SettingsMetrics.textSecondary)
                        Spacer(minLength: 8)
                        ForEach(FaceLook.allCases) { look in
                            let isScanned = scannedLooks.contains(look)
                            PillActionButton(
                                title: look.title,
                                look: look,
                                isScanned: isScanned,
                                action: { scanLook(look) }
                            )
                            .accessibilityValue(isScanned ? tr("Scanned") : "")
                            .help(isScanned ? tr("Scan again with it on") : tr("Put it on first, then click to scan"))
                        }
                    }
                    .disabled(!canStartFlow)
                    .opacity(canStartFlow ? 1 : 0.4)
                }

                if identity.needsMaskRescan {
                    Text(tr("Scan this one again: masks are now recognised much better, and it only takes a few seconds."))
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsMetrics.qualityFairColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isStale {
                    Text(tr("Captured with a different recognition model — recapture before this face can unlock your Mac."))
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsMetrics.qualityFairColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
            .padding(.vertical, 12)
        }
    }

    private var renameButton: some View {
        let label = isRenaming ? tr("Save") : tr("Rename %@", identity.displayName)
        return PillIconButton(systemImage: isRenaming ? "checkmark" : "pencil") {
            if isRenaming { finishRenaming() } else { startRenaming() }
        }
        .help(label)
        .accessibilityLabel(label)
    }

    private func startRenaming() {
        draftName = identity.displayName
        isRenaming = true
    }

    /// Return, the tick and moving to another field all save; Escape doesn't.
    private func finishRenaming() {
        guard isRenaming else { return }
        isRenaming = false
        rename(draftName)
    }

    private var namePill: some View {
        HStack(spacing: 6) {
            // A look with a name of its own no longer says what was worn, so its mochi does.
            if identity.nickname != nil, let look = FaceLook.look(ofName: identity.name) {
                FaceLookIcon(look: look, isScanned: false, size: 20)
                    .padding(.vertical, -3)
            }
            if isRenaming {
                TextField(identity.name, text: $draftName)
                    .textFieldStyle(.plain)
                    .focused($nameIsFocused)
                    .frame(width: 180)
                    .onAppear { nameIsFocused = true }
                    .onSubmit(finishRenaming)
                    .onExitCommand { isRenaming = false }
                    .onChange(of: nameIsFocused) { _, isFocused in
                        if !isFocused { finishRenaming() }
                    }
            } else {
                Text(identity.displayName)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
            .font(SettingsMetrics.rowFont)
            .foregroundStyle(SettingsMetrics.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(SettingsMetrics.neutralButtonFill)
            .overlay(
                Capsule().strokeBorder(SettingsMetrics.rowBorder, lineWidth: SettingsMetrics.rowBorderWidth)
            )
            .clipShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// One tick per stored sample, colored by its band. Reads left-to-right in
/// capture order (not sorted by score) so a run of red points at the pose
/// that actually went badly.
private struct QualityTickStrip: View {
    let samples: [FaceSample]

    var body: some View {
        HStack(spacing: SettingsMetrics.qualityTickSpacing) {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                Capsule()
                    .fill(color(for: sample.qualityTier))
                    // maxWidth, not fixed, so more samples than a guided
                    // enrollment's 18 compress instead of overflowing.
                    .frame(maxWidth: SettingsMetrics.qualityTickWidth)
            }
        }
        .frame(width: stripWidth, height: SettingsMetrics.qualityTickHeight, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel(tr("Capture quality for %@ samples", "\(samples.count)"))
    }

    /// Fixed rather than flexible: this strip shares a row with a `Spacer`
    /// and two buttons, and a `maxWidth` frame would negotiate against them
    /// for the slack instead of just sizing to its ticks.
    private var stripWidth: CGFloat {
        let tick = SettingsMetrics.qualityTickWidth
        let gap = SettingsMetrics.qualityTickSpacing
        let natural = CGFloat(samples.count) * (tick + gap) - gap
        return min(max(natural, 0), SettingsMetrics.qualityStripMaxWidth)
    }

    private func color(for tier: FaceSample.QualityTier) -> Color {
        switch tier {
        case .poor: return SettingsMetrics.qualityPoorColor
        case .fair: return SettingsMetrics.qualityFairColor
        case .good: return SettingsMetrics.qualityGoodColor
        case .unrated: return SettingsMetrics.qualityUnratedColor
        }
    }
}

/// Neutral capsule button matching the card's inner pills. Deliberately not
/// `SettingsPrimaryButton`: this sits next to a destructive action and
/// shouldn't read as the accent CTA.
private struct PillActionButton: View {
    let title: String
    var look: FaceLook?
    var isScanned = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let look { FaceLookIcon(look: look, isScanned: isScanned, size: 26) }
                Text(title).fixedSize()
            }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SettingsMetrics.textPrimary)
                .padding(.horizontal, look == nil ? 12 : 10)
                .padding(.vertical, look == nil ? 6 : 3)
                .background(SettingsMetrics.neutralButtonFill)
                .overlay(
                    Capsule().strokeBorder(SettingsMetrics.rowBorder, lineWidth: SettingsMetrics.rowBorderWidth)
                )
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The circular icon twin of `PillActionButton`, for the delete control.
private struct PillIconButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12))
                .foregroundStyle(SettingsMetrics.textPrimary)
                .frame(width: 28, height: 28)
                .background(SettingsMetrics.neutralButtonFill)
                .overlay(
                    Circle().strokeBorder(SettingsMetrics.rowBorder, lineWidth: SettingsMetrics.rowBorderWidth)
                )
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }
}
