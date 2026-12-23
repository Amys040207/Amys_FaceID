//
//  VisitorLog.swift
//  Amys_FaceID
//
//  Remembers when someone tried to unlock this Mac by face and couldn't, with a photo if the user asked for one. Encrypted
//  under the same key as the enrolled faces, never leaves the Mac, and forgets on its own.
//

import AppKit
import ImageIO
import Observation
import UniformTypeIdentifiers

struct Visit: Codable, Identifiable, Equatable {
    enum Reason: String, Codable {
        case notRecognized
        case notLive
    }

    var id = UUID()
    let date: Date
    let reason: Reason
    /// A small JPEG of the face.
    let photo: Data?

    var reasonText: String { reason == .notLive ? tr("Maybe a photo or a screen") : tr("Face not recognized") }

    var dateText: String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: AppLanguage.current.rawValue)))
    }
}

@Observable
@MainActor
final class VisitorLog {
    static let shared = VisitorLog()

    private(set) var visits: [Visit] = []

    static let keptDays = 30
    private static let keptVisits = 50
    /// Retries by the same person moments apart count as one visit.
    private static let sameVisit: TimeInterval = 60
    private static let photoEdge = 320

    private static let fileURL = AppDataFolder.url.appending(path: "visitors.enc")

    private init() {
        // Keeps the promise about old photos even if nobody opens the page: once at launch, then daily.
        Task { [weak self] in
            while let self {
                self.reload()
                self.removeExpiredFile()
                try? await Task.sleep(for: .seconds(86_400), tolerance: .seconds(3_600))
            }
        }
        reload()
        // The file can only be read while the session is on.
        NotificationCenter.default.addObserver(forName: .secureCredentialSessionDidChange, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reload() }
        }
    }

    func record(_ reason: Visit.Reason, face: CGImage?) {
        let settings = AmysFaceIDSettings.shared
        guard settings.logsVisitors, SecureCredentialManager.isSessionUnlocked else { return }
        if let last = visits.first, Date().timeIntervalSince(last.date) < Self.sameVisit { return }
        let photo = settings.photographsVisitors ? face.flatMap(Self.jpeg) : nil
        let visit = Visit(date: Date(), reason: reason, photo: photo)
        visits.insert(visit, at: 0)
        forgetOld()
        save()
        VisitorMail.shared.send(visit)
    }

    func remove(_ visit: Visit) {
        visits.removeAll { $0.id == visit.id }
        save()
    }

    func removeAll() {
        visits = []
        try? FileManager.default.removeItem(at: Self.fileURL)
    }

    /// Called when the page opens too, so an old photo is never shown past its time.
    func reload() {
        guard SecureCredentialManager.isSessionUnlocked,
              let data = try? Data(contentsOf: Self.fileURL),
              let plaintext = try? SecureCredentialManager.decrypt(data),
              let stored = try? JSONDecoder().decode([Visit].self, from: plaintext) else {
            visits = []
            return
        }
        visits = stored
        forgetOld()
        if visits.count != stored.count { save() }
    }

    /// While the session is off the file can't be read, but if it wasn't touched for this long everything in it is too old.
    private func removeExpiredFile() {
        guard let saved = try? FileManager.default.attributesOfItem(atPath: Self.fileURL.path)[.modificationDate] as? Date,
              Date().timeIntervalSince(saved) > TimeInterval(Self.keptDays) * 86_400 else { return }
        removeAll()
    }

    private func forgetOld() {
        let oldest = Date().addingTimeInterval(-TimeInterval(Self.keptDays) * 86_400)
        visits = Array(visits.filter { $0.date > oldest }.prefix(Self.keptVisits))
    }

    private func save() {
        guard !visits.isEmpty else {
            removeAll()
            return
        }
        guard let plaintext = try? JSONEncoder().encode(visits), let data = try? SecureCredentialManager.encrypt(plaintext) else { return }
        try? FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationImageMaxPixelSize: photoEdge,
            kCGImageDestinationLossyCompressionQuality: 0.7,
        ] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
