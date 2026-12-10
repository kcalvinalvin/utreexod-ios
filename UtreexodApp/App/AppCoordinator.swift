import BackgroundTasks
import Foundation
import UIKit

@MainActor
final class AppCoordinator: ObservableObject {
    static let backgroundSyncTaskIdentifier: String = {
        let bundleID = Bundle.main.bundleIdentifier ?? "info.kcalvinalvin.utreexod"
        return "\(bundleID).sync"
    }()

    @Published var network: BitcoinNetwork {
        didSet {
            UserDefaults.standard.set(network.rawValue, forKey: Self.networkKey)
        }
    }
    @Published var customPeers: String {
        didSet {
            UserDefaults.standard.set(customPeers, forKey: Self.customPeersKey)
        }
    }
    @Published var isBootstrapping: Bool = true
    @Published var userPausedNode: Bool = false
    @Published var pendingBackupMnemonic: String?

    let nodeManager = NodeManager()
    let walletManager = WalletManager()

    private var lastAutoSyncDate: Date = .distantPast
    private var memoryWarningObserver: NSObjectProtocol?

    private static let networkKey = "org.utreexo.wallet.activeNetwork"
    private static let customPeersKey = "org.utreexo.wallet.customPeers"

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.networkKey),
           let saved = BitcoinNetwork(rawValue: raw) {
            self.network = saved
        } else {
            self.network = .signet
        }
        self.customPeers = UserDefaults.standard.string(forKey: Self.customPeersKey) ?? ""

        wireCallbacks()

        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.nodeManager.handleMemoryWarning()
            }
        }
    }

    deinit {
        if let obs = memoryWarningObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    var needsOnboarding: Bool {
        !walletManager.isLoaded
    }

    func bootstrap() async {
        isBootstrapping = true
        do {
            let loaded = try await walletManager.loadSavedWallet(for: network)
            if loaded && !userPausedNode {
                await startNodeAndSync()
            }
        } catch {
            walletManager.errorMessage = error.localizedDescription
        }
        isBootstrapping = false
    }

    func createWallet(on selectedNetwork: BitcoinNetwork) async throws -> String {
        if nodeManager.isRunning {
            await nodeManager.stop()
        }
        network = selectedNetwork
        let phrase = try await walletManager.createNewWallet(for: selectedNetwork)
        pendingBackupMnemonic = phrase
        userPausedNode = false
        await startNodeAndSync()
        return phrase
    }

    func restoreWallet(mnemonic: String, on selectedNetwork: BitcoinNetwork) async throws {
        if nodeManager.isRunning {
            await nodeManager.stop()
        }
        network = selectedNetwork
        try await walletManager.restoreWallet(mnemonicPhrase: mnemonic, for: selectedNetwork)
        userPausedNode = false
        await startNodeAndSync()
    }

    func switchNetwork(to target: BitcoinNetwork) async {
        guard target != network else { return }
        await nodeManager.stop()
        network = target
        userPausedNode = false
        await bootstrap()
    }

    func startNodeAndSync() async {
        userPausedNode = false
        let xpub = walletManager.accountXpub.isEmpty ? nil : walletManager.accountXpub
        await nodeManager.start(network: network, xpub: xpub, addPeers: customPeers)
        let addr = nodeManager.electrumAddr
        if !addr.isEmpty && walletManager.isLoaded {
            await walletManager.sync(electrumAddr: addr, forceFullScan: true)
        }
    }

    func stopNodeManually() async {
        userPausedNode = true
        await nodeManager.stop()
    }

    func syncWalletNow(fullScan: Bool = false) async {
        let addr = nodeManager.electrumAddr
        guard !addr.isEmpty else { return }
        await walletManager.sync(electrumAddr: addr, forceFullScan: fullScan)
    }

    func handleSceneDidEnterBackground() {
        scheduleBackgroundSync()
        guard nodeManager.isRunning else { return }

        var bgTaskID: UIBackgroundTaskIdentifier = .invalid
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "UtreexodGracefulShutdown") {
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
                bgTaskID = .invalid
            }
        }

        Task {
            await nodeManager.stop()
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
                bgTaskID = .invalid
            }
        }
    }

    func handleSceneDidBecomeActive() {
        guard walletManager.isLoaded, !userPausedNode, !nodeManager.isRunning else { return }
        Task {
            await startNodeAndSync()
        }
    }

    func scheduleBackgroundSync() {
        let request = BGProcessingTaskRequest(identifier: Self.backgroundSyncTaskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = true
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func handleBackgroundProcessingTask(_ task: BGProcessingTask) {
        scheduleBackgroundSync()

        let syncJob = Task {
            guard walletManager.hasSavedWallet(for: network) else {
                task.setTaskCompleted(success: true)
                return
            }
            if !walletManager.isLoaded {
                _ = try? await walletManager.loadSavedWallet(for: network)
            }
            await startNodeAndSync()
            // Allow up to 25 seconds of catch-up while charging in the background.
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            await syncWalletNow(fullScan: false)
            await nodeManager.stop()
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            syncJob.cancel()
            Task { @MainActor in
                await self.nodeManager.stop()
                task.setTaskCompleted(success: false)
            }
        }
    }

    func wipeWalletAndStop() async {
        await nodeManager.stop()
        walletManager.wipeWallet(for: network)
        userPausedNode = false
    }

    private func wireCallbacks() {
        nodeManager.onNodeReady = { [weak self] electrumAddr in
            Task { @MainActor [weak self] in
                guard let self, self.walletManager.isLoaded else { return }
                await self.walletManager.sync(electrumAddr: electrumAddr, forceFullScan: true)
            }
        }

        nodeManager.onBlockConnected = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.walletManager.isLoaded else { return }
                let now = Date()
                // Debounce rapid block catch-up; always sync promptly once near tip.
                let minInterval: TimeInterval = self.nodeManager.status.synced ? 2.0 : 12.0
                guard now.timeIntervalSince(self.lastAutoSyncDate) >= minInterval else { return }
                self.lastAutoSyncDate = now
                let addr = self.nodeManager.electrumAddr
                if !addr.isEmpty {
                    await self.walletManager.sync(electrumAddr: addr, forceFullScan: false)
                }
            }
        }
    }
}
