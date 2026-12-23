//
//  SystemPasswordPrompt.swift
//  faceid_macos
//
//  Finds macOS's own "enter your password" dialogs and fills them in. Only processes signed by Apple with one of the
//  identifiers below count, checked against the running code rather than its name: anything can draw a window that looks
//  like a password dialog, and this must never hand the Mac password to one.
//

import AppKit
import ApplicationServices
import Security

nonisolated struct SystemPasswordPrompt: Equatable, Sendable {
    let windowID: CGWindowID
    let pid: pid_t
    /// Global screen coordinates, top-left origin.
    let bounds: CGRect

    private static let trustedIdentifiers = [
        "com.apple.SecurityAgent",
        "com.apple.LocalAuthenticationRemoteService",
        "com.apple.LocalAuthentication.UIAgent",
    ]
    /// Cheap pre-filter on the window list, so the signature check only runs on likely owners.
    private static let ownerNames: Set<String> = ["SecurityAgent", "LocalAuthenticationRemoteService", "coreautha"]

    /// The frontmost genuine prompt with a password field for this user, if one is on screen. Blocking.
    static func current() -> SystemPasswordPrompt? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for window in windows {
            guard let owner = window[kCGWindowOwnerName as String] as? String, ownerNames.contains(owner),
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let windowID = window[kCGWindowNumber as String] as? CGWindowID,
                  let boundsInfo = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo), bounds.width > 150, bounds.height > 80 else { continue }
            let prompt = SystemPasswordPrompt(windowID: windowID, pid: pid, bounds: bounds)
            if prompt.isGenuine, prompt.passwordField() != nil { return prompt }
        }
        return nil
    }

    private var isGenuine: Bool {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: pid] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else { return false }
        return Self.trustedIdentifiers.contains { identifier in
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString("anchor apple and identifier \"\(identifier)\"" as CFString, [], &requirement)
                    == errSecSuccess, let requirement else { return false }
            return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
        }
    }

    // MARK: - Filling

    enum FillError: Error { case promptGone }

    /// Puts the password in the field and confirms. Everything is checked again here, right before anything sensitive is
    /// read, since the scan took a few seconds. Blocking.
    func fill() throws {
        guard isGenuine, let (field, window) = passwordField() else { throw FillError.promptGone }
        var bytes = try SecureCredentialManager.readPassword()
        defer { bytes.resetBytes(in: 0..<bytes.count) }

        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        // Written to this exact element, so it can't land anywhere else.
        if let text = String(data: bytes, encoding: .utf8),
           AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success,
           Self.string(field, kAXValueAttribute)?.isEmpty == false,
           let button = Self.element(window, kAXDefaultButtonAttribute),
           AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
            return
        }
        // Fields that refuse a direct value still take keystrokes, sent to the prompt's process only.
        try KeystrokeInjector.typeAndReturn(bytes, into: pid) { passwordField() != nil }
    }

    // MARK: - Accessibility tree

    /// The secure field and its window. `nil` when the prompt names a different account: the stored password isn't theirs.
    private func passwordField() -> (field: AXUIElement, window: AXUIElement)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        for window in Self.elements(app, kAXWindowsAttribute) {
            var secure: AXUIElement?
            var names: [String] = []
            Self.walk(window, depth: 0) { element in
                guard Self.string(element, kAXRoleAttribute) == kAXTextFieldRole else { return }
                if Self.string(element, kAXSubroleAttribute) == kAXSecureTextFieldSubrole {
                    secure = secure ?? element
                } else if let name = Self.string(element, kAXValueAttribute), !name.isEmpty {
                    names.append(name)
                }
            }
            guard let secure else { continue }
            guard names.allSatisfy({ $0 == NSUserName() || $0 == NSFullUserName() }) else { return nil }
            return (secure, window)
        }
        return nil
    }

    private static func walk(_ element: AXUIElement, depth: Int, visit: (AXUIElement) -> Void) {
        guard depth < 12 else { return }
        visit(element)
        for child in elements(element, kAXChildrenAttribute) { walk(child, depth: depth + 1, visit: visit) }
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    private static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        value(element, attribute) as? [AXUIElement] ?? []
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}
