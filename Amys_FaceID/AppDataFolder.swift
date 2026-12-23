//
//  AppDataFolder.swift
//  Amys_FaceID
//
//  Where the encrypted files live.
//

import Foundation

nonisolated enum AppDataFolder {
    /// Worked out once per launch, which also moves the folder over from the app's former name.
    static let url: URL = {
        let current = URL.applicationSupportDirectory.appending(path: "Amys_FaceID", directoryHint: .isDirectory)
        let former = URL.applicationSupportDirectory.appending(path: "faceid_macos", directoryHint: .isDirectory)
        let files = FileManager.default
        if files.fileExists(atPath: former.path), !files.fileExists(atPath: current.path) {
            do { try files.moveItem(at: former, to: current) } catch { return former }
        }
        return current
    }()
}
