import SwiftUI

/// Sets sync up: with a pairing code, or by hand with storage the user controls.
struct SetupSections: View {
    let model: SyncModel
    @State private var usesStorage = false
    @State private var deviceName = UIDevice.current.name

    var body: some View {
        Section {
            LabeledContent("Device name") {
                TextField("Device name", text: $deviceName).multilineTextAlignment(.trailing)
            }
        } header: {
            Text("Sync keeps your vaults the same on this device and your other ones, end-to-end encrypted. Edits made offline sync later.")
                .font(.subheadline)
                .foregroundStyle(.mutedInk)
                .padding(.bottom, 8)
        }
        .listRowBackground(Color.panel)
        if usesStorage {
            StorageSections(model: model, deviceName: deviceName)
        } else {
            PairSection(model: model, deviceName: deviceName)
        }
        Section {
            Button(usesStorage ? "Use a QR code instead" : "Set up WebDAV or S3 storage instead") {
                usesStorage.toggle()
            }
        }
        .listRowBackground(Color.panel)
    }
}

private struct PairSection: View {
    let model: SyncModel
    let deviceName: String
    @State private var scanning = false
    @State private var code = ""

    var body: some View {
        Section {
            Button("Scan QR code", systemImage: "qrcode.viewfinder") { scanning = true }
                .disabled(!isReady)
        } footer: {
            Text("On your computer, open the Sync panel in Denote and choose Show QR code.")
        }
        .listRowBackground(Color.panel)
        .sheet(isPresented: $scanning) {
            ScanSheet { scanned in
                scanning = false
                pair(scanned)
            }
        }
        Section {
            TextField("Pairing code", text: $code)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Pair") { pair(code) }
                .disabled(!isReady || !PairingCode.isValid(code))
        } header: {
            Text("Or enter the code")
        } footer: {
            LocalNetworkHint()
        }
        .listRowBackground(Color.panel)
    }

    private var isReady: Bool { !model.busy && !deviceName.trimmed.isEmpty }

    private func pair(_ code: String) {
        Task { await model.pair(code: code, deviceName: deviceName) }
    }
}

private struct StorageSections: View {
    let model: SyncModel
    let deviceName: String

    @State private var mode = SyncSetup.Mode.join
    @State private var passphrase = ""
    @State private var usesS3 = false
    @State private var url = ""
    @State private var username = ""
    @State private var password = ""
    @State private var endpoint = ""
    @State private var region = ""
    @State private var bucket = ""
    @State private var prefix = ""
    @State private var pathStyle = true
    @State private var accessKeyId = ""
    @State private var secretAccessKey = ""

    var body: some View {
        Section {
            Picker("Store", selection: $mode) {
                Text("Join existing").tag(SyncSetup.Mode.join)
                Text("Start new").tag(SyncSetup.Mode.create)
            }
            .pickerStyle(.segmented)
            SecureField("Sync passphrase", text: $passphrase)
        } footer: {
            Text(mode == .join
                ? "Use the storage and passphrase you set up in Denote on your computer."
                : "Creates a new sync store. Other devices join it with the same passphrase.")
        }
        .listRowBackground(Color.panel)
        Section {
            Picker("Storage", selection: $usesS3) {
                Text("WebDAV").tag(false)
                Text("S3-compatible").tag(true)
            }
            .pickerStyle(.segmented)
            if usesS3 {
                TextField("Endpoint URL", text: $endpoint).keyboardType(.URL)
                TextField("Region", text: $region)
                TextField("Bucket", text: $bucket)
                TextField("Prefix (optional)", text: $prefix)
                Toggle("Path-style addressing", isOn: $pathStyle)
                TextField("Access key ID", text: $accessKeyId)
                SecureField("Secret access key", text: $secretAccessKey)
            } else {
                TextField("WebDAV URL", text: $url).keyboardType(.URL)
                TextField("Username", text: $username)
                SecureField("Password", text: $password)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .listRowBackground(Color.panel)
        Section {
            Button(mode == .join ? "Join sync" : "Start sync") {
                Task { await model.configure(setup) }
            }
            .disabled(model.busy || !isComplete)
        }
        .listRowBackground(Color.panel)
    }

    private var isComplete: Bool {
        let required = usesS3 ? [endpoint, bucket, accessKeyId, secretAccessKey] : [url, username, password]
        return !passphrase.isEmpty && ([deviceName] + required).allSatisfy { !$0.trimmed.isEmpty }
    }

    private var setup: SyncSetup {
        let storage: SyncStorage = usesS3
            ? .s3(.init(
                endpoint: endpoint.trimmed, region: region.trimmed, bucket: bucket.trimmed, prefix: prefix.trimmed,
                pathStyle: pathStyle, accessKeyId: accessKeyId.trimmed, secretAccessKey: secretAccessKey
            ))
            : .webDAV(.init(url: url.trimmed, username: username.trimmed, password: password))
        return SyncSetup(mode: mode, deviceName: deviceName.trimmed, passphrase: passphrase, backend: storage)
    }
}
