//
//  Localization.swift
//  faceid_macos
//
//  English lives in the code; Vietnamese in `Resources/vi.json`, keyed by the English. The app has its own language choice
//  rather than following macOS, and switching it redraws every open view at once. `tools/check_translations.py` finds text
//  that was missed.
//

import Foundation
import Observation
import Synchronization

nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case vietnamese = "vi"
    case english = "en"

    var id: Self { self }

    /// Always in the language itself, so anyone can find their own.
    var name: String {
        switch self {
        case .vietnamese: return "Tiếng Việt"
        case .english: return "English"
        }
    }

    static var current: AppLanguage {
        get { LanguageStore.shared.language }
        set { LanguageStore.shared.language = newValue }
    }
}

/// `text` in the chosen language. Each `%@` is replaced by the next of `values`.
nonisolated func tr(_ text: String, _ values: String...) -> String {
    let translated = AppLanguage.current == .vietnamese ? (vietnamese[text] ?? text) : text
    guard !values.isEmpty else { return translated }
    var parts = translated.components(separatedBy: "%@")[...]
    var result = parts.popFirst() ?? ""
    for (value, part) in zip(values, parts) { result += value + part }
    return result
}

/// Read once, and only if the app is ever shown in Vietnamese.
private nonisolated let vietnamese: [String: String] = {
    guard let url = Bundle.main.url(forResource: "vi", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [:] }
    return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
}()

/// Observable by hand because errors and camera code ask for text off the main actor too.
private nonisolated final class LanguageStore: Observable, Sendable {
    static let shared = LanguageStore()

    private static let key = "FaceIDMacOSSettings.language"
    private let registrar = ObservationRegistrar()
    private let stored: Mutex<AppLanguage>

    private init() {
        let chosen = UserDefaults.standard.string(forKey: Self.key).flatMap(AppLanguage.init(rawValue:))
        let isVietnameseMac = Locale.preferredLanguages.first?.hasPrefix("vi") ?? false
        stored = Mutex(chosen ?? (isVietnameseMac ? .vietnamese : .english))
    }

    var language: AppLanguage {
        get {
            registrar.access(self, keyPath: \.language)
            return stored.withLock { $0 }
        }
        set {
            registrar.withMutation(of: self, keyPath: \.language) { stored.withLock { $0 = newValue } }
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.key)
        }
    }
}
