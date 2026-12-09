import Foundation
import UIKit
import Utreexod

enum NodeManagerError: LocalizedError {
    case configCreationFailed
    case nodeCreationFailed(String)

    var errorDescription: String? {
        switch self {
        case .configCreationFailed:
            return "Failed to initialize utreexod mobile configuration."
        case .nodeCreationFailed(let message):
            return message
        }
    }
}

private final class NodeEventBridge: NSObject, UtreexodMobileEventListenerProtocol {
    var onLogCallback: ((String) -> Void)?
    var onStateCallback: ((String, String) -> Void)?
    var onBlockCallback: ((Int64, String) -> Void)?

    func onLog(_ line: String?) {
        guard let line = line, !line.isEmpty else { return }
        onLogCallback?(line)
    }

    func onStateChanged(_ state: String?, detail: String?) {
        onStateCallback?(state ?? "", detail ?? "")
    }

    func onBlockConnected(_ height: Int64, hash: String?) {
        onBlockCallback?(height, hash ?? "")
    }
}

@MainActor
final class NodeManager: ObservableObject {
    @Published private(set) var status: NodeStatus = NodeStatus()
    @Published private(set) var peers: [PeerInfo] = []
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var isTransitioning: Bool = false
    @Published var errorMessage: String?
    @Published var keepScreenAwake: Bool = true {
        didSet {
            updateIdleTimer()
        }
    }

    var onBlockConnected: ((Int64, String) -> Void)?
    var onNodeReady: ((String) -> Void)?

    private var goNode: UtreexodMobileNode?
    private let eventBridge = NodeEventBridge()
    private var pollTask: Task<Void, Never>?
    private let maxLogEntries = 400
    private var activeNetwork: BitcoinNetwork = .signet
    private var customPeers: String = ""

    init() {
        eventBridge.onLogCallback = { [weak self] line in
            Task { @MainActor [weak self] in
                self?.appendLog(line)
            }
        }
        eventBridge.onStateCallback = { [weak self] state, detail in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.status.state = state
                if state == "error" && !detail.isEmpty {
                    self.errorMessage = detail
                }
            }
        }
        eventBridge.onBlockCallback = { [weak self] height, hash in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.status.blockHeight = Int32(height)
                self.status.blockHash = hash
                self.onBlockConnected?(height, hash)
            }
        }
    }

    var isRunning: Bool {
        goNode?.isRunning() ?? false
    }

    var electrumAddr: String {
        goNode?.electrumAddr() ?? ""
    }

    var utreexodVersion: String {
        UtreexodMobileVersion()
    }

    static func dataDirectoryURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var dir = base.appendingPathComponent("utreexod", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Exclude regenerable blockchain data from iCloud backups (App Store guideline 2.23).
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    func start(network: BitcoinNetwork, xpub: String?, addPeers: String = "") async {
        guard !isTransitioning else { return }
        if isRunning { return }

        isTransitioning = true
        errorMessage = nil
        activeNetwork = network
        customPeers = addPeers

        do {
            let dataDir = try Self.dataDirectoryURL().path
            let bridge = self.eventBridge

            let startedNode: UtreexodMobileNode = try await Task.detached(priority: .userInitiated) {
                try Self.createAndStartNode(
                    dataDir: dataDir,
                    network: network,
                    xpub: xpub,
                    addPeers: addPeers,
                    electrumAddr: "127.0.0.1:50001",
                    bridge: bridge
                )
            }.value

            self.goNode = startedNode
            self.refreshNow()
            self.startPolling()
            self.updateIdleTimer()

            let boundElectrum = startedNode.electrumAddr()
            if !boundElectrum.isEmpty {
                self.onNodeReady?(boundElectrum)
            }
        } catch {
            self.errorMessage = error.localizedDescription
            self.appendLog("[ERR] Failed to start node: \(error.localizedDescription)")
        }

        isTransitioning = false
    }

    nonisolated private static func createAndStartNode(
        dataDir: String,
        network: BitcoinNetwork,
        xpub: String?,
        addPeers: String,
        electrumAddr: String,
        bridge: NodeEventBridge
    ) throws -> UtreexodMobileNode {
        func buildNode(listenAddr: String) throws -> UtreexodMobileNode {
            guard let cfg = UtreexodMobileDefaultConfig(dataDir, network.utreexodName) else {
                throw NodeManagerError.configCreationFailed
            }
            cfg.electrumListenAddr = listenAddr
            cfg.pruneMiB = 550
            cfg.maxPeers = 8
            cfg.memoryLimitMiB = 384
            cfg.assumeUtreexo = true
            cfg.logLevel = "info"
            cfg.enableLogFile = true
            if let xpub = xpub, !xpub.isEmpty {
                cfg.xpubs = xpub
            }
            if !addPeers.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cfg.addPeers = addPeers
            }

            var initErr: NSError?
            guard let node = UtreexodMobileNewNode(cfg, bridge, &initErr) else {
                throw NodeManagerError.nodeCreationFailed(
                    initErr?.localizedDescription ?? "Unknown error creating utreexod node."
                )
            }
            return node
        }

        let primary = try buildNode(listenAddr: electrumAddr)
        do {
            try primary.start()
            return primary
        } catch {
            // If default port 50001 is busy, retry with an ephemeral loopback port.
            if electrumAddr != "127.0.0.1:0" {
                let fallback = try buildNode(listenAddr: "127.0.0.1:0")
                try fallback.start()
                return fallback
            }
            throw error
        }
    }

    func stop() async {
        guard !isTransitioning else { return }
        pollTask?.cancel()
        pollTask = nil

        guard let node = goNode else {
            status.running = false
            status.state = "stopped"
            updateIdleTimer()
            return
        }

        isTransitioning = true
        await Task.detached(priority: .userInitiated) {
            do {
                try node.stop()
            } catch {
                // Best effort stop during background transitions.
            }
        }.value

        self.goNode = nil
        self.peers = []
        self.status.running = false
        self.status.state = "stopped"
        self.status.peerCount = 0
        self.status.utreexoPeerCount = 0
        self.status.electrumAddr = ""
        self.isTransitioning = false
        self.updateIdleTimer()
    }

    func registerXpub(_ xpub: String) async throws {
        guard let node = goNode, node.isRunning() else { return }
        try await Task.detached(priority: .userInitiated) {
            try node.registerBip84Xpub(xpub)
        }.value
    }

    func broadcastRawTransaction(hex: String) async throws -> String {
        guard let node = goNode, node.isRunning() else {
            throw NodeManagerError.nodeCreationFailed("Node must be running to broadcast transactions.")
        }
        return try await Task.detached(priority: .userInitiated) {
            let result = try node.broadcastTxHex(hex)
            return result.txID
        }.value
    }

    func handleMemoryWarning() {
        UtreexodMobileFreeOSMemory()
        appendLog("[WRN] iOS memory warning received; requested Go heap release.")
    }

    func clearLogs() {
        logs.removeAll()
    }

    func resetBlockchainData(for network: BitcoinNetwork) async throws {
        if isRunning {
            await stop()
        }
        let baseDir = try Self.dataDirectoryURL()
        let netDir = baseDir.appendingPathComponent(network.utreexodName, isDirectory: true)
        if FileManager.default.fileExists(atPath: netDir.path) {
            try FileManager.default.removeItem(at: netDir)
        }
        status = NodeStatus(network: network.utreexodName)
        appendLog("[INF] Cleared blockchain data for \(network.displayName).")
    }

    func refreshNow() {
        guard let node = goNode else { return }
        Task.detached(priority: .utility) { [weak self] in
            let statusJSON = node.statusJSON()
            let peersJSON = node.peersJSON()
            let decoder = JSONDecoder()

            let decodedStatus = statusJSON.data(using: .utf8)
                .flatMap { try? decoder.decode(NodeStatus.self, from: $0) }
            let decodedPeers = peersJSON.data(using: .utf8)
                .flatMap { try? decoder.decode([PeerInfo].self, from: $0) }

            await MainActor.run { [weak self] in
                guard let self else { return }
                if let decodedStatus {
                    self.status = decodedStatus
                }
                if let decodedPeers {
                    self.peers = decodedPeers
                }
            }
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { break }
                self?.refreshNow()
            }
        }
    }

    private func appendLog(_ line: String) {
        logs.append(LogEntry(text: line))
        if logs.count > maxLogEntries {
            logs.removeFirst(logs.count - maxLogEntries)
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepScreenAwake && isRunning
    }
}
