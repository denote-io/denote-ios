import SwiftUI

struct SyncView: View {
    @State private var model: SyncModel

    init(app: AppModel) {
        _model = State(initialValue: SyncModel(
            bridge: app.core.bridge,
            onConfigured: app.sync.scheduleRefresh,
            onDisconnected: app.sync.cancelRefresh
        ))
    }

    var body: some View {
        Form {
            if let status = model.status {
                switch status.state {
                case .notConfigured:
                    SetupSections(model: model)
                case .needsPassphrase:
                    if status.backend?.isPairedComputer == true {
                        Section {
                            Text("The sync key is missing on this device. Disconnect sync, then scan a new QR code.")
                        }
                        .listRowBackground(Color.panel)
                    } else {
                        UnlockSection(model: model)
                    }
                    DisconnectSection(model: model)
                default:
                    StatusSections(status: status, model: model)
                    DisconnectSection(model: model)
                }
            }
        }
        .canvasBackground()
        .overlay { if model.status == nil { ProgressView() } }
        .navigationTitle("Sync")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if model.busy { ProgressView() } }
        .task { await pollWhileVisible { await model.refresh() } }
        .errorAlert($model.error)
    }
}

private struct UnlockSection: View {
    let model: SyncModel
    @State private var passphrase = ""

    var body: some View {
        Section {
            SecureField("Sync passphrase", text: $passphrase)
            Button("Unlock") { Task { await model.unlock(passphrase: passphrase) } }
                .disabled(passphrase.isEmpty || model.busy)
        } header: {
            Text("Enter the sync passphrase to unlock sync on this device.")
        }
        .listRowBackground(Color.panel)
    }
}

private struct DisconnectSection: View {
    let model: SyncModel
    @State private var asking = false

    var body: some View {
        Section {
            Button("Disconnect sync", role: .destructive) { asking = true }
                .disabled(model.busy)
                .confirmationDialog("Disconnect sync?", isPresented: $asking, titleVisibility: .visible) {
                    Button("Disconnect", role: .destructive) { Task { await model.disconnect() } }
                } message: {
                    Text("Vaults stay on this device. They stop syncing until you set sync up again.")
                }
        }
        .listRowBackground(Color.panel)
    }
}

private struct StatusSections: View {
    let status: SyncStatus
    let model: SyncModel

    var body: some View {
        overview
        if !status.conflicts.isEmpty { conflicts }
        vaults
        if !devices.isEmpty {
            Section("Devices") {
                ForEach(devices) { Text($0.isSelf ? "\($0.name) (this device)" : $0.name) }
            }
            .listRowBackground(Color.panel)
        }
    }

    private var devices: [SyncDeviceEntry] { status.devices.filter { !$0.retired } }

    private var overview: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.headline)
                if let backend = status.backend {
                    Text(backend.isPairedComputer ? "Paired with \(backend.label)" : backend.label)
                        .font(.footnote)
                        .foregroundStyle(.mutedInk)
                }
                if let run = status.lastRun {
                    Text(run.message)
                        .font(.footnote)
                        .foregroundStyle(run.ok ? .mutedInk : .danger)
                    if let finished = run.finished {
                        Text(finished, format: .relative(presentation: .named))
                            .font(.footnote)
                            .foregroundStyle(.mutedInk)
                    }
                }
                ForEach(status.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.danger) }
            }
            if status.state == .running {
                Button("Cancel") { Task { await model.cancel() } }
            } else {
                Button("Sync now") { Task { await model.runNow() } }.disabled(model.busy || status.options.paused)
            }
            Button(status.options.paused ? "Resume" : "Pause") {
                Task { await model.setPaused(!status.options.paused) }
            }
            .disabled(model.busy)
        } footer: {
            if status.backend?.isPairedComputer == true, status.lastRun?.ok == false { LocalNetworkHint() }
        }
        .listRowBackground(Color.panel)
    }

    private var headline: String {
        switch status.state {
        case .running: status.progress.map { "Syncing: \($0.phase) \($0.done)/\($0.total)" } ?? "Syncing…"
        case .paused: "Paused"
        case .error: "Sync failed"
        default: status.lastRun == nil ? "Ready" : "Up to date"
        }
    }

    private var conflicts: some View {
        Section("Conflicts") {
            ForEach(status.conflicts) { conflict in
                VStack(alignment: .leading, spacing: 4) {
                    Text(conflict.key ?? conflict.kind).font(.headline)
                    Text("This device: \(conflict.localSummary)").font(.footnote)
                    Text("\(conflict.remoteDevice): \(conflict.remoteSummary)").font(.footnote)
                }
                Button("Keep this device's") { Task { await model.resolve(conflict, .local) } }
                Button("Keep theirs") { Task { await model.resolve(conflict, .remote) } }
            }
            .disabled(model.busy)
        }
        .listRowBackground(Color.panel)
    }

    private var vaults: some View {
        Section {
            ForEach(status.vaults) { vault in
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vault.name)
                        Text(vault.message ?? vault.state.summary).font(.footnote).foregroundStyle(.mutedInk)
                    }
                    action(for: vault)
                        .buttonStyle(.bordered)
                        .disabled(model.busy)
                }
            }
        } header: {
            Text("Vaults")
        } footer: {
            if status.vaults.isEmpty {
                Text("No vaults yet. Vaults shared by your other devices appear here after the next sync.")
            }
        }
        .listRowBackground(Color.panel)
    }

    @ViewBuilder
    private func action(for vault: SyncVault) -> some View {
        switch vault.state {
        case .notEnrolled: Button("Sync this vault") { Task { await model.enroll(vault) } }
        case .pendingMapping, .skipped: Button("Download to this device") { Task { await model.download(vault) } }
        case .pausedDeletions: Button("Confirm deletions") { Task { await model.confirmDeletions(vault) } }
        case .synced: Button("Stop syncing") { Task { await model.stop(vault) } }
        default: EmptyView()
        }
    }
}

/// iOS does not tell apps whether local network access is allowed; a refusal looks like an unreachable computer.
struct LocalNetworkHint: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Keep Denote open on the computer and use the same network. Denote also needs Local Network access on this device.")
            Button("Open Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .font(.footnote)
        }
    }
}

private extension VaultSyncState {
    var summary: String {
        switch self {
        case .synced: "Syncing"
        case .notEnrolled: "Only on this device"
        case .pendingMapping: "On your other devices, not on this one"
        case .skipped: "Not synced to this device"
        case .pausedConflict: "Paused until its conflict is resolved"
        case .pausedEncryption: "Paused while its encryption changes"
        case .pausedDeletions: "Paused: many files were deleted"
        case .unavailable: "Not available"
        }
    }
}
