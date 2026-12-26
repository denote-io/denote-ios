import SwiftUI

struct EditorView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var model: EditorModel
    @State private var blocks: [MarkdownBlock] = []
    private let path: String
    private let onOpenNote: (String) -> Void

    init(app: AppModel, vault: VaultInfo, path: String, onOpenNote: @escaping (String) -> Void) {
        self.path = path
        self.onOpenNote = onOpenNote
        _model = State(initialValue: EditorModel(
            bridge: app.core.bridge, vault: vault.path, path: path, links: app.links, onSaved: app.sync.vaultChanged
        ))
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .canvasBackground()
            .navigationTitle(path.lastPathName)
            .navigationSubtitle(status)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(
                    model.preview ? "Edit" : "Preview",
                    systemImage: model.preview ? "square.and.pencil" : "eye"
                ) { model.preview.toggle() }
                .disabled(!model.canEdit)
            }
            .task { await model.load() }
            .task { await pollWhileVisible { await model.reloadIfSyncApplied() } }
            // Leaving the note or the app must not lose the last few keystrokes.
            .onDisappear { keepSafe { await model.leave() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { keepSafe { await model.flush() } } }
            .onChange(of: model.openNote) { _, note in
                guard let note else { return }
                model.openNote = nil
                onOpenNote(note)
            }
            .onChange(of: model.openExternal) { _, uri in
                guard let uri else { return }
                model.openExternal = nil
                openExternally(uri)
            }
            .sheet(item: $model.confirmLink) { uri in
                ExternalLinkSheet(uri: uri) { model.allowLink(uri, dontAskAgain: $0) }
            }
            .alert("This note changed", isPresented: $model.conflict) {
                Button("Keep mine") { Task { await model.keepMine() } }
                Button("Load synced", role: .destructive) { Task { await model.takeTheirs() } }
            } message: {
                Text("Sync brought a newer version of this note while you were editing. Keep your text or load the synced version.")
            }
            .errorAlert($model.error)
    }

    @ViewBuilder private var content: some View {
        if model.loading {
            ProgressView()
        } else if model.preview {
            ScrollView {
                MarkdownView(blocks: blocks)
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
            }
            .task(id: model.content) { blocks = await MarkdownBlock.parse(note: model.content) }
            .environment(\.openURL, OpenURLAction { url in
                Task { await model.openLink(url.absoluteString) }
                return .handled
            })
        } else {
            MarkdownTextView(model: model)
                .frame(maxWidth: 760)
        }
    }

    private var status: String {
        if !model.canEdit { return "" }
        if model.conflict { return "Changed on another device" }
        if model.saving { return "Saving…" }
        return model.dirty ? "Edited" : "Saved"
    }

    private func keepSafe(_ save: @escaping () async -> Void) {
        Task { await BackgroundActivity.run("Save note") { await save() } }
    }

    private func openExternally(_ uri: String) {
        guard let url = URL(string: uri) else {
            model.error = "\(uri) is not a valid link"
            return
        }
        openURL(url) { accepted in
            if !accepted { model.error = "No app can open \(uri)" }
        }
    }
}

/// Asks before a link leaves the app.
private struct ExternalLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var dontAskAgain = false
    let uri: String
    let onOpen: (_ dontAskAgain: Bool) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(uri).foregroundStyle(.accent).lineLimit(4)
                    Toggle("Don't ask again", isOn: $dontAskAgain)
                } header: {
                    Text("This leaves Denote and opens:")
                }
                .listRowBackground(Color.panel)
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Open this link?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open") { onOpen(dontAskAgain) }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
