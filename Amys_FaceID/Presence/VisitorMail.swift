//
//  VisitorMail.swift
//  Amys_FaceID
//
//  Mails each failed attempt to the user's own mailbox. Off until they connect one.
//

import Foundation
import Observation

@Observable
@MainActor
final class VisitorMail {
    static let shared = VisitorMail()

    private(set) var account: MailAccount?
    /// Why the last mail didn't go out, until one does.
    private(set) var problem: String?

    private static let fileURL = AppDataFolder.url.appending(path: "mail.enc")
    /// The Mac may have just woken up, with no network yet.
    private static let retryDelays: [Duration] = [.seconds(15), .seconds(120), .seconds(900)]

    private init() {
        reload()
        // The file can only be read while the session is on.
        NotificationCenter.default.addObserver(forName: .secureCredentialSessionDidChange, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reload() }
        }
    }

    func reload() {
        account = (try? Data(contentsOf: Self.fileURL))
            .flatMap { try? SecureCredentialManager.decrypt($0) }
            .flatMap { try? JSONDecoder().decode(MailAccount.self, from: $0) }
    }

    /// Saved only once a first mail has gone through.
    func connect(_ new: MailAccount) async throws {
        try await Self.deliver(
            subject: tr("Amys_FaceID is connected"),
            body: tr("From now on, failed attempts to unlock your Mac with a face will be sent here."), photo: nil, with: new
        )
        let data = try SecureCredentialManager.encrypt(JSONEncoder().encode(new))
        try FileManager.default.createDirectory(at: AppDataFolder.url, withIntermediateDirectories: true)
        try data.write(to: Self.fileURL, options: .atomic)
        account = new
        problem = nil
    }

    func disconnect() {
        account = nil
        problem = nil
        try? FileManager.default.removeItem(at: Self.fileURL)
    }

    func send(_ visit: Visit) {
        guard let account else { return }
        let body = tr("%@\nReason: %@", visit.dateText, visit.reasonText)
        let subject = tr("Someone tried to unlock your Mac")
        Task {
            for delay in [Duration.zero] + Self.retryDelays {
                try? await Task.sleep(for: delay)
                // Disconnected, or switched to another address, in the meantime.
                guard self.account == account || !SecureCredentialManager.isSessionUnlocked else { return }
                do {
                    try await Self.deliver(subject: subject, body: body, photo: visit.photo, with: account)
                    problem = nil
                    return
                } catch {
                    problem = error.localizedDescription
                    guard error as? MailError == .unreachable else { return }
                }
            }
        }
    }

    private nonisolated static func deliver(subject: String, body: String, photo: Data?, with account: MailAccount) async throws {
        try await Task.detached(priority: .utility) {
            try MailSender.send(subject: subject, body: body, photo: photo, with: account)
        }.value
    }
}
