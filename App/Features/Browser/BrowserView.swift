import SwiftUI

struct BrowserView: View {
    @State private var model: BrowserModel
    @State private var query = ""
    @State private var prompt: Prompt?
    @State private var name = ""
    @State private var trashing: Entry?
    @State private var capturing = false
    private let vault: VaultInfo
    private let folder: String
    private let onOpenNote: (String) -> Void

    private enum Prompt: Equatable {
        case note, folder
        case rename(Entry)

        var title: String {
            switch self {
            case .note: "New note"
            case .folder: "New folder"
            case .rename: "Rename"
            }
        }

        var action: String { if case .rename = self { "Rename" } else { "Create" } }
    }

    init(app: AppModel, vault: VaultInfo, folder: String, onOpenNote: @escaping (String) -> Void) {
        self.vault = vault
        self.folder = folder
        self.onOpenNote = onOpenNote
        _model = State(initialValue: BrowserModel(
            bridge: app.core.bridge, vault: vault.path, folder: folder, onChanged: app.sync.vaultChanged
        ))
    }

    var body: some View {
        List {
            if isSearching { results } else { entries }
        }
        .canvasBackground()
        .overlay { placeholder }
        .navigationTitle(folder.isEmpty ? vault.name : folder.lastPathName)
        .navigationBarTitleDisplayMode(folder.isEmpty ? .large : .inline)
        .searchable(text: $query, prompt: "Search this vault")
        .task(id: query) { await model.search(query) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add to today's daily note", systemImage: "text.badge.plus") { capturing = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("New", systemImage: "plus") {
                    Button("New note", systemImage: "doc.badge.plus") { ask(.note) }
                    Button("New folder", systemImage: "folder.badge.plus") { ask(.folder) }
                }
            }
        }
        .onAppear { Task { await model.refresh() } }
        .task { await pollWhileVisible { await model.reloadIfSyncApplied() } }
        .refreshable { await model.refresh() }
        .onChange(of: model.created) { _, note in
            guard let note else { return }
            model.created = nil
            onOpenNote(note)
        }
        .alert(
            prompt?.title ?? "",
            isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }),
            presenting: prompt
        ) { prompt in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button(prompt.action) { submit(prompt, name) }
        }
        .alert(
            "Move to trash?",
            isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }),
            presenting: trashing
        ) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Move to trash", role: .destructive) { Task { await model.trash(entry) } }
        } message: { entry in
            Text("\(entry.name) moves to this vault's trash. Restore it from Denote on your computer.")
        }
        .sheet(isPresented: $capturing) {
            CaptureSheet { text in Task { await model.capture(text) } }
        }
        .notice($model.notice)
        .errorAlert($model.error)
    }

    private var isSearching: Bool { !query.trimmed.isEmpty }

    private var entries: some View {
        ForEach(model.children) { entry in
            row(for: entry)
                .swipeActions {
                    Button("Trash", systemImage: "trash") { trashing = entry }.tint(.danger)
                    Button("Rename", systemImage: "pencil") { ask(.rename(entry)) }
                }
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { ask(.rename(entry)) }
                    Button("Move to trash", systemImage: "trash", role: .destructive) { trashing = entry }
                }
        }
        .listRowBackground(Color.panel)
    }

    @ViewBuilder
    private func row(for entry: Entry) -> some View {
        if entry.isFolder {
            NavigationLink(value: Route.folder(vault, path: entry.path)) {
                Label(entry.name, systemImage: "folder").lineLimit(1)
            }
        } else if entry.isText {
            NavigationLink(value: Route.note(vault, path: entry.path)) {
                Label {
                    Text(entry.name).lineLimit(1)
                } icon: {
                    Image(systemName: "doc.text").foregroundStyle(.mutedInk)
                }
            }
        } else {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).lineLimit(1)
                    Text("Not viewable on iOS yet").font(.footnote)
                }
            } icon: {
                Image(systemName: "doc")
            }
            .foregroundStyle(.mutedInk)
        }
    }

    private var results: some View {
        ForEach(model.hits, id: \.self) { hit in
            NavigationLink(value: Route.note(vault, path: hit.path)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.snippet).lineLimit(2)
                    Text(hit.line > 0 ? "\(hit.path), line \(hit.line)" : hit.path)
                        .font(.footnote)
                        .foregroundStyle(.mutedInk)
                }
            }
            .disabled(!hit.isText)
        }
        .listRowBackground(Color.panel)
    }

    @ViewBuilder private var placeholder: some View {
        if model.loading {
            ProgressView()
        } else if isSearching {
            if model.hits.isEmpty, !model.searching { ContentUnavailableView.search(text: query) }
        } else if model.children.isEmpty {
            ContentUnavailableView {
                Label("Nothing here yet", systemImage: "doc.text")
            } actions: {
                Button("New note") { ask(.note) }.primaryAction()
            }
        }
    }

    private func ask(_ prompt: Prompt) {
        if case .rename(let entry) = prompt { name = entry.name } else { name = "" }
        self.prompt = prompt
    }

    private func submit(_ prompt: Prompt, _ name: String) {
        guard !name.trimmed.isEmpty else { return }
        Task {
            switch prompt {
            case .note: await model.createNote(name: name)
            case .folder: await model.createFolder(name: name)
            case .rename(let entry): await model.rename(entry, to: name)
            }
        }
    }
}

/// Writes a few lines for today's daily note.
private struct CaptureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var text = ""
    let onAdd: (String) -> Void

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($focused)
                .accessibilityLabel("Text")
                .padding(.horizontal, 12)
                .canvasBackground()
                .navigationTitle("Today's daily note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            onAdd(text)
                            dismiss()
                        }
                        .disabled(text.trimmed.isEmpty)
                    }
                }
                .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
