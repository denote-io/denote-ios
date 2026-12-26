import Foundation
import Observation

/// One open note: loading, autosave, conflicts with synced changes, and tapped links.
@Observable
final class EditorModel {
    private(set) var loading = true
    private(set) var content = ""
    /// Grows each time `content` is replaced from disk, so the text view shows it. 0 until the first load.
    private(set) var loads = 0
    private(set) var dirty = false
    private(set) var saving = false
    /// The file changed on disk, usually through sync, while it had unsaved edits.
    var conflict = false
    /// Shows the rendered note. A note opens rendered unless it is empty, so a new note is ready for typing.
    var preview = false
    /// A tapped link that leaves the app, waiting for the user to allow it.
    var confirmLink: String?
    /// A note a tapped link leads to. The view opens it and clears this.
    var openNote: String?
    /// An allowed link to another app. The view opens it and clears this.
    var openExternal: String?
    var error: String?

    /// A note that could not be read must not be overwritten.
    var canEdit: Bool { loads > 0 }

    @ObservationIgnored private let bridge: BridgeProvider
    @ObservationIgnored private let vault: String
    @ObservationIgnored private let path: String
    @ObservationIgnored private let links: any LinkMemory
    @ObservationIgnored private let onSaved: () -> Void
    @ObservationIgnored private let autosaveDelay: Duration
    @ObservationIgnored private var autosave: Task<Void, Never>?
    @ObservationIgnored private var lastSave: Task<Void, Never>?
    @ObservationIgnored private var revision: String?
    @ObservationIgnored private var appliedSeen: UInt64?

    /// `onSaved` runs after each save, so sync can send the change.
    init(
        bridge: @escaping BridgeProvider,
        vault: String,
        path: String,
        links: any LinkMemory,
        autosaveDelay: Duration = .milliseconds(800),
        onSaved: @escaping () -> Void
    ) {
        self.bridge = bridge
        self.vault = vault
        self.path = path
        self.links = links
        self.autosaveDelay = autosaveDelay
        self.onSaved = onSaved
    }

    /// Reads the note unless it is open already.
    func load() async {
        guard loads == 0 else { return }
        do {
            try await reload()
        } catch {
            report(error)
        }
        loading = false
    }

    private func reload(discardingEdits: Bool = false) async throws {
        let note = try await bridge().read(vault: vault, path: path)
        // Text typed while the file was read wins; saving it then reports the conflict.
        guard discardingEdits || !dirty else { return }
        if loads == 0 { preview = !note.content.trimmed.isEmpty }
        revision = note.revision
        content = note.content
        loads += 1
        dirty = false
        conflict = false
    }

    /// Takes the text the user typed.
    func edit(_ text: String) {
        guard canEdit, text != content else { return }
        content = text
        dirty = true
        autosave?.cancel()
        guard !conflict else { return }
        autosave = Task {
            try? await Task.sleep(for: autosaveDelay)
            if !Task.isCancelled { await save() }
        }
    }

    /// Saves pending edits now, for example when leaving the editor.
    func flush() async {
        autosave?.cancel()
        await save()
    }

    /// Saves when the note is closed. Nobody is left to answer a conflict then, so text
    /// that cannot replace the synced version is kept in a copy beside it.
    func leave() async {
        await flush()
        guard dirty else { return }
        let name = path.lastPathName
        let dot = name.lastIndex(of: ".") ?? name.endIndex
        let time = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)
        ))
        let copy = path.parentPath.appendingPath("\(name[..<dot]) (unsaved \(time))\(name[dot...])")
        do {
            _ = try await bridge().createNote(vault: vault, path: copy, content: content)
            onSaved()
            try await reload(discardingEdits: true)
        } catch {
            report(error)
        }
    }

    /// Saves one at a time, since each save needs the revision of the one before.
    private func save(overwriting: Bool = false) async {
        let previous = lastSave
        let task = Task {
            await previous?.value
            await write(overwriting: overwriting)
        }
        lastSave = task
        await task.value
    }

    private func write(overwriting: Bool) async {
        guard dirty, overwriting || !conflict else { return }
        let text = content
        saving = true
        defer { saving = false }
        do {
            let note = try await bridge().write(
                vault: vault, path: path, content: text, expectedRevision: overwriting ? nil : revision
            )
            revision = note.revision
            conflict = false
            // Edits typed during the save are saved by the next autosave.
            dirty = content != text
            onSaved()
        } catch let error as BridgeError where error.isConflict {
            conflict = true
        } catch {
            report(error)
        }
    }

    /// Resolves a conflict by keeping this device's text.
    func keepMine() async { await save(overwriting: true) }

    /// Resolves a conflict by dropping this device's unsaved text.
    func takeTheirs() async {
        do {
            try await reload(discardingEdits: true)
        } catch {
            report(error)
        }
    }

    /// Picks up a synced version when there are no unsaved edits.
    func reloadIfSyncApplied() async {
        do {
            let applied = try await bridge().events().applied
            defer { appliedSeen = applied }
            if let appliedSeen, applied != appliedSeen, canEdit, !dirty, !saving { try await reload() }
        } catch {
            Log.app.error("Checking for synced changes failed: \(error.localizedDescription)")
        }
    }

    /// Follows a link tapped in the rendered note.
    func openLink(_ uri: String) async {
        do {
            // Only links that can lead to a note need the list of notes.
            let notes = NoteLinks.isExternal(uri)
                ? []
                : try await bridge().entries(vault: vault).filter(\.isText).map(\.path)
            switch NoteLinks.resolve(uri, from: path, notes: notes) {
            case .note(let path): openNote = path
            case .missing(let name): error = "No note named \(name) in this vault"
            case .external(let uri): if links.askBeforeOpening { confirmLink = uri } else { openExternal = uri }
            case .ignored: break
            }
        } catch {
            report(error)
        }
    }

    /// Opens the link the user allowed.
    func allowLink(_ uri: String, dontAskAgain: Bool) {
        if dontAskAgain { links.askBeforeOpening = false }
        confirmLink = nil
        openExternal = uri
    }

    private func report(_ error: any Error) {
        Log.app.error("Note: \(error.localizedDescription)")
        self.error = error.localizedDescription
    }
}
