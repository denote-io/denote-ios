import Foundation
import os

nonisolated enum Log {
    static let app = Logger(subsystem: "dev.mbianchi.denote", category: "app")
    static let sync = Logger(subsystem: "dev.mbianchi.denote", category: "sync")
}

/// Opens the Rust core once, off the main thread, and hands it to whoever asks.
final class CoreLoader {
    private var opening: Task<JSONBridge, any Error>?

    /// The opened core. A failed attempt is not remembered: right after a restart
    /// the key is unreadable until the device is unlocked for the first time.
    func bridge() async throws -> any DenoteBridge {
        let task = opening ?? Task { try await Self.open() }
        opening = task
        do {
            return try await task.value
        } catch {
            if opening == task { opening = nil }
            Log.app.error("Unable to open the core: \(error.localizedDescription)")
            throw error
        }
    }

    @concurrent
    private static func open() async throws -> JSONBridge {
        let folder = try dataFolder()
        let bridge = JSONBridge()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        try await bridge.initialize(
            dataDir: folder.appending(path: "data").path(percentEncoded: false),
            vaultsDir: folder.appending(path: "vaults").path(percentEncoded: false),
            secretKey: SecretKey.loadOrCreate().base64EncodedString(),
            appVersion: version ?? "0"
        )
        return bridge
    }

    /// The app's private folder, kept out of backups: notes leave the device only through sync.
    nonisolated private static func dataFolder() throws -> URL {
        var folder = URL.applicationSupportDirectory.appending(path: "Denote", directoryHint: .isDirectory)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-reset-data"),
           FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: folder)
        }
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }
}
