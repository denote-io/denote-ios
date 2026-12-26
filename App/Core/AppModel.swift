import Foundation

/// What lives as long as the app.
final class AppModel {
    let core = CoreLoader()
    let sync: SyncCoordinator
    let links = LinkPreferences()

    init() {
        sync = SyncCoordinator(bridge: core.bridge)
    }
}
