import Foundation
import Observation

/// One folder of a vault, and search across the whole vault.
@Observable
final class BrowserModel {
    private(set) var loading = true
    /// The folder's children: folders first, then files, by name.
    private(set) var children: [Entry] = []
    private(set) var hits: [SearchHit] = []
    private(set) var searching = false
    var error: String?
    var notice: String?
    /// A note to open, set once after it is created.
    var created: String?

    @ObservationIgnored private let bridge: BridgeProvider
    @ObservationIgnored private let vault: String
    @ObservationIgnored private let folder: String
    @ObservationIgnored private let onChanged: () -> Void
    @ObservationIgnored private var appliedSeen: UInt64?

    /// `onChanged` runs after each local change, so sync can send it.
    init(bridge: @escaping BridgeProvider, vault: String, folder: String, onChanged: @escaping () -> Void) {
        self.bridge = bridge
        self.vault = vault
        self.folder = folder
        self.onChanged = onChanged
    }

    func refresh() async {
        await reporting { try await self.reload() }
        loading = false
    }

    private func reload() async throws {
        children = try await bridge().entries(vault: vault)
            .filter { $0.parent == folder }
            .sorted { first, second in
                first.isFolder == second.isFolder
                    ? first.name.localizedStandardCompare(second.name) == .orderedAscending
                    : first.isFolder
            }
    }

    /// Reloads when sync changed files since the last check.
    func reloadIfSyncApplied() async {
        do {
            let applied = try await bridge().events().applied
            defer { appliedSeen = applied }
            if let appliedSeen, applied != appliedSeen { try await reload() }
        } catch {
            Log.app.error("Checking for synced changes failed: \(error.localizedDescription)")
        }
    }

    /// Searches names and text. Cancel the task when the query changes.
    func search(_ query: String) async {
        guard !query.trimmed.isEmpty else {
            hits = []
            searching = false
            return
        }
        searching = true
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        await reporting {
            let found = try await self.bridge().search(vault: self.vault, query: query)
            if !Task.isCancelled { self.hits = found }
        }
        if !Task.isCancelled { searching = false }
    }

    func createNote(name: String) async {
        let name = name.trimmed
        let path = folder.appendingPath(name.contains(".") ? name : name + ".md")
        await reporting {
            _ = try await self.bridge().createNote(vault: self.vault, path: path, content: "")
            try await self.changed()
            self.created = path
        }
    }

    func createFolder(name: String) async {
        await reporting {
            try await self.bridge().createFolder(vault: self.vault, path: self.folder.appendingPath(name.trimmed))
            try await self.changed()
        }
    }

    func rename(_ entry: Entry, to name: String) async {
        guard name.trimmed != entry.name else { return }
        await reporting {
            try await self.bridge().rename(
                vault: self.vault, from: entry.path, to: entry.parent.appendingPath(name.trimmed)
            )
            try await self.changed()
        }
    }

    func trash(_ entry: Entry) async {
        await reporting {
            try await self.bridge().trash(vault: self.vault, path: entry.path)
            try await self.changed()
            self.notice = "\(entry.name) moved to trash"
        }
    }

    /// Adds text to today's daily note.
    func capture(_ text: String, on day: Date = .now) async {
        await reporting {
            let date = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
            let note = try await self.bridge().appendDaily(vault: self.vault, date: day.formatted(date), text: text)
            try await self.changed()
            self.notice = "Added to \(note.path)"
        }
    }

    private func changed() async throws {
        onChanged()
        try await reload()
    }

    private func reporting(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            Log.app.error("Vault: \(error.localizedDescription)")
            self.error = error.localizedDescription
        }
    }
}
