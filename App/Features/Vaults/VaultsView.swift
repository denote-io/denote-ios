import SwiftUI

struct VaultsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: VaultsModel
    @State private var creating = false
    @State private var name = ""

    init(app: AppModel) {
        _model = State(initialValue: VaultsModel(bridge: app.core.bridge))
    }

    var body: some View {
        List {
            Section {
                NavigationLink(value: Route.sync) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sync")
                            Text(model.syncSummary).font(.footnote).foregroundStyle(.mutedInk)
                        }
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .listRowBackground(Color.panel)
            if !model.loading, model.vaults.isEmpty {
                ContentUnavailableView {
                    Label("No vaults yet", systemImage: "books.vertical")
                } description: {
                    Text("Create a vault, or open Sync to download the ones on your other devices.")
                } actions: {
                    Button("New vault") { creating = true }.primaryAction()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(model.vaults) { vault in
                    NavigationLink(value: Route.folder(vault, path: "")) { VaultRow(vault: vault) }
                        .disabled(vault.encrypted)
                }
            }
            .listRowBackground(Color.panel)
        }
        .canvasBackground()
        .overlay { if model.loading { ProgressView() } }
        .navigationTitle("Vaults")
        .toolbar {
            Button("New vault", systemImage: "plus") { creating = true }
        }
        .task { await pollWhileVisible { await model.refresh() } }
        .refreshable { await model.refresh() }
        .alert("New vault", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { name = "" }
            Button("Create") {
                let chosen = name
                name = ""
                Task { await model.createVault(name: chosen) }
            }
        }
        .errorAlert($model.error)
    }
}

private struct VaultRow: View {
    let vault: VaultInfo

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(vault.name)
                if vault.encrypted {
                    Text("Encrypted. Not readable on iOS yet.").font(.footnote).foregroundStyle(.mutedInk)
                }
            }
        } icon: {
            Image(systemName: vault.encrypted ? "lock" : "book.closed")
        }
    }
}
