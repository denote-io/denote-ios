import SwiftUI

@main
struct DenoteApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var app = AppModel()

    /// Unit tests load into the app, and must not run next to its real core.
    private let isHostingTests = NSClassFromString("XCTestCase") != nil

    var body: some Scene {
        WindowGroup {
            if isHostingTests {
                Color.canvas
            } else {
                RootView(app: app)
                    .task { await app.sync.watchNetwork() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard !isHostingTests else { return }
            switch phase {
            case .active: app.sync.syncSoon()
            case .background: app.sync.scheduleRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(SyncCoordinator.refreshTask)) {
            await app.sync.backgroundRefresh()
        }
    }
}

enum Route: Hashable {
    case sync
    case folder(VaultInfo, path: String)
    case note(VaultInfo, path: String)
}

struct RootView: View {
    let app: AppModel
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            VaultsView(app: app)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .sync:
                        SyncView(app: app)
                    case .folder(let vault, let folder):
                        BrowserView(app: app, vault: vault, folder: folder) { path.append(.note(vault, path: $0)) }
                    case .note(let vault, let note):
                        EditorView(app: app, vault: vault, path: note) { path.append(.note(vault, path: $0)) }
                    }
                }
        }
        .tint(.accent)
    }
}
