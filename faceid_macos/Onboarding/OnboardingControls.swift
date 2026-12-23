//
//  OnboardingControls.swift
//  faceid_macos
//
//  Shared pill-shaped primitives (buttons, permission rows, the password field) so each
//  step view stays a plain layout description instead of re-deriving this chrome.
//

import SwiftUI
import AppKit

/// The primary (accent-filled) or secondary (dark) pill button used for
/// Next/Back/Confirm across every step.
struct PillButton: View {
    enum Style { case primary, secondary }

    let title: String
    var style: Style = .primary
    var width: CGFloat = OnboardingMetrics.primaryButtonWidth
    var isEnabled = true
    /// Return/Enter activates this button when a focused text field doesn't
    /// consume it — same as a Mac dialog's default button.
    var isDefault = false
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Text(title)
                .font(FaceIDMacOSTheme.Font.button)
                .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                .frame(width: width, height: OnboardingMetrics.pillButtonHeight)
        }
        .buttonStyle(PillButtonStyle(isPrimary: style == .primary))
        .opacity(isEnabled ? 1 : 0.4)
        .disabled(!isEnabled)

        if isDefault {
            button.keyboardShortcut(.defaultAction)
        } else {
            button
        }
    }
}

/// Fill, hover lift and press feedback shared by every pill button.
private struct PillButtonStyle: ButtonStyle {
    let isPrimary: Bool
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if isPrimary {
                    Capsule().fill(FaceIDMacOSTheme.accentFill)
                } else {
                    Capsule().fill(FaceIDMacOSTheme.surfaceRaised)
                }
            }
            .overlay(Capsule().strokeBorder(.white.opacity(isPrimary ? 0.18 : 0.08), lineWidth: 1))
            .brightness(configuration.isPressed ? -0.08 : (isHovering ? 0.06 : 0))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.15), value: isHovering)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}

/// Icon, title and optional explanation at the top of a setup step.
struct StepHeader: View {
    let icon: String
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(FaceIDMacOSTheme.accentFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                Text(title)
                    .font(FaceIDMacOSTheme.Font.stepTitle)
                    .foregroundStyle(FaceIDMacOSTheme.textPrimary)
            }
            if let detail {
                Text(detail)
                    .font(FaceIDMacOSTheme.Font.passwordCaption)
                    .foregroundStyle(FaceIDMacOSTheme.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 4)
    }
}

/// Where you are in first-run setup. Sits in the panel's bottom margin, below the buttons.
struct SetupProgressDots: View {
    let index: Int
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { step in
                Capsule()
                    .fill(step <= index ? FaceIDMacOSTheme.accent : Color.white.opacity(0.18))
                    .frame(width: step == index ? 16 : 5, height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(tr("Step %@ of %@", "\(index + 1)", "\(count)"))
    }
}

private extension View {
    /// The rounded row every setup control sits in; lights its edge while focused.
    func setupRow(isFocused: Bool = false) -> some View {
        background(FaceIDMacOSTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isFocused ? FaceIDMacOSTheme.accent : FaceIDMacOSTheme.hairline, lineWidth: isFocused ? 1.5 : 1)
            )
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// One row on the Permissions screen: icon, title/detail, and a Grant button that
/// becomes a green check once granted.
struct PermissionRow: View {
    let icon: String
    let title: String
    let detail: String
    let granted: Bool
    let grant: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                .frame(width: 28, height: 28)
                .background(FaceIDMacOSTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(FaceIDMacOSTheme.Font.rowTitle)
                    .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                Text(detail)
                    .font(FaceIDMacOSTheme.Font.rowDetail)
                    .foregroundStyle(FaceIDMacOSTheme.textDetail)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 4)

            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(FaceIDMacOSTheme.statusGranted)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                    .accessibilityLabel(tr("Granted"))
            } else {
                Button(action: grant) {
                    Text(tr("Grant"))
                        .font(FaceIDMacOSTheme.Font.grantLabel)
                        .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(minWidth: OnboardingMetrics.grantButtonSize.width, minHeight: OnboardingMetrics.grantButtonSize.height, maxHeight: OnboardingMetrics.grantButtonSize.height)
                }
                .buttonStyle(PillButtonStyle(isPrimary: true))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: granted)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: OnboardingMetrics.permissionRowHeight)
        .setupRow()
    }
}

/// The camera picker on the "Select camera" step: a full-width rounded row (same chrome
/// as `PermissionRow`) holding a compact native pull-down, left-aligned — the same
/// `Menu`/`.menuStyle(.borderlessButton)` construction as `CameraSettingsPage.cameraPicker`
/// and `GeneralSettingsPage.displayPicker`. Stretching that construction to fill the whole
/// row breaks its internal label layout; left hugging its own content, at the width those
/// two already prove out, it behaves correctly.
struct CameraSelectionPill: View {
    let label: String
    let devices: [CameraDevice]
    let onSelect: (String?) -> Void

    var body: some View {
        HStack {
            Menu {
                Button(tr("System default")) { onSelect(nil) }
                ForEach(devices) { device in
                    Button(device.name) { onSelect(device.id) }
                }
            } label: {
                Text(label)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                    .font(.system(size: 12))
                    .padding(.horizontal, 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            // Window-level accent tint otherwise paints the menu label blue.
            .tint(FaceIDMacOSTheme.textPrimary)
            .frame(width: 220, height: 30)

            Spacer(minLength: 0)

            // Decorative only — the menu above is the actual tap target.
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FaceIDMacOSTheme.textSecondary)
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity)
        .frame(height: OnboardingMetrics.permissionRowHeight)
        .setupRow()
    }
}

/// The password entry field — a pill-shaped `SecureField`.
struct PillSecureField: View {
    let placeholder: String
    @Binding var text: String
    var autofocus = false
    var onSubmit: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        SecureField("", text: $text, prompt: Text(placeholder).foregroundStyle(FaceIDMacOSTheme.placeholder))
            .textFieldStyle(.plain)
            .font(FaceIDMacOSTheme.Font.passwordPlaceholder)
            .foregroundStyle(FaceIDMacOSTheme.textPrimary)
            .focused($isFocused)
            .onSubmit(onSubmit)
            .background(OnboardingFieldFirstResponder(enabled: autofocus, onReady: { isFocused = true }))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .setupRow(isFocused: isFocused)
    }
}

/// The plain-text twin of `PillSecureField`, used by the naming step. Same
/// capsule so the two read as one control family — only the echo differs.
struct PillTextField: View {
    let placeholder: String
    @Binding var text: String
    var autofocus = false
    var onSubmit: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(FaceIDMacOSTheme.placeholder))
            .textFieldStyle(.plain)
            .font(FaceIDMacOSTheme.Font.passwordPlaceholder)
            .foregroundStyle(FaceIDMacOSTheme.textPrimary)
            .focused($isFocused)
            .onSubmit(onSubmit)
            .background(OnboardingFieldFirstResponder(enabled: autofocus, onReady: { isFocused = true }))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .setupRow(isFocused: isFocused)
    }
}

/// Makes a notch-hosted field first responder after the step spring finishes. SwiftUI's
/// `.focused` alone is ignored while the panel is still becoming key.
private struct OnboardingFieldFirstResponder: NSViewRepresentable {
    let enabled: Bool
    let onReady: () -> Void

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard enabled, !context.coordinator.didSchedule else { return }
        context.coordinator.didSchedule = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(OnboardingMetrics.fieldAutofocusDelay))
            NSApp.activate(ignoringOtherApps: true)
            for _ in 0..<8 {
                if nsView.window != nil { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let window = nsView.window else { return }
            window.makeKeyAndOrderFront(nil)
            if let field = nearestTextField(from: nsView) {
                window.makeFirstResponder(field)
            }
            onReady()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var didSchedule = false }
}

private func nearestTextField(from view: NSView) -> NSView? {
    var current: NSView? = view.superview
    while let node = current {
        if let field = firstTextField(in: node) { return field }
        current = node.superview
    }
    return nil
}

private func firstTextField(in view: NSView) -> NSView? {
    if view is NSTextField { return view }
    for child in view.subviews {
        if let found = firstTextField(in: child) { return found }
    }
    return nil
}
