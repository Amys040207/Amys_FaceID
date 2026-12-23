//
//  FaceEnrollmentStore.swift
//  Amys_FaceID
//
//  Persisted encrypted under the same Touch-ID-gated session key as the stored Mac password (see SecureFaceStore);
//  `isLocked`/`reloadIfUnlocked()` let the UI distinguish "locked" from "nothing enrolled."
//

import Foundation
import Observation

struct FaceSample: Codable, Equatable {
    let embedding: [Float]
    /// Which guided-enrollment pose this came from, or nil for untagged captures (e.g. Face Lab's manual capture).
    let pose: String?
    let capturedAt: Date
    /// Vision's capture-quality score (0...1), or nil if unavailable.
    let quality: Float?
    /// Whether a mask was worn. Nil for samples saved before this was recorded.
    var isCovered: Bool?
    /// Lined up by the eyes alone (see `CoveredFace`), so only comparable with a face lined up the same way.
    var isEyeAligned: Bool?
}

extension FaceSample {
    /// Lives here rather than in a view so Face Lab's debug list and the settings tick strip can't drift apart.
    enum QualityTier {
        /// No score recorded. Never counted as poor.
        case unrated
        case poor
        case fair
        case good
    }

    var qualityTier: QualityTier {
        guard let quality else { return .unrated }
        // Vision scores anyone in a mask lower; measured on real photos, by about this much.
        let allowance: Float = isCovered == true ? 0.2 : 0
        if quality < 0.4 - allowance { return .poor }
        if quality < 0.5 - allowance { return .fair }
        return .good
    }
}

struct FaceIdentity: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    /// What the user calls a look's scan. `name` still ties it to its person and says what was worn.
    var nickname: String?
    var samples: [FaceSample]
    /// Which `FaceEmbedder.modelIdentifier` produced these samples — different models' embeddings live in unrelated
    /// vector spaces. See `isStale(comparedTo:)`.
    var modelIdentifier: String
    var embeddingDimension: Int
    var createdAt: Date
    /// Turning off keeps the enrollment intact but excludes it from `activeIdentities`, which unlock scores against.
    var isEnabled: Bool

    init(
        id: UUID,
        name: String,
        samples: [FaceSample],
        modelIdentifier: String,
        embeddingDimension: Int,
        createdAt: Date,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.samples = samples
        self.modelIdentifier = modelIdentifier
        self.embeddingDimension = embeddingDimension
        self.createdAt = createdAt
        self.isEnabled = isEnabled
    }

    /// Hand-written so `isEnabled` defaults to `true` when absent — a synthesized decoder would throw on a missing
    /// key and, since the whole store decodes as one array, lose every identity in it.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        nickname = try container.decodeIfPresent(String.self, forKey: .nickname)
        samples = try container.decode([FaceSample].self, forKey: .samples)
        modelIdentifier = try container.decode(String.self, forKey: .modelIdentifier)
        embeddingDimension = try container.decode(Int.self, forKey: .embeddingDimension)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }

    var displayName: String { nickname ?? name }

    /// The single vector actually compared against at recognition time.
    nonisolated var template: [Float]? {
        FaceEmbedding.average(samples.map(\.embedding))
    }

    /// A masked scan lined up by the eyes. Has its own threshold, and is only compared with masked faces.
    nonisolated var isEyeAlignedScan: Bool {
        !samples.isEmpty && samples.allSatisfy { $0.isEyeAligned == true }
    }

    /// Scanned in a mask by an older version, which lined the face up by a nose and mouth it couldn't see.
    nonisolated var needsMaskRescan: Bool {
        FaceLook.look(ofName: name)?.coversMouth == true && !isEyeAlignedScan
    }

    /// Scanned with a mask on. Two masked strangers look alike, so such a scan never counts at the low threshold meant for
    /// comparing a masked face with a bare one.
    nonisolated var isCoveredScan: Bool {
        FaceLook.look(ofName: name)?.coversMouth == true
            || samples.count { $0.isCovered == true } * 2 > samples.count
    }

    /// True if samples came from a different embedder than the one currently active — should prompt re-enrollment.
    nonisolated func isStale(comparedTo embedder: FaceEmbedder) -> Bool {
        modelIdentifier != embedder.modelIdentifier
    }
}

enum FaceEnrollmentStoreError: LocalizedError {
    case storeUnreadable
    case nameTaken(String)
    case nameReserved

    var errorDescription: String? {
        switch self {
        case .storeUnreadable:
            return tr("Your enrolled faces couldn't be read, so nothing was saved — writing now would overwrite them.")
        case .nameTaken(let name):
            return tr("A face named \"%@\" is already enrolled.", name)
        case .nameReserved:
            return tr("That ending is used for glasses and mask scans. Pick another name.")
        }
    }
}

@Observable
@MainActor
final class FaceEnrollmentStore {
    /// Shared so the Face Lab tab and onboarding window observe and persist the same identities, not diverging copies.
    static let shared = FaceEnrollmentStore()

    private(set) var identities: [FaceIdentity] = []
    /// True until a successful load — distinguishes "nothing enrolled yet" from "locked, needs Touch ID."
    private(set) var isLocked = true

    /// Non-nil when unlocked but the encrypted store still couldn't be read (decrypt/decode failure, not a missing key) —
    /// unlike `isLocked`, unlocking again won't fix this.
    private(set) var loadFailure: String?

    /// False until a load succeeds. Guards `persist()` so an unreadable store is never overwritten by an empty array.
    private var hasLoadedSuccessfully = false

    /// Everyone the user hasn't switched off — what unlock actually scores against. `identities` stays the full list.
    var activeIdentities: [FaceIdentity] {
        identities.filter(\.isEnabled)
    }

    private init() {
        reloadIfUnlocked()
        // Reload whenever the session key changes, regardless of call site, so this store can't go stale
        // relative to whichever UI changed the session.
        NotificationCenter.default.addObserver(
            forName: .secureCredentialSessionDidChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadIfUnlocked()
            }
        }
    }

    /// Re-attempts loading from encrypted storage. A no-op (leaves
    /// `isLocked = true`) if the session isn't unlocked yet.
    func reloadIfUnlocked() {
        guard SecureCredentialManager.isSessionUnlocked else {
            isLocked = true
            return
        }
        do {
            identities = try SecureFaceStore.load()
            hasLoadedSuccessfully = true
            loadFailure = nil
        } catch {
            // Deliberately not `(try? load()) ?? []` — a store we couldn't read isn't an empty store, and the next
            // write must not persist an empty array over a file that still holds every sample.
            identities = []
            loadFailure = error.localizedDescription
        }
        isLocked = false
    }

    /// Adds one captured sample to `name`'s identity (creating it if new). Existing samples from a different embedder
    /// are discarded first, since mixing them would corrupt the template.
    @discardableResult
    func addSample(name: String, embedding: [Float], embedder: FaceEmbedder, pose: String? = nil, quality: Float? = nil, isCovered: Bool? = nil) throws -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let sample = FaceSample(embedding: embedding, pose: pose, capturedAt: Date(), quality: quality, isCovered: isCovered)

        if let index = identities.firstIndex(where: { $0.name == trimmed }) {
            if identities[index].modelIdentifier != embedder.modelIdentifier {
                identities[index].samples = [sample]
            } else {
                identities[index].samples.append(sample)
            }
            identities[index].modelIdentifier = embedder.modelIdentifier
            identities[index].embeddingDimension = embedder.embeddingDimension
        } else {
            identities.append(FaceIdentity(
                id: UUID(),
                name: trimmed,
                samples: [sample],
                modelIdentifier: embedder.modelIdentifier,
                embeddingDimension: embedder.embeddingDimension,
                createdAt: Date()
            ))
        }
        try persist()
        return true
    }

    /// Commits a whole guided enrollment in a single write. When `existingID` names a known identity, its samples are
    /// replaced wholesale (a recapture is a redo, not an append) and it can be renamed since matching is by id.
    @discardableResult
    func commitEnrollment(
        replacing existingID: UUID?,
        name: String,
        samples: [FaceSample],
        embedder: FaceEmbedder
    ) throws -> FaceIdentity? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !samples.isEmpty else { return nil }

        // Local copy, only assigned once the write succeeds — otherwise a locked session would show an unsaved save.
        var updated = identities
        let committed: FaceIdentity
        if let existingID, let index = updated.firstIndex(where: { $0.id == existingID }) {
            Self.setName(trimmed, at: index, in: &updated)
            updated[index].samples = samples
            updated[index].modelIdentifier = embedder.modelIdentifier
            updated[index].embeddingDimension = embedder.embeddingDimension
            committed = updated[index]
        } else {
            // Also the fallback if `existingID` no longer resolves (deleted mid-flow) — saving as new beats discarding.
            committed = FaceIdentity(
                id: UUID(),
                name: trimmed,
                samples: samples,
                modelIdentifier: embedder.modelIdentifier,
                embeddingDimension: embedder.embeddingDimension,
                createdAt: Date()
            )
            updated.append(committed)
        }
        try SecureFaceStore.save(updated)
        identities = updated
        return committed
    }

    /// Renames a person, or gives one of their looks a name of its own. A blank look name brings the original back.
    func rename(_ identityID: UUID, to newName: String) throws {
        guard let index = identities.firstIndex(where: { $0.id == identityID }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != identities[index].displayName else { return }
        guard !nameIsTaken(trimmed, excluding: identityID) else { throw FaceEnrollmentStoreError.nameTaken(trimmed) }

        let previous = identities
        if FaceLook.look(ofName: identities[index].name) != nil {
            identities[index].nickname = trimmed.isEmpty || trimmed == identities[index].name ? nil : trimmed
        } else {
            guard !trimmed.isEmpty else { return }
            guard FaceLook.look(ofName: trimmed) == nil else { throw FaceEnrollmentStoreError.nameReserved }
            Self.setName(trimmed, at: index, in: &identities)
        }
        do {
            try persist()
        } catch {
            identities = previous
            throw error
        }
    }

    /// A person's looks are tied to them by name, so they follow a rename.
    private static func setName(_ name: String, at index: Int, in identities: inout [FaceIdentity]) {
        for look in FaceLook.allCases {
            let oldName = look.name(for: identities[index].name)
            for other in identities.indices where identities[other].name == oldName {
                identities[other].name = look.name(for: name)
            }
        }
        identities[index].name = name
    }

    /// Case- and diacritic-insensitive, unlike `addSample`'s exact match: "alex"/"Alex"/"Álex" are one person to the
    /// user even though storage would treat them as separate identities. `excluding` lets a recapture keep its own name.
    func nameIsTaken(_ name: String, excluding id: UUID? = nil) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return identities.contains { identity in
            identity.id != id && [identity.name, identity.displayName].contains {
                $0.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
        }
    }

    /// Reverts the in-memory flag if the encrypted write fails, rather than showing a toggle state that isn't on disk.
    func setEnabled(_ isEnabled: Bool, for identityID: UUID) throws {
        guard let index = identities.firstIndex(where: { $0.id == identityID }) else { return }
        let previous = identities[index].isEnabled
        guard previous != isEnabled else { return }
        identities[index].isEnabled = isEnabled
        do {
            try persist()
        } catch {
            identities[index].isEnabled = previous
            throw error
        }
    }

    /// Takes the person's looks along: a leftover mask scan would keep unlocking for someone who was removed.
    func delete(_ identity: FaceIdentity) throws {
        let lookNames = FaceLook.allCases.map { $0.name(for: identity.name) }
        identities.removeAll { $0.id == identity.id || lookNames.contains($0.name) }
        try persist()
    }

    /// Removes the file outright (rather than writing an empty array) — the teardown path when the session key
    /// itself is being removed, so no orphaned encrypted file is left behind for the next setup to trip over.
    func deleteAll() {
        identities.removeAll()
        SecureFaceStore.deleteAll()
        loadFailure = nil
        hasLoadedSuccessfully = true
    }

    private func persist() throws {
        // Refuses to write when the last load failed, so an unreadable store can't be silently replaced by an empty array.
        guard hasLoadedSuccessfully else {
            throw FaceEnrollmentStoreError.storeUnreadable
        }
        try SecureFaceStore.save(identities)
    }
}
