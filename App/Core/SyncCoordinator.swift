import BackgroundTasks
import Network
import UIKit

/// Decides when to sync, on top of the core's own timer: after local changes, when the
/// app opens, when the network returns, and now and then in the background.
final class SyncCoordinator {
    static let refreshTask = "dev.mbianchi.denote.sync"
    private static let refreshInterval: TimeInterval = 15 * 60

    private let bridge: BridgeProvider
    private let delay: Duration
    private var scheduled: Task<Void, Never>?
    /// Counts local changes, so a change made while syncing is not taken as sent.
    private var changes = 0
    private var synced = 0

    init(bridge: @escaping BridgeProvider, delay: Duration = .seconds(1)) {
        self.bridge = bridge
        self.delay = delay
    }

    var hasUnsentChanges: Bool { changes != synced }

    /// Call after every change to a vault.
    func vaultChanged() {
        changes += 1
        syncSoon()
    }

    /// Syncs once changes settle, also when the user leaves the app meanwhile.
    func syncSoon() {
        scheduled?.cancel()
        scheduled = Task {
            await BackgroundActivity.run("Sync") {
                try? await Task.sleep(for: self.delay)
                if !Task.isCancelled { await self.run() }
            }
        }
    }

    /// Runs one sync when sync is set up. Returns whether nothing is left to do.
    @discardableResult
    func run() async -> Bool {
        let sent = changes
        do {
            let bridge = try await bridge()
            switch try await bridge.syncStatus().state {
            case .notConfigured, .needsPassphrase, .paused:
                return true
            case .idle, .running, .error:
                let done = try await bridge.syncRun().lastRun?.ok ?? false
                if done { synced = max(synced, sent) }
                return done
            }
        } catch {
            Log.sync.error("Sync failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Sends waiting changes each time a connection returns. Runs until cancelled.
    func watchNetwork() async {
        for await path in NWPathMonitor() where path.status == .satisfied && hasUnsentChanges {
            syncSoon()
        }
    }

    /// The system's background refresh: syncs and asks for the next one.
    func backgroundRefresh() async {
        scheduleRefresh()
        _ = await withTaskCancellationHandler {
            await run()
        } onCancel: {
            // Time is up. Stop cleanly before the system suspends the app.
            Task { @MainActor in try? await self.bridge().syncCancel() }
        }
    }

    /// iOS picks the moment, usually when the device is in use and online.
    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Self.refreshInterval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Expected in the simulator and when Background App Refresh is off.
            Log.sync.info("No background sync: \(error.localizedDescription)")
        }
    }

    func cancelRefresh() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTask)
    }
}

/// Keeps the app running for a short while after the user leaves it.
enum BackgroundActivity {
    static func run(_ name: String, _ operation: () async -> Void) async {
        var task = UIBackgroundTaskIdentifier.invalid
        func end() {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(withName: name) { end() }
        await operation()
        if task != .invalid { end() }
    }
}
