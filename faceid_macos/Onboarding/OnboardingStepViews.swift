//
//  OnboardingStepViews.swift
//  faceid_macos
//
//  The screens of the notch-hosted onboarding flow. Each fills whatever panel size
//  OnboardingController reports for its step — sizing itself is the notch window's job.
//

import SwiftUI
import AppKit

// MARK: - 1. Intro

struct IntroStepView: View {
    let controller: OnboardingController

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("faceid_macos")
                    .font(FaceIDMacOSTheme.Font.title)
                    .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                Text(tr("Face Unlock for Mac"))
                    .font(FaceIDMacOSTheme.Font.button)
                    .foregroundStyle(FaceIDMacOSTheme.textSecondary)

                LanguagePicker()
                    .padding(.top, 12)

                Spacer(minLength: 12)

                PillButton(title: tr("Next")) {
                    controller.advance()
                }
            }
            .padding(.leading, 4)
            Spacer(minLength: 4)
            FaceIDMacOSLogoView()
                .frame(width: 106, height: 106)
                .padding(.top, 4)
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

/// Starts on the Mac's own language; the screen switches as soon as the other is picked.
private struct LanguagePicker: View {
    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppLanguage.allCases) { language in
                let isSelected = language == AppLanguage.current
                Button { withAnimation(.snappy(duration: 0.25)) { AppLanguage.current = language } } label: {
                    Text(language.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? FaceIDMacOSTheme.textPrimary : FaceIDMacOSTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(.white.opacity(isSelected ? 0.18 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.white.opacity(0.07), in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Language"))
    }
}

private struct FaceIDMacOSLogoView: View {
    var body: some View {
        Image("appicon")
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

// MARK: - 2. Permissions

struct PermissionsStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StepHeader(
                icon: "lock.shield.fill",
                title: tr("Permissions")
            )

            PermissionRow(
                icon: "accessibility",
                title: tr("Accessibility"),
                detail: tr("Types your password to unlock"),
                granted: controller.accessibilityGranted
            ) { controller.grantAccessibility() }

            PermissionRow(
                icon: "camera.fill",
                title: tr("Camera"),
                detail: tr("Recognizes your face"),
                granted: controller.cameraPermission == .granted
            ) { controller.grantCamera() }

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: tr("Next"), isEnabled: controller.bothPermissionsGranted) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

// MARK: - 3. Security notice

struct SecurityNoticeStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                .padding(.leading, 4)

            Text(tr("faceid_macos is not as secure as Apple's FaceID or TouchID."))
                .font(FaceIDMacOSTheme.Font.title)
                .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Text(tr("It uses your Mac's standard webcam and is designed for convenience, not high-security authentication."))
                .font(FaceIDMacOSTheme.Font.passwordCaption)
                .foregroundStyle(FaceIDMacOSTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)
                .padding(.bottom, 10)

            HStack(spacing: 10) {
                if controller.isPostUpdateNotice {
                    // Declining isn't a real option here — see `declinePostUpdateNotice()`.
                    PillButton(title: tr("No thanks"), style: .secondary) {
                        controller.declinePostUpdateNotice()
                    }
                } else {
                    PillButton(title: tr("Back"), style: .secondary) {
                        controller.back()
                    }
                }
                PillButton(title: tr("I understand"), isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

// MARK: - 4. Pre set-up

struct PreSetupStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .top, spacing: 2) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Set up\nyour face"))
                        .font(FaceIDMacOSTheme.Font.title)
                        .foregroundStyle(FaceIDMacOSTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(tr("Look at the camera, then\nroll your head in a circle"))
                        .font(FaceIDMacOSTheme.Font.button)
                        .foregroundStyle(FaceIDMacOSTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)
                .padding(.leading, 4)
                Spacer(minLength: 0)
                UnlockGlyphView()
                    .frame(width: 120, height: 120)
            }
            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: tr("Next")) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

private struct UnlockGlyphView: View {
    var body: some View {
        MochiView(isActive: true, showsFrame: true)
    }
}

// MARK: - 5. Select camera

struct SelectCameraStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "camera.fill",
                title: tr("Select camera"),
                detail: tr("Used to set up your face and to unlock your Mac.")
            )

            Spacer(minLength: 2)

            CameraSelectionPill(
                label: controller.cameraSelectionLabel,
                devices: controller.cameraDevices
            ) { id in
                controller.selectCamera(id: id)
            }

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: tr("Next")) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
        .onAppear {
            controller.refreshCameraDevices()
            controller.applyDisplayPinForCameraSelection()
        }
    }
}

// MARK: - 6-8. Guided enrollment (camera + tick ring + camera-complete)

struct EnrollStepView: View {
    let controller: OnboardingController
    @Environment(\.notchPanelStyle) private var style
    @State private var hasAppeared = false

    /// Text and face frame are on screen (and sharp).
    private var introShown: Bool { hasAppeared && controller.guideVisible }

    /// The idle animation fills the ring until the camera is ready to take its place.
    private var showsIdleAnimation: Bool { introShown && !controller.cameraRevealed }

    var body: some View {
        ZStack(alignment: .top) {
            cameraCluster
                .padding(.top, cameraTopPadding)

            instructionLabel
                .padding(.horizontal, OnboardingMetrics.enrollInstructionHorizontalPadding)
                .padding(.bottom, OnboardingMetrics.enrollInstructionBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { hasAppeared = true }
        .overlay(alignment: .topTrailing) {
            if showsCloseButton {
                EnrollmentCloseButton {
                    controller.back()
                }
                .padding(OnboardingMetrics.enrollCloseButtonEdgePadding)
            }
        }
        .background(FaceIDMacOSTheme.panel)
    }

    /// Center is captured: the face frame gives way to the tick ring.
    private var isCircular: Bool { controller.ticksRevealed }

    private var cameraShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: isCircular ? OnboardingMetrics.cameraCircleDiameter / 2 : OnboardingMetrics.cameraSquareCornerRadius,
            style: .circular
        )
    }

    private var showsCloseButton: Bool {
        !controller.enrollmentComplete && !controller.showCheckmark
    }

    private var cameraTopPadding: CGFloat {
        style == .pill
            ? OnboardingMetrics.enrollCameraTopPaddingPill
            : OnboardingMetrics.enrollCameraTopPaddingNotch
    }

    private var cameraCluster: some View {
        ZStack {
            EnrollmentRingView(controller: controller)

            // Fills the ring while the camera starts up in the background, then blurs away
            // as the camera blurs in to take its place. Layered under the face frame.
            ZStack {
                if showsIdleAnimation {
                    MochiView(isActive: true)
                        .padding(OnboardingMetrics.enrollIdleAnimationSize * 0.2)
                        .frame(
                            width: OnboardingMetrics.enrollIdleAnimationSize,
                            height: OnboardingMetrics.enrollIdleAnimationSize
                        )
                        .clipShape(cameraShape)
                        .transition(.modifier(
                            active: BlurFade(radius: OnboardingMetrics.enrollIdleAnimationBlurOut, opacity: 0),
                            identity: BlurFade(radius: 0, opacity: 1)
                        ))
                }
            }
            .animation(
                .easeOut(
                    duration: showsIdleAnimation
                        ? OnboardingMetrics.enrollIntroBlurIn
                        : OnboardingMetrics.enrollIdleAnimationFadeOut
                ),
                value: showsIdleAnimation
            )

            // Holds the face from the very first frame, then rounds off into the circle and
            // fades as the ticks take over once center is captured.
            FaceFrameShape(
                cornerRadius: isCircular ? OnboardingMetrics.faceFrameSize / 2 : OnboardingMetrics.faceFrameCornerRadius,
                armLength: isCircular ? 0 : OnboardingMetrics.faceFrameArmLength
            )
            .stroke(.white, style: StrokeStyle(lineWidth: OnboardingMetrics.faceFrameLineWidth, lineCap: .round))
            .frame(width: OnboardingMetrics.faceFrameSize, height: OnboardingMetrics.faceFrameSize)
            .blur(radius: introShown ? 0 : OnboardingMetrics.enrollIntroBlurRadius)
            .opacity(introShown && !isCircular ? 1 : 0)
            .animation(OnboardingMetrics.faceFrameMorph, value: isCircular)
            .animation(.easeOut(duration: OnboardingMetrics.enrollIntroBlurIn), value: introShown)

            CameraPreviewView(session: controller.camera.session, faces: [])
                .frame(
                    width: OnboardingMetrics.cameraCircleDiameter,
                    height: OnboardingMetrics.cameraCircleDiameter
                )
                .clipShape(cameraShape)
                .animation(OnboardingMetrics.faceFrameMorph, value: isCircular)
                // Fades in out of a blur as the idle animation blurs away.
                .blur(radius: controller.cameraRevealed ? 0 : OnboardingMetrics.enrollRevealBlurRadius)
                .scaleEffect(controller.cameraRevealed ? 1 : OnboardingMetrics.enrollRevealStartScale)
                .opacity(controller.cameraRevealed ? 1 : 0)
                .animation(
                    .easeOut(duration: OnboardingMetrics.enrollRevealCameraFadeIn)
                        .delay(OnboardingMetrics.enrollRevealCameraDelay),
                    value: controller.cameraRevealed
                )
                // Finish: blurs away as it fades, mirroring how it arrived.
                .blur(radius: controller.cameraPreviewVisible ? 0 : OnboardingMetrics.enrollRevealBlurRadius)
                .opacity(controller.cameraPreviewVisible ? 1 : 0)
                .animation(
                    .easeInOut(duration: OnboardingMetrics.previewFadeOut),
                    value: controller.cameraPreviewVisible
                )
                .overlay {
                    if controller.isTooFar && controller.cameraRevealed && controller.cameraPreviewVisible && !controller.showCheckmark {
                        EnrollmentTooFarChevron()
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: controller.isTooFar)

            if controller.showCheckmark {
                AnimatedCheckmark(color: FaceIDMacOSTheme.capture, lineWidth: OnboardingMetrics.completionCheckmarkLineWidth)
                    .frame(
                        width: OnboardingMetrics.completionCheckmarkSize.width,
                        height: OnboardingMetrics.completionCheckmarkSize.height
                    )
                    .transition(.opacity)
                    .padding(.top, 4)
            }
        }
        .frame(
            width: OnboardingMetrics.enrollCameraClusterDiameter,
            height: OnboardingMetrics.enrollCameraClusterDiameter
        )
    }

    private var instructionLabel: some View {
        Text(controller.enrollmentInstruction)
            .font(FaceIDMacOSTheme.Font.instruction)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .id(controller.enrollmentInstruction)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.2), value: controller.enrollmentInstruction)
            .blur(radius: introShown ? 0 : OnboardingMetrics.enrollIntroBlurRadius)
            .opacity(introShown ? 1 : 0)
            .animation(
                .easeOut(
                    duration: introShown
                        ? OnboardingMetrics.enrollIntroBlurIn
                        : OnboardingMetrics.enrollInstructionFadeOut
                ),
                value: introShown
            )
    }
}

/// Four corner brackets of a rounded square. Animates to a full circle as the corner radius
/// reaches half the width and the arms shrink away.
private struct FaceFrameShape: Shape {
    var cornerRadius: CGFloat
    var armLength: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(cornerRadius, armLength) }
        set { (cornerRadius, armLength) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(cornerRadius, rect.width / 2)
        var corner = Path()
        corner.move(to: CGPoint(x: 0, y: radius + armLength))
        corner.addLine(to: CGPoint(x: 0, y: radius))
        corner.addArc(
            center: CGPoint(x: radius, y: radius), radius: radius,
            startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
        )
        corner.addLine(to: CGPoint(x: radius + armLength, y: 0))

        var path = Path()
        for turn in 0..<4 {
            let spin = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: CGFloat(turn) * .pi / 2)
                .translatedBy(x: -rect.width / 2, y: -rect.height / 2)
            path.addPath(corner, transform: spin)
        }
        return path
    }
}

/// Blur + fade as one transition state, for views that should arrive and leave soft.
private struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity)
    }
}

private struct EnrollmentCloseButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(isHovering ? 1 : 0.8))
                .frame(
                    width: OnboardingMetrics.enrollCloseButtonSize,
                    height: OnboardingMetrics.enrollCloseButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(tr("Close"))
    }
}

private struct EnrollmentTooFarChevron: View {
    var body: some View {
        Image(systemName: "chevron.up.2")
            .font(.system(size: OnboardingMetrics.enrollTooFarChevronSize, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
            .symbolEffect(.bounce.up.byLayer, options: .repeating)
            .accessibilityHidden(true)
    }
}

// MARK: - 9. Name

/// Asks who was just captured — for a recapture, pre-filled with the existing name so
/// this doubles as rename.
struct NameStepView: View {
    @Bindable var controller: OnboardingController

    private var trimmedName: String {
        controller.pendingName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "person.crop.circle.fill",
                title: tr("Name this face"),
                detail: tr("Used to tell enrolled faces apart when more than one person is set up on this Mac.")
            )

            Spacer(minLength: 2)

            PillTextField(placeholder: tr("Enter a name..."), text: $controller.pendingName, autofocus: true) {
                controller.confirmName()
            }

            if let error = controller.nameError {
                Text(error)
                    .font(FaceIDMacOSTheme.Font.rowDetail)
                    .foregroundStyle(FaceIDMacOSTheme.statusDenied)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: controller.nameStepPrimaryTitle, isEnabled: !trimmedName.isEmpty, isDefault: true) {
                    controller.confirmName()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

// MARK: - 10. Password

struct PasswordStepView: View {
    let controller: OnboardingController

    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "key.fill",
                title: tr("Enter your password"),
                detail: tr("Needed to unlock your Mac. It is encrypted and stored only on this device, and never leaves your Mac.")
            )

            Spacer(minLength: 2)

            PillSecureField(placeholder: tr("Enter password..."), text: $password, autofocus: true) {
                guard !password.isEmpty, !controller.isSavingPassword else { return }
                Task { _ = await controller.finish(password: password) }
            }

            if let error = controller.passwordError {
                Text(error)
                    .font(FaceIDMacOSTheme.Font.rowDetail)
                    .foregroundStyle(FaceIDMacOSTheme.statusDenied)
            }

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(
                    title: controller.isSavingPassword ? tr("Saving…") : tr("Confirm"),
                    isEnabled: !password.isEmpty && !controller.isSavingPassword,
                    isDefault: true
                ) {
                    Task { _ = await controller.finish(password: password) }
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

// MARK: - Looks (glasses, mask)

struct LooksStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "eyeglasses",
                title: tr("Glasses or a mask?"),
                detail: controller.lookError
                    ?? tr("Skip this and your Mac still tries to recognise you in them. For the best results, put yours on and scan it too.")
            )

            Spacer(minLength: 2)

            HStack(spacing: SettingsMetrics.optionItemSpacing) {
                ForEach(FaceLook.allCases) { look in
                    let isSaved = controller.savedLooks.contains(look)
                    SettingsOptionTile(
                        title: isSaved ? tr("%@ added", look.title) : look.title,
                        isSelected: isSaved,
                        action: { controller.scanLook(look) },
                        previewHeight: 56
                    ) {
                        HStack(spacing: 6) {
                            ForEach(isSaved ? ["checkmark"] : look.iconNames, id: \.self) { Image(systemName: $0) }
                        }
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(isSaved ? FaceIDMacOSTheme.accent : FaceIDMacOSTheme.textPrimary)
                    }
                }
            }
            .padding(.horizontal, 4)

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: controller.savedLooks.isEmpty ? tr("Skip") : tr("Continue"), isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

// MARK: - 11. Liveness

/// Picks the liveness strength right after setup is saved. Writes straight through to
/// `FaceIDMacOSSettings`, so whatever is selected when the user continues (or quits) is the
/// setting.
struct LivenessStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "eye.fill",
                title: tr("Liveness detection"),
                detail: tr("Checks that you're a live person, not a photo. Light is quicker. Heavy also needs a blink or a small head movement.")
            )

            Spacer(minLength: 2)

            OnboardingLivenessPicker()
                .padding(.horizontal, 4)

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: tr("Continue"), isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }
}

/// Settings' `LivenessModePicker` tiles plus an "Off" tile. Off is the same switch as
/// Settings' "Liveness detection" toggle; Light/Heavy also turn that switch back on.
private struct OnboardingLivenessPicker: View {
    @Bindable private var settings = FaceIDMacOSSettings.shared

    private enum Option: CaseIterable, Identifiable {
        case off, light, heavy

        var id: Self { self }

        var title: String {
            switch self {
            case .off: return tr("Off")
            case .light: return LivenessMode.light.title
            case .heavy: return LivenessMode.heavy.title
            }
        }

        /// Light/Heavy match `LivenessModePicker`'s icons.
        var iconName: String {
            switch self {
            case .off: return "xmark.circle.fill"
            case .light: return "sun.min.fill"
            case .heavy: return "sun.max.fill"
            }
        }
    }

    private var selection: Option {
        guard settings.livenessChecksEnabled else { return .off }
        switch settings.livenessMode {
        case .light: return .light
        case .heavy: return .heavy
        }
    }

    private func select(_ option: Option) {
        switch option {
        case .off:
            // Leaves `livenessMode` alone, so turning it back on in Settings
            // restores the last strength — same as the Settings toggle.
            settings.livenessChecksEnabled = false
        case .light:
            settings.livenessChecksEnabled = true
            settings.livenessMode = .light
        case .heavy:
            settings.livenessChecksEnabled = true
            settings.livenessMode = .heavy
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: SettingsMetrics.optionItemSpacing) {
            ForEach(Option.allCases) { option in
                let isSelected = selection == option
                SettingsOptionTile(
                    title: option.title,
                    isSelected: isSelected,
                    action: { select(option) },
                    previewHeight: SettingsMetrics.triggerOptionPreviewSize.height
                ) {
                    Image(systemName: option.iconName)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(SettingsOptionTile<EmptyView>.previewTint(isSelected: isSelected))
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .onboardingOptionTileColors()
    }
}

// MARK: - 12. Animation style

/// Picks the unlock animation. Each tap saves the setting and plays that style's real
/// scan → unlock cycle in the notch, which then hands the panel back to this step.
struct AnimationStyleStepView: View {
    let controller: OnboardingController
    @Bindable private var settings = FaceIDMacOSSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "sparkles",
                title: tr("Animation style")
            )

            Spacer(minLength: 2)

            HStack(alignment: .top, spacing: SettingsMetrics.optionItemSpacing) {
                ForEach(UnlockAnimationStyle.allCases) { style in
                    let isSelected = settings.effectiveUnlockAnimationStyle == style
                    SettingsOptionTile(
                        title: style.title,
                        isSelected: isSelected,
                        action: { selectAndPreview(style) },
                        previewHeight: SettingsMetrics.unlockAnimationOptionPreviewSize.height
                    ) {
                        if style == .none {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(SettingsOptionTile<EmptyView>.previewTint(isSelected: isSelected))
                        } else {
                            UnlockAnimationStylePreview(style: style)
                        }
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
            .onboardingOptionTileColors()

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: tr("Continue"), isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
    }

    /// None is Settings' "Show animation" toggle switched off. It keeps the last
    /// Minimal/Original pick so switching back on restores it.
    private func selectAndPreview(_ style: UnlockAnimationStyle) {
        guard style != .none else {
            settings.showUnlockAnimation = false
            return
        }
        settings.showUnlockAnimation = true
        settings.unlockAnimationStyle = style
        NotchOverlayController.shared.previewUnlockAnimationDuringOnboarding(style)
    }
}

// MARK: - 13. Triggers

struct TriggersStepView: View {
    let controller: OnboardingController
    @Bindable private var settings = FaceIDMacOSSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StepHeader(
                icon: "bolt.fill",
                title: tr("Triggers"),
                detail: tr("Choose when to look for your face. Pick as many as you like.")
            )

            Spacer(minLength: 2)

            HStack(alignment: .top, spacing: SettingsMetrics.optionItemSpacing) {
                UnlockTriggerTiles(selection: $settings.unlockTriggers)
            }
            .padding(.horizontal, 4)
            .onboardingOptionTileColors()

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: tr("Back"), style: .secondary) {
                    controller.back()
                }
                PillButton(title: tr("Continue"), isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FaceIDMacOSTheme.panel)
        .onChange(of: settings.unlockTriggers) { oldValue, newValue in
            // Same request Settings makes on first picking "On space". Onboarding already
            // required Accessibility, which covers it, so this is normally a no-op.
            if newValue.contains(.onSpace), !oldValue.contains(.onSpace),
               SpaceKeyMonitor.inputMonitoringAccess != .granted {
                SpaceKeyMonitor.requestInputMonitoringAccess()
            }
        }
    }
}

extension View {
    /// The notch panel is always black, but the Settings option tiles' colors adapt to
    /// the system appearance — pin them to their dark variants.
    func onboardingOptionTileColors() -> some View {
        environment(\.colorScheme, .dark)
    }
}

// MARK: - 14. Complete

struct CompleteStepView: View {
    var body: some View {
        HStack(spacing: 12) {
            Text(tr("You're all set"))
                .font(FaceIDMacOSTheme.Font.title)
                .foregroundStyle(FaceIDMacOSTheme.textPrimary)
            Spacer(minLength: 4)
            AnimatedCheckmark(color: .white, lineWidth: 5)
                .frame(width: 20, height: 15)
        }
        .onboardingContentHorizontalPadding()
        .padding(.top, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(FaceIDMacOSTheme.panel)
    }
}
