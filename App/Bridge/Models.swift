import Foundation

// Values of the bridge protocol. The names and cases match the Rust side.

nonisolated struct VaultInfo: Codable, Hashable, Sendable, Identifiable {
    /// Stable across moves of the app's folder, unlike `path`.
    let scopeId: String
    let name: String
    let path: String
    let encrypted: Bool

    var id: String { scopeId }
}

nonisolated struct Entry: Codable, Hashable, Sendable, Identifiable {
    let path: String
    let name: String
    let isFolder: Bool
    let modifiedMs: Int64
    let size: UInt64

    var id: String { path }
    var parent: String { path.parentPath }
    var isText: Bool { !isFolder && name.isTextFileName }
}

nonisolated struct Note: Codable, Equatable, Sendable {
    let path: String
    let content: String
    let revision: String
}

nonisolated struct SearchHit: Codable, Hashable, Sendable {
    let path: String
    /// 1-based line of the match, or 0 when only the file name matched.
    let line: Int
    let snippet: String

    var isText: Bool { path.isTextFileName }
}

/// Counters that grow when the sync status or the vault files change.
nonisolated struct EventCounters: Codable, Equatable, Sendable {
    var status: UInt64 = 0
    var applied: UInt64 = 0
}

nonisolated enum SyncState: String, Codable, Sendable {
    case notConfigured = "not-configured"
    case needsPassphrase = "needs-passphrase"
    case idle, running, paused, error
}

nonisolated enum VaultSyncState: String, Codable, Sendable {
    case synced, skipped, unavailable
    case notEnrolled = "not-enrolled"
    case pendingMapping = "pending-mapping"
    case pausedConflict = "paused-conflict"
    case pausedEncryption = "paused-encryption"
    case pausedDeletions = "paused-deletions"
}

nonisolated struct SyncOptions: Codable, Equatable, Sendable {
    var intervalMinutes = 15
    var paused = false
    var syncHistory = true
    var syncPreferences = true
    var syncPluginData = true
}

nonisolated struct SyncBackendView: Codable, Equatable, Sendable {
    let kind: String
    let label: String

    /// The store is on a computer reached over the local network.
    var isPairedComputer: Bool { kind == "paired-device" }
}

nonisolated struct SyncProgress: Codable, Equatable, Sendable {
    let phase: String
    let done: Int
    let total: Int
}

nonisolated struct SyncLastRun: Codable, Equatable, Sendable {
    let finishedAt: String
    let ok: Bool
    let message: String
}

nonisolated struct SyncDeviceEntry: Codable, Equatable, Sendable, Identifiable {
    let writerId: String
    let name: String
    let retired: Bool
    let isSelf: Bool

    var id: String { writerId }
}

nonisolated struct SyncVault: Codable, Equatable, Sendable, Identifiable {
    var syncId: String?
    let name: String
    var scopeId: String?
    let state: VaultSyncState
    var message: String?

    var id: String { syncId ?? scopeId ?? name }
}

nonisolated struct SyncConflict: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let kind: String
    var key: String?
    let localSummary: String
    let remoteSummary: String
    let remoteDevice: String
}

nonisolated struct SyncStatus: Codable, Equatable, Sendable {
    var state: SyncState
    var backend: SyncBackendView?
    var options = SyncOptions()
    var progress: SyncProgress?
    var lastRun: SyncLastRun?
    var devices: [SyncDeviceEntry] = []
    var vaults: [SyncVault] = []
    var conflicts: [SyncConflict] = []
    var warnings: [String] = []
}

/// Storage the app can reach over HTTPS. Folder and Git storage stay on the desktop.
nonisolated enum SyncStorage: Equatable, Sendable, Encodable {
    case webDAV(WebDAV)
    case s3(S3)

    nonisolated struct WebDAV: Equatable, Sendable, Encodable {
        var kind = "webdav"
        let url: String
        let username: String
        let password: String
    }

    nonisolated struct S3: Equatable, Sendable, Encodable {
        var kind = "s3"
        let endpoint: String
        let region: String
        let bucket: String
        let prefix: String
        let pathStyle: Bool
        let accessKeyId: String
        let secretAccessKey: String
    }

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .webDAV(let storage): try storage.encode(to: encoder)
        case .s3(let storage): try storage.encode(to: encoder)
        }
    }
}

nonisolated struct SyncSetup: Equatable, Sendable, Encodable {
    nonisolated enum Mode: String, Sendable, Encodable {
        case create, join
    }

    let mode: Mode
    let deviceName: String
    let passphrase: String
    /// Background sync needs the key without asking for the passphrase.
    var rememberPassphrase = true
    let backend: SyncStorage
}

nonisolated enum ConflictChoice: String, Sendable {
    case local, remote
}
