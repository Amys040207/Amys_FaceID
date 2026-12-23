//
//  FaceIDMacOSTheme.swift
//  faceid_macos
//
//  Color and type tokens, kept here so OnboardingStepViews/OnboardingControls don't
//  repeat the same hex literals everywhere.
//

import SwiftUI

enum FaceIDMacOSTheme {
    private static let accentRGB = (r: 0x34 / 255.0, g: 0x99 / 255.0, b: 0xFF / 255.0)
    static let accent = Color(red: accentRGB.r, green: accentRGB.g, blue: accentRGB.b)

    /// Face capture speaks in green, the way Face ID does — blue stays for buttons and choices.
    static let capture = Color(red: 0x32 / 255, green: 0xD7 / 255, blue: 0x4B / 255)
    static let tickIdle = Color.white.opacity(0.28)
    static let hairline = Color.white.opacity(0.09)
    static let accentFill = LinearGradient(
        colors: [Color(red: 0x4F / 255, green: 0xAB / 255, blue: 1), Color(red: 0x1F / 255, green: 0x7F / 255, blue: 0xF2 / 255)],
        startPoint: .top, endPoint: .bottom
    )
    /// Accent-derived shades for the light ribbons (intro and Places sweeps), shifted so layered streaks read
    /// as one body of light rather than several flat shapes.
    static let accentPale   = Color(red: 0xCF / 255, green: 0xE7 / 255, blue: 0xFF / 255)
    static let accentBright = Color(red: 0x7F / 255, green: 0xC2 / 255, blue: 0xFF / 255)
    static let accentDeep   = Color(red: 0x1F / 255, green: 0x6B / 255, blue: 0xD1 / 255)
    static let surface = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let surfaceRaised = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
    static let panel = Color.black
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0x9A / 255, green: 0x9A / 255, blue: 0xA0 / 255)
    static let textDetail = Color(red: 0xBD / 255, green: 0xBD / 255, blue: 0xBD / 255)
    static let placeholder = Color(red: 0x7A / 255, green: 0x7A / 255, blue: 0x7E / 255)
    static let statusGranted = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    static let statusDenied = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)

    enum Font {
        /// Scaled up so content reads clearly at the wider `OnboardingMetrics.panelWidth`.
        static let title = SwiftUI.Font.system(size: 26, weight: .bold)
        static let stepTitle = SwiftUI.Font.system(size: 20, weight: .semibold)
        static let button = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let rowTitle = SwiftUI.Font.system(size: 13, weight: .medium)
        static let grantLabel = SwiftUI.Font.system(size: 12, weight: .semibold)
        static let rowDetail = SwiftUI.Font.system(size: 11, weight: .regular)
        static let passwordCaption = SwiftUI.Font.system(size: 12, weight: .regular)
        static let passwordPlaceholder = SwiftUI.Font.system(size: 13, weight: .regular)
        static let instruction = SwiftUI.Font.system(size: 15, weight: .medium)
    }
}
