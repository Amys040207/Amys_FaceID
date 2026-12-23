//
//  AmysFaceIDSettings.swift
//  Amys_FaceID
//
//  Backed directly by `UserDefaults.standard` — each property's `didSet`
//  writes through immediately, so there's no explicit "save" step.
//

import Foundation
import Observation

/// How long the Touch-ID-unlocked session may sit idle before it re-locks.
enum AutoLockInterval: Int, CaseIterable, Identifiable {
    case sevenDays = 7
    case fourteenDays = 14
    case thirtyDays = 30
    case never = 0

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .never: return tr("Never")
        case .sevenDays: return tr("7 days")
        case .fourteenDays: return tr("14 days")
        case .thirtyDays: return tr("30 days")
        }
    }

    /// `nil` means the session stays open until the app exits or the user
    /// explicitly locks it; the session key itself is never persisted in memory.
    var duration: TimeInterval? {
        self == .never ? nil : TimeInterval(rawValue) * 24 * 60 * 60
    }

    /// Position in `allCases`, used to drive the discrete 4-stop slider.
    var sliderIndex: Double {
        Double(Self.allCases.firstIndex(of: self) ?? 0)
    }

    static func from(sliderIndex: Double) -> AutoLockInterval {
        let clamped = Int(sliderIndex.rounded())
        return allCases.indices.contains(clamped) ? allCases[clamped] : .thirtyDays
    }
}

/// Unlock success/failure animation style shown in the notch overlay.
enum UnlockAnimationStyle: String, CaseIterable, Identifiable {
    case none
    case minimal
    case original

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return tr("None")
        case .minimal: return tr("Minimal")
        case .original: return tr("Full")
        }
    }

    /// The styles the picker offers; `.none` is still a valid stored value but is now produced by the "Show animation" toggle, not a tile.
    static let selectableCases: [UnlockAnimationStyle] = [.minimal, .original]
}

/// What can prompt Face Unlock. Multi-select; at least one is always kept
/// selected, since a Mac with none armed would never show the notch.
enum UnlockTrigger: String, CaseIterable, Identifiable {
    /// The display turned back on (see `LockEventKind.wake`).
    case onWake
    /// The screen just became locked, no wake involved.
    case onLock
    /// Pressing space on the lock screen starts a scan. The lock screen's
    /// Secure Event Input blocks normal event taps, so this is detected via
    /// IOKit HID instead (see `SpaceKeyMonitor`), requiring Input Monitoring.
    case onSpace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .onWake: return tr("On wake")
        case .onLock: return tr("On lock")
        case .onSpace: return tr("On space")
        }
    }

    var iconName: String {
        switch self {
        case .onWake: return "moon.fill"
        case .onLock: return "lock.laptopcomputer"
        case .onSpace: return "space"
        }
    }
}

@Observable
@MainActor
final class AmysFaceIDSettings {
    static let shared = AmysFaceIDSettings()

    private enum Key {
        // The prefix comes from the app's former name; changing it would lose everyone's settings.
        static let isFaceUnlockEnabled = "FaceIDMacOSSettings.isFaceUnlockEnabled"
        static let fillsSystemPrompts = "FaceIDMacOSSettings.fillsSystemPrompts"
        static let locksWhenAway = "FaceIDMacOSSettings.locksWhenAway"
        static let awayMinutes = "FaceIDMacOSSettings.awayMinutes"
        static let logsVisitors = "FaceIDMacOSSettings.logsVisitors"
        static let photographsVisitors = "FaceIDMacOSSettings.photographsVisitors"
        static let matchThreshold = "FaceIDMacOSSettings.matchThreshold"
        static let livenessChecksEnabled = "FaceIDMacOSSettings.livenessChecksEnabled"
        static let livenessMode = "FaceIDMacOSSettings.livenessMode"
        static let minimumFaceWidth = "FaceIDMacOSSettings.minimumFaceWidth"
        static let smallestFaceWidth = "FaceIDMacOSSettings.smallestFaceWidth"
        static let unlockAnimationStyle = "FaceIDMacOSSettings.unlockAnimationStyle"
        static let showUnlockAnimation = "FaceIDMacOSSettings.showUnlockAnimation"
        /// Legacy bool key — read once during migration, then ignored.
        static let playUnlockAnimation = "FaceIDMacOSSettings.playUnlockAnimation"
        static let unlockTriggers = "FaceIDMacOSSettings.unlockTriggers"
        static let retryOnHover = "FaceIDMacOSSettings.retryOnHover"
        static let faceDetectionSeconds = "FaceIDMacOSSettings.faceDetectionSeconds"
        static let autoRetryOnce = "FaceIDMacOSSettings.autoRetryOnce"
        static let hapticFeedbackEnabled = "FaceIDMacOSSettings.hapticFeedbackEnabled"
        static let playUnlockSound = "FaceIDMacOSSettings.playUnlockSound"
        static let edgeLightEnabled = "FaceIDMacOSSettings.edgeLightEnabled"
        static let edgeLightSensitivity = "FaceIDMacOSSettings.edgeLightSensitivity"
        static let showsInMenuBar = "FaceIDMacOSSettings.showsInMenuBar"
        static let preferredDisplayID = "FaceIDMacOSSettings.preferredDisplayID"
        static let preferredDisplayName = "FaceIDMacOSSettings.preferredDisplayName"
        static let autoLockIntervalDays = "FaceIDMacOSSettings.autoLockIntervalDays"
        static let defaultCameraID = "FaceIDMacOSSettings.defaultCameraID"
        static let builtInDisplayCameraID = "FaceIDMacOSSettings.builtInDisplayCameraID"
        static let externalDisplayCameraID = "FaceIDMacOSSettings.externalDisplayCameraID"
        static let hasCompletedOnboarding = "FaceIDMacOSSettings.hasCompletedOnboarding"
        static let onboardingResumeStep = "FaceIDMacOSSettings.onboardingResumeStep"
        static let onboardingSavedFaceID = "FaceIDMacOSSettings.onboardingSavedFaceID"
        static let hasAcknowledgedSecurityNotice = "FaceIDMacOSSettings.hasAcknowledgedSecurityNotice"
        static let placesEnabled = "FaceIDMacOSSettings.placesEnabled"
        static let trustedNetworks = "FaceIDMacOSSettings.trustedNetworks"
        static let trustedLocations = "FaceIDMacOSSettings.trustedLocations"
        static let placesShowsLockScreenNotice = "FaceIDMacOSSettings.placesShowsLockScreenNotice"
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    /// AppKit owns the actual status item. This callback keeps the persisted
    /// preference independent from that UI lifecycle.
    @ObservationIgnored private var menuBarVisibilityDidChange: ((Bool) -> Void)?

    var isFaceUnlockEnabled: Bool {
        didSet { defaults.set(isFaceUnlockEnabled, forKey: Key.isFaceUnlockEnabled) }
    }
    /// Offers face recognition on macOS's own password dialogs — see `SystemPromptCoordinator`.
    var fillsSystemPrompts: Bool {
        didSet { defaults.set(fillsSystemPrompts, forKey: Key.fillsSystemPrompts) }
    }
    /// Locks the Mac when its owner has left — see `WalkAwayLocker`.
    var locksWhenAway: Bool {
        didSet { defaults.set(locksWhenAway, forKey: Key.locksWhenAway) }
    }
    /// Minutes without mouse or keyboard use before each look. One of `awayMinuteChoices`.
    var awayMinutes: Int {
        didSet { defaults.set(awayMinutes, forKey: Key.awayMinutes) }
    }
    static let awayMinuteChoices = [1, 2, 5, 10]
    /// Remembers failed unlock attempts — see `VisitorLog`.
    var logsVisitors: Bool {
        didSet { defaults.set(logsVisitors, forKey: Key.logsVisitors) }
    }
    var photographsVisitors: Bool {
        didSet { defaults.set(photographsVisitors, forKey: Key.photographsVisitors) }
    }
    var matchThreshold: Float {
        didSet { defaults.set(matchThreshold, forKey: Key.matchThreshold) }
    }
    /// Master switch for liveness checking. Off means face recognition
    /// alone decides an unlock — a photo of the enrolled user would pass.
    var livenessChecksEnabled: Bool {
        didSet { defaults.set(livenessChecksEnabled, forKey: Key.livenessChecksEnabled) }
    }
    /// Light (deny-only) vs Heavy (deny plus a required proof of life) —
    /// see `LivenessMode`.
    var livenessMode: LivenessMode {
        didSet { defaults.set(livenessMode.rawValue, forKey: Key.livenessMode) }
    }
    /// Mirrored into `FaceRecognitionPipeline.minimumProminentFaceWidth` on
    /// every change, since that's read from a background `nonisolated` context.
    var minimumFaceWidth: Float {
        didSet {
            defaults.set(minimumFaceWidth, forKey: Key.smallestFaceWidth)
            FaceRecognitionPipeline.minimumProminentFaceWidth = minimumFaceWidth
        }
    }
    /// The remembered choice (`.minimal`/`.original` only); `showUnlockAnimation`
    /// tracks on/off separately so toggling back on restores the prior pick.
    /// Read `effectiveUnlockAnimationStyle`, not this, to decide what to show.
    var unlockAnimationStyle: UnlockAnimationStyle {
        didSet { defaults.set(unlockAnimationStyle.rawValue, forKey: Key.unlockAnimationStyle) }
    }
    var showUnlockAnimation: Bool {
        didSet { defaults.set(showUnlockAnimation, forKey: Key.showUnlockAnimation) }
    }

    /// What the overlay should actually render — the pick, or `.none` when
    /// animations are switched off entirely.
    var effectiveUnlockAnimationStyle: UnlockAnimationStyle {
        showUnlockAnimation ? unlockAnimationStyle : .none
    }

    /// Which signals arm Face Unlock. Persisted as raw-value strings; the
    /// setter refuses to store an empty set (see `UnlockTrigger`).
    var unlockTriggers: Set<UnlockTrigger> {
        didSet {
            // Belt-and-braces behind the picker's own min-one rule. This
            // reassignment re-enters didSet once, then terminates since the
            // corrected value is never itself empty.
            if unlockTriggers.isEmpty {
                unlockTriggers = oldValue.isEmpty ? Set(UnlockTrigger.allCases) : oldValue
            }
            defaults.set(unlockTriggers.map(\.rawValue), forKey: Key.unlockTriggers)
        }
    }
    var retryOnHover: Bool {
        didSet { defaults.set(retryOnHover, forKey: Key.retryOnHover) }
    }
    /// How long each scan cycle looks for a face before giving up. Must stay
    /// equal to `FaceUnlockCoordinator.scanWindowDuration` and
    /// `NotchOverlayController.scanTimeoutDuration`.
    var faceDetectionSeconds: Int {
        didSet {
            // Only reassign when clamping actually changes the value —
            // unconditional reassignment would recurse infinitely, since the
            // slider only ever produces already-in-range values.
            let clamped = min(max(faceDetectionSeconds, Self.faceDetectionRange.lowerBound),
                               Self.faceDetectionRange.upperBound)
            guard clamped == faceDetectionSeconds else {
                faceDetectionSeconds = clamped
                return
            }
            defaults.set(faceDetectionSeconds, forKey: Key.faceDetectionSeconds)
        }
    }
    var autoRetryOnce: Bool {
        didSet { defaults.set(autoRetryOnce, forKey: Key.autoRetryOnce) }
    }
    /// Trackpad haptic on hovering the notch/pill and on a successful unlock —
    /// see `NotchOverlayView`'s hover handler and `.onChange(of: controller.phase)`.
    var hapticFeedbackEnabled: Bool {
        didSet { defaults.set(hapticFeedbackEnabled, forKey: Key.hapticFeedbackEnabled) }
    }
    /// Chime on a successful face unlock — see `UnlockSound`.
    var playUnlockSound: Bool {
        didSet { defaults.set(playUnlockSound, forKey: Key.playUnlockSound) }
    }
    /// Lights the screen edges during a scan when the camera image is too dark — see `EdgeLightController`.
    var edgeLightEnabled: Bool {
        didSet { defaults.set(edgeLightEnabled, forKey: Key.edgeLightEnabled) }
    }
    var edgeLightSensitivity: EdgeLightSensitivity {
        didSet { defaults.set(edgeLightSensitivity.rawValue, forKey: Key.edgeLightSensitivity) }
    }
    /// Hiding the status item does not quit Amys_FaceID; a relaunch still routes
    /// through `AppDelegate.applicationShouldHandleReopen` to show Settings.
    var showsInMenuBar: Bool {
        didSet {
            defaults.set(showsInMenuBar, forKey: Key.showsInMenuBar)
            menuBarVisibilityDidChange?(showsInMenuBar)
        }
    }

    /// Bound once by `AppDelegate` after AppKit has finished launching. The
    /// initial call applies the stored preference as well as subsequent edits.
    func bindMenuBarVisibility(_ handler: @escaping (Bool) -> Void) {
        menuBarVisibilityDidChange = handler
        handler(showsInMenuBar)
    }

    static let faceDetectionRange = 3...10

    /// Which display Face Unlock shows on. `nil` means `NotchGeometry.preferredScreen()`'s
    /// default, re-evaluated live; a pinned display has deliberately no
    /// fallback if disconnected (see `FaceUnlockCoordinator.evaluateTrigger()`).
    var preferredDisplayID: String? {
        didSet { defaults.set(preferredDisplayID, forKey: Key.preferredDisplayID) }
    }
    /// The chosen display's name at pick time — cosmetic only, so the row can
    /// show something recognizable when that display is disconnected.
    var preferredDisplayName: String? {
        didSet { defaults.set(preferredDisplayName, forKey: Key.preferredDisplayName) }
    }
    /// Enforced by `SessionAutoLocker`, not here — this is only the stored
    /// preference.
    var autoLockInterval: AutoLockInterval {
        didSet { defaults.set(autoLockInterval.rawValue, forKey: Key.autoLockIntervalDays) }
    }
    /// Device `uniqueID`s, not device objects — devices can disconnect/
    /// reconnect between launches, but their unique ID is stable.
    var defaultCameraID: String? {
        didSet { defaults.set(defaultCameraID, forKey: Key.defaultCameraID) }
    }
    var builtInDisplayCameraID: String? {
        didSet { defaults.set(builtInDisplayCameraID, forKey: Key.builtInDisplayCameraID) }
    }
    var externalDisplayCameraID: String? {
        didSet { defaults.set(externalDisplayCameraID, forKey: Key.externalDisplayCameraID) }
    }

    /// Gates first-run onboarding — `AppDelegate` shows it instead of the
    /// Settings window until this is `true`. Set once, by `OnboardingController`
    /// on the true first-run flow reaching `.complete`.
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }
    /// Where to resume first-run onboarding if the app quit mid-flow; `nil`
    /// starts fresh at `.intro`. Steps depending on in-memory capture state
    /// collapse to `.preSetup` before storing, since that state doesn't
    /// survive a relaunch — see `OnboardingStep.resumeTarget`.
    var onboardingResumeStep: OnboardingStep? {
        didSet { defaults.set(onboardingResumeStep?.rawValue, forKey: Key.onboardingResumeStep) }
    }
    /// The face an unfinished first-run onboarding already saved (it's committed at the
    /// password step, before liveness). A relaunched flow that re-enrolls overwrites this
    /// identity instead of adding a second one. Cleared when onboarding completes.
    var onboardingSavedFaceID: UUID? {
        didSet { defaults.set(onboardingSavedFaceID?.uuidString, forKey: Key.onboardingSavedFaceID) }
    }
    /// Gates the one-time post-update notice for users who completed onboarding before the
    /// security-disclaimer step existed. Set alongside `hasCompletedOnboarding` for anyone
    /// finishing normal onboarding (which now includes that step), and separately by
    /// `OnboardingController.startPostUpdateNotice()` once the standalone catch-up notice is
    /// acknowledged. Defaults `false`, so an upgrading 1.0 install (where this key has never
    /// been written) correctly triggers the catch-up flow once.
    var hasAcknowledgedSecurityNotice: Bool {
        didSet { defaults.set(hasAcknowledgedSecurityNotice, forKey: Key.hasAcknowledgedSecurityNotice) }
    }

    /// Places: when on, Face Unlock only runs on a trusted network or at a trusted location — see `PlacesMonitor`.
    var placesEnabled: Bool {
        didSet { defaults.set(placesEnabled, forKey: Key.placesEnabled) }
    }
    var trustedNetworks: [TrustedNetwork] {
        didSet { Self.store(trustedNetworks, forKey: Key.trustedNetworks, in: defaults) }
    }
    var trustedLocations: [TrustedLocation] {
        didSet { Self.store(trustedLocations, forKey: Key.trustedLocations, in: defaults) }
    }
    /// While Places has Amys_FaceID paused, the lock screen still shows the notch — minimal style, Amys_FaceID mark on the left and
    /// a location arrow that crosses itself out on the right — instead of nothing. See `NotchOverlayController.armPlacesNotice()`.
    var placesShowsLockScreenNotice: Bool {
        didSet { defaults.set(placesShowsLockScreenNotice, forKey: Key.placesShowsLockScreenNotice) }
    }

    private static func store<T: Encodable>(_ value: T, forKey key: String, in defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String, in defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private init() {
        // Enabled by default — onboarding already enrolled a face and set a
        // password specifically to use Face Unlock.
        isFaceUnlockEnabled = defaults.object(forKey: Key.isFaceUnlockEnabled) as? Bool ?? true
        // Off by default: these dialogs grant admin rights, so using a face for them is opt-in.
        fillsSystemPrompts = defaults.object(forKey: Key.fillsSystemPrompts) as? Bool ?? false
        // Off by default: every look turns the camera light on.
        locksWhenAway = defaults.object(forKey: Key.locksWhenAway) as? Bool ?? false
        awayMinutes = (defaults.object(forKey: Key.awayMinutes) as? Int)
            .flatMap { Self.awayMinuteChoices.contains($0) ? $0 : nil } ?? 2
        logsVisitors = defaults.object(forKey: Key.logsVisitors) as? Bool ?? true
        // Off by default: these are photos of other people.
        photographsVisitors = defaults.object(forKey: Key.photographsVisitors) as? Bool ?? false
        // Matches `MatchConfidenceLevel.standard` — see RecognitionSettingsPage.swift.
        matchThreshold = defaults.object(forKey: Key.matchThreshold) as? Float ?? 0.63
        livenessChecksEnabled = defaults.object(forKey: Key.livenessChecksEnabled) as? Bool ?? true
        // Light by default — Heavy requires a blink/pose/depth signal a
        // still, non-blinking user may never produce, while Light still
        // catches the main attack (a photo on a phone screen).
        livenessMode = defaults.string(forKey: Key.livenessMode)
            .flatMap(LivenessMode.init(rawValue:)) ?? .light
        // Matches `DetectionDistanceLevel.standard` — see RecognitionSettingsPage.swift.
        // The old key's levels all stopped within about a metre; whoever chose one keeps the same step of the slider.
        let earlierWidth = defaults.object(forKey: Key.minimumFaceWidth) as? Float
        let sameStep: Float
        switch earlierWidth {
        case let width? where width > 0.21: sameStep = 0.15
        case let width? where width < 0.13: sameStep = 0.04
        case let width? where width < 0.17: sameStep = 0.05
        default: sameStep = 0.07
        }
        minimumFaceWidth = defaults.object(forKey: Key.smallestFaceWidth) as? Float ?? sameStep

        // Resolve the stored style first, `.none` included, then split it
        // into the pick + the on/off flag the UI now works in.
        let storedStyle: UnlockAnimationStyle
        if let raw = defaults.string(forKey: Key.unlockAnimationStyle),
           let style = UnlockAnimationStyle(rawValue: raw) {
            storedStyle = style
        } else if let legacy = defaults.object(forKey: Key.playUnlockAnimation) as? Bool {
            // Migrate the oldest on/off toggle: off → none, on → original.
            storedStyle = legacy ? .original : .none
        } else {
            storedStyle = .original
        }
        // A stored `.none` becomes "off, remembering .original" so
        // switching back on has something to restore.
        unlockAnimationStyle = storedStyle == .none ? .original : storedStyle
        showUnlockAnimation = defaults.object(forKey: Key.showUnlockAnimation) as? Bool
            ?? (storedStyle != .none)

        // On wake/lock by default, not on space — `.onSpace` needs Input
        // Monitoring, which a fresh install shouldn't request unprompted.
        let storedTriggers = (defaults.array(forKey: Key.unlockTriggers) as? [String])?
            .compactMap { raw -> UnlockTrigger? in
                // "onActivity" was merged into "onWake"; keep old installs working.
                if raw == "onActivity" { return .onWake }
                return UnlockTrigger(rawValue: raw)
            }
        unlockTriggers = storedTriggers.map(Set.init).flatMap { $0.isEmpty ? nil : $0 }
            ?? [.onWake, .onLock]
        retryOnHover = defaults.object(forKey: Key.retryOnHover) as? Bool ?? true
        faceDetectionSeconds = (defaults.object(forKey: Key.faceDetectionSeconds) as? Int)
            .map { min(max($0, Self.faceDetectionRange.lowerBound), Self.faceDetectionRange.upperBound) }
            ?? 5
        autoRetryOnce = defaults.object(forKey: Key.autoRetryOnce) as? Bool ?? false
        hapticFeedbackEnabled = defaults.object(forKey: Key.hapticFeedbackEnabled) as? Bool ?? true
        // Off by default: an audible chime on the lock screen is opt-in.
        playUnlockSound = defaults.object(forKey: Key.playUnlockSound) as? Bool ?? false
        // On by default: it only ever appears mid-scan in a room too dark to recognise a face anyway.
        edgeLightEnabled = defaults.object(forKey: Key.edgeLightEnabled) as? Bool ?? true
        edgeLightSensitivity = (defaults.object(forKey: Key.edgeLightSensitivity) as? Int)
            .flatMap(EdgeLightSensitivity.init(rawValue:)) ?? .standard
        // Keep the icon available for existing and new installs unless the
        // user explicitly opts into the background-only mode.
        showsInMenuBar = defaults.object(forKey: Key.showsInMenuBar) as? Bool ?? true
        preferredDisplayID = defaults.string(forKey: Key.preferredDisplayID)
        preferredDisplayName = defaults.string(forKey: Key.preferredDisplayName)

        // Defaults to 30 days
        autoLockInterval = (defaults.object(forKey: Key.autoLockIntervalDays) as? Int)
            .flatMap(AutoLockInterval.init(rawValue:)) ?? .thirtyDays
        defaultCameraID = defaults.string(forKey: Key.defaultCameraID)
        builtInDisplayCameraID = defaults.string(forKey: Key.builtInDisplayCameraID)
        externalDisplayCameraID = defaults.string(forKey: Key.externalDisplayCameraID)

        hasCompletedOnboarding = defaults.object(forKey: Key.hasCompletedOnboarding) as? Bool ?? false
        onboardingResumeStep = defaults.string(forKey: Key.onboardingResumeStep)
            .flatMap(OnboardingStep.init(rawValue:))
        onboardingSavedFaceID = defaults.string(forKey: Key.onboardingSavedFaceID)
            .flatMap(UUID.init(uuidString:))
        hasAcknowledgedSecurityNotice = defaults.object(forKey: Key.hasAcknowledgedSecurityNotice) as? Bool ?? false

        // Off by default: Places only ever narrows where Amys_FaceID runs, and needs Location access the user grants from its page.
        placesEnabled = defaults.object(forKey: Key.placesEnabled) as? Bool ?? false
        trustedNetworks = Self.load([TrustedNetwork].self, forKey: Key.trustedNetworks, in: defaults) ?? []
        trustedLocations = Self.load([TrustedLocation].self, forKey: Key.trustedLocations, in: defaults) ?? []
        // Off by default: opt-in from the Places page.
        placesShowsLockScreenNotice = defaults.object(forKey: Key.placesShowsLockScreenNotice) as? Bool ?? false

        // Push into the nonisolated mirror immediately, or FaceRecognitionPipeline
        // would keep its own default until the slider is first touched.
        FaceRecognitionPipeline.minimumProminentFaceWidth = minimumFaceWidth
    }
}
