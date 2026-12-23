//
//  LocalVault.swift
//  Amys_FaceID
//
//  Stands in for the Keychain in the downloadable build. Keychain items guarded by Touch ID need an entitlement that only
//  comes with an Apple provisioning profile, so there the session key is sealed to a Secure Enclave key instead. The
//  Enclave itself asks for Touch ID or the Mac password, and its key can't leave this Mac.
//

import CryptoKit
import Foundation
import LocalAuthentication
import Security

nonisolated enum LocalVault {
    /// The Enclave key (a reference only this Mac's Enclave can use) and the data sealed to it.
    private struct Sealed: Codable {
        let enclaveKey: Data
        let senderKey: Data
        let box: Data
    }

    static func exists(account: String) -> Bool {
        FileManager.default.fileExists(atPath: plainURL(account).path)
            || FileManager.default.fileExists(atPath: sealedURL(account).path)
    }

    static func read(account: String, context: LAContext?) throws -> Data {
        if let data = try? Data(contentsOf: plainURL(account)) { return data }
        guard let file = try? Data(contentsOf: sealedURL(account)) else { throw KeychainError.itemNotFound }
        guard let sealed = try? JSONDecoder().decode(Sealed.self, from: file) else { throw KeychainError.unexpectedData }
        // Fails for a file copied from another Mac, whose Enclave key doesn't exist here.
        guard let key = try? SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: sealed.enclaveKey, authenticationContext: context
        ) else { throw KeychainError.itemNotFound }

        let secret: SharedSecret
        do {
            secret = try key.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: sealed.senderKey))
        } catch {
            throw KeychainError.authenticationFailed
        }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed.box), using: wrappingKey(secret))
    }

    /// `guarded` data needs Touch ID or the Mac password to read back. Anything else must already be encrypted.
    static func save(account: String, data: Data, guarded: Bool) throws {
        guard guarded else { return try write(data, to: plainURL(account)) }
        guard SecureEnclave.isAvailable else {
            throw KeychainError.accessControlFailed(tr("This Mac has no Secure Enclave, so Amys_FaceID can't protect your password here."))
        }
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            accessControl: KeychainManager.makeUserPresenceAccessControl(adding: .privateKeyUsage)
        )
        let sender = P256.KeyAgreement.PrivateKey()
        let secret = try sender.sharedSecretFromKeyAgreement(with: key.publicKey)
        guard let box = try AES.GCM.seal(data, using: wrappingKey(secret)).combined else { throw KeychainError.unexpectedData }
        let sealed = Sealed(enclaveKey: key.dataRepresentation, senderKey: sender.publicKey.x963Representation, box: box)
        try write(JSONEncoder().encode(sealed), to: sealedURL(account))
    }

    static func delete(account: String) throws {
        for url in [plainURL(account), sealedURL(account)] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private static func wrappingKey(_ secret: SharedSecret) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data(), sharedInfo: Data("Amys_FaceID session key".utf8), outputByteCount: 32
        )
    }

    private static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: AppDataFolder.url, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func plainURL(_ account: String) -> URL { AppDataFolder.url.appending(path: "\(account).enc") }
    private static func sealedURL(_ account: String) -> URL { AppDataFolder.url.appending(path: "\(account).sealed") }
}
