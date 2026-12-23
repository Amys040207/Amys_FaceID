//
//  SettingsMetrics.swift
//  faceid_macos
//
//  Design tokens for the Settings window — one file to tune sizing/color
//  in rather than scattered literals.
//

import SwiftUI

enum SettingsMetrics {
    static let windowSize = CGSize(width: 720, height: 580)
    /// No corner radius token: the window's outer corner is AppKit's own native mask (see WindowConfiguringView).

    // MARK: - Sidebar and header

    static let sidebarWidth: CGFloat = 196
    static let sidebarItemHeight: CGFloat = 34
    static let sidebarItemRadius: CGFloat = 9
    static let sidebarBadgeSize: CGFloat = 22
    static let sidebarFont = Font.system(size: 13, weight: .medium)
    /// Clears the traffic lights, which AppKit draws at the top of the sidebar.
    static let headerHeight: CGFloat = 52
    static let headerButtonHeight: CGFloat = 28
    static let headerButtonFont = Font.system(size: 12, weight: .medium)
    static let pageTitleFont = Font.system(size: 20, weight: .bold)
    static let pageChangeAnimation = Animation.easeOut(duration: 0.16)
    static let pageBottomInset: CGFloat = 24
    /// Opaque, unlike the sidebar: text stays crisp and scrolling never has to re-blend the desktop behind it.
    static let contentBackground = adaptiveColor(
        dark: NSColor(red: 0x1E / 255, green: 0x1E / 255, blue: 0x20 / 255, alpha: 1),
        light: NSColor(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF7 / 255, alpha: 1)
    )

    /// How much of the sidebar material's own frosted tint to keep; lower lets more of the desktop's colour through.
    static let windowMaterialTintOpacityDark: Float = 0.9
    static let windowMaterialTintOpacityLight: Float = 0.99

    // MARK: - Popup (see SettingsPopup)

    /// Scale-up / scale-down of the centred card and its backdrop.
    static let popupAnimation = Animation.spring(response: 0.36, dampingFraction: 0.84)
    /// The card grows from this scale as it appears.
    static let popupInitialScale: CGFloat = 0.88
    /// Opacity the whole window content (pages, header, tab bar) fades to
    /// behind the card — 0 leaves just the window's glass.
    static let popupBackdropOpacity: Double = 0
    /// Blur the card sharpens from as it scales in (and blurs into as it leaves).
    static let popupEntranceBlur: CGFloat = 10
    /// Content width inside the card (before `popupPadding`).
    static let popupWidth: CGFloat = 270
    static let popupPadding: CGFloat = 22
    /// The card uses SettingsRow's fill and border; only the radius is its own.
    static let popupCornerRadius: CGFloat = 28

    /// Light-mode values match the exact resolved alpha AppKit's own
    /// `NSColor.labelColor`/`.secondaryLabelColor` use (`black @ 0.85`/`0.50`),
    /// so text reads with the same contrast as every other native app.
    static let textPrimary = adaptiveColor(
        dark: NSColor(red: 0xEE / 255, green: 0xEE / 255, blue: 0xEE / 255, alpha: 1),
        light: NSColor(white: 0, alpha: 0.85)
    )
    static let textSecondary = adaptiveColor(
        dark: NSColor(red: 0xBF / 255, green: 0xBF / 255, blue: 0xBF / 255, alpha: 1),
        light: NSColor(white: 0, alpha: 0.50)
    )
    static let textTertiary = adaptiveColor(
        dark: NSColor(red: 0x99 / 255, green: 0x99 / 255, blue: 0x99 / 255, alpha: 1),
        light: NSColor(white: 0, alpha: 0.4)
    )

    static let rowHeight: CGFloat = 44
    static let rowRadius: CGFloat = 14
    static let rowColor = adaptiveColor(
        dark: NSColor(white: 1, alpha: 0.06),
        light: NSColor(white: 1, alpha: 1)
    )
    static let rowBorder = adaptiveColor(
        dark: NSColor(white: 1, alpha: 0.08),
        light: NSColor(white: 0, alpha: 0.08)
    )
    static let rowBorderWidth: CGFloat = 1
    static let rowFont = Font.system(size: 13, weight: .regular)
    static let rowSpacing: CGFloat = 12
    static let rowHorizontalInset: CGFloat = 14
    /// Shared cap on a row's subtitle width — keeps a longer explanatory
    /// line from stretching toward the trailing control/tiles, and keeps
    /// every subtitle (plain rows and `SettingsLabeledOptionRow` alike)
    /// wrapping at the same width.
    static let rowSubtitleMaxWidth: CGFloat = 260
    /// Two-line slider rows size to their content instead of `rowHeight`;
    /// this keeps their total height visually in step with single-line rows
    /// in the same group.
    static let sliderRowVerticalPadding: CGFloat = 12

    /// Neutral (non-accent, non-destructive) button fill — the resting state
    /// of `HoldToConfirmButton`, which only turns red as it fills.
    static let neutralButtonFill = adaptiveColor(
        dark: NSColor(white: 1, alpha: 0.14),
        light: NSColor(white: 0, alpha: 0.10)
    )
    static let destructiveFill = Color(red: 0xE0 / 255, green: 0x3B / 255, blue: 0x2F / 255)

    /// Centered empty/locked-state block (icon, caption, action button).
    static let emptyStateIconSize: CGFloat = 34
    static let emptyStateSpacing: CGFloat = 12
    static let emptyStateMinHeight: CGFloat = 340
    /// Crossfade between the locked and unlocked states of the Password page.
    static let stateTransitionAnimation = Animation.easeInOut(duration: 0.28)
    /// A list row being added or removed: it un-blurs and opens up, or
    /// blurs, fades and closes up (see CollapseTransition). No bounce — an
    /// overshoot would briefly push the gap past its size.
    static let rowTransitionAnimation = Animation.smooth(duration: 0.4)
    /// How blurred the row is while hidden.
    static let rowTransitionBlur: CGFloat = 8
    /// After the add-location popup starts closing, how long before the new
    /// row opens up — so it plays once the page is visible again.
    static let rowAddAfterPopupDelay: Duration = .milliseconds(220)

    /// Taller card used by multi-option pickers (e.g. Unlock Animation).
    static let optionCardVerticalPadding: CGFloat = 14
    static let optionPreviewHeight: CGFloat = 58
    /// Fixed-size tiles for pickers that share their row with a leading
    /// title (`SettingsLabeledOptionRow`) instead of spanning the card.
    static let triggerOptionPreviewSize = CGSize(width: 70, height: 44)
    static let unlockAnimationOptionPreviewSize = CGSize(width: 112, height: 76)
    static let optionPreviewCornerRadius: CGFloat = 13
    static let optionPreviewFill = adaptiveColor(
        dark: NSColor(white: 1, alpha: 0.05),
        light: NSColor(white: 0, alpha: 0.05)
    )
    /// Fill for trailing menu/picker pills inside settings rows — stronger
    /// than `optionPreviewFill` so it still reads against `rowColor`.
    static let pickerPillFill = adaptiveColor(
        dark: NSColor(white: 1, alpha: 0.05),
        light: NSColor(white: 0, alpha: 0.10)
    )
    /// Accent wash over `optionPreviewFill` when the tile is selected.
    static let optionPreviewSelectedTintOpacity: CGFloat = 0.12
    static let optionLabelFont = Font.system(size: 12, weight: .medium)
    /// Cancels out the stroke width, so the ring sits exactly on the tile's edge.
    static let optionSelectionOutset: CGFloat = -2
    static let optionSelectionStrokeWidth: CGFloat = 2
    static let optionItemSpacing: CGFloat = 10
    /// Zero-offset soft edge so the preview tiles lift evenly on all sides.
    static let optionPreviewShadowColor = Color.black.opacity(0.06)
    static let optionPreviewShadowRadius: CGFloat = 4
    /// Dark-mode-only ring drawn just outside the rowBorder stroke.
    /// Clear in light mode so the overlay can stay unconditional.
    static let optionPreviewOuterStroke = adaptiveColor(
        dark: NSColor(white: 0.1, alpha: 0.35),
        light: NSColor(white: 0, alpha: 0)
    )
    static let optionPreviewOuterStrokeWidth: CGFloat = 1
    static let optionPreviewBorderWidth: CGFloat = 1
    static let sectionTitleFont = Font.system(size: 12, weight: .semibold)
    static let sectionTitleHorizontalInset: CGFloat = 10
    static let sectionTitleVerticalPadding: CGFloat = 8

    /// Page content's inset from the window's side edges; the header's
    /// trailing button lines up with it.
    static let contentHorizontalPadding: CGFloat = 22

    // MARK: - Capture-quality tick strip (Your Face)
    //
    // One tick per stored sample, colored by `FaceSample.QualityTier`.
    // Fixed literals rather than `adaptiveColor` — semantic red/amber/green
    // that reads correctly against both dark and light content panels.

    static let qualityPoorColor = Color(red: 0xFF / 255, green: 0x54 / 255, blue: 0x54 / 255)
    static let qualityFairColor = Color(red: 0xFF / 255, green: 0xBE / 255, blue: 0x54 / 255)
    static let qualityGoodColor = Color(red: 0x85 / 255, green: 0xFF / 255, blue: 0x77 / 255)
    /// Samples with no recorded score — enrollments predating per-sample
    /// quality. Deliberately neutral: unrated is not the same as poor.
    static let qualityUnratedColor = adaptiveColor(
        dark: NSColor(white: 1, alpha: 0.22),
        light: NSColor(white: 0, alpha: 0.20)
    )

    /// A setting that works but has a catch (e.g. an iPhone camera that can't be used on the lock screen). Same amber
    /// as `qualityFairColor`, named for what it means here.
    static let cautionColor = qualityFairColor

    static let qualityTickWidth: CGFloat = 3.5
    static let qualityTickSpacing: CGFloat = 5.5
    static let qualityTickHeight: CGFloat = 26
    /// Caps the strip so an identity with an unusual number of samples
    /// compresses its ticks rather than running off the card.
    static let qualityStripMaxWidth: CGFloat = 250

    static let buttonBackgroundColor = Color(red: 0x3F / 255, green: 0x3F / 255, blue: 0x3F / 255)

    /// Resolves live against the current system appearance rather than a
    /// value fixed at evaluation time.
    private static func adaptiveColor(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}
