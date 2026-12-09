import Foundation
import BitcoinDevKit

enum WalletManagerError: LocalizedError {
    case walletNotLoaded
    case invalidMnemonic
    case invalidAddress
    case invalidAmount
    case psbtNotFinalized
    case nodeElectrumUnavailable

    var errorDescription: String? {
        switch self {
        case .walletNotLoaded:
            return "Wallet is not loaded yet."
        case .invalidMnemonic:
            return "Invalid 12- or 24-word BIP39 recovery phrase."
        case .invalidAddress:
            return "Invalid Bitcoin address for the active network."
        case .invalidAmount:
            return "Enter a valid amount in satoshis."
        case .psbtNotFinalized:
            return "Failed to finalize transaction signatures."
        case .nodeElectrumUnavailable:
            return "Embedded utreexod Electrum server is not running."
        }
    }
}

private final class WalletEngine {
    let network: BitcoinNetwork
    let wallet: Wallet
    let persister: Persister
    let accountXpub: String

    init(mnemonicPhrase: String, network: BitcoinNetwork, dbPath: String, createIfMissing: Bool) throws {
        self.network = network

        let mnemonic = try Mnemonic.fromString(mnemonic: mnemonicPhrase)
        let secretKey = DescriptorSecretKey(
            networkKind: network.bdkNetworkKind,
            mnemonic: mnemonic,
            password: nil
        )

        let accountPath = try DerivationPath(path: network.bip84AccountPath)
        let accountSecret = try secretKey.derive(path: accountPath)
        self.accountXpub = Self.extractBareExtendedPublicKey(from: accountSecret.asPublic().description)

        let externalDesc = Descriptor.newBip84(
            secretKey: secretKey,
            keychainKind: .external,
            networkKind: network.bdkNetworkKind
        )
        let internalDesc = Descriptor.newBip84(
            secretKey: secretKey,
            keychainKind: .internal,
            networkKind: network.bdkNetworkKind
        )

        let persister = try Persister.newSqlite(path: dbPath)
        self.persister = persister

        if !createIfMissing && FileManager.default.fileExists(atPath: dbPath) {
            do {
                self.wallet = try Wallet.load(
                    descriptor: externalDesc,
                    changeDescriptor: internalDesc,
                    persister: persister
                )
            } catch {
                self.wallet = try Wallet(
                    descriptor: externalDesc,
                    changeDescriptor: internalDesc,
                    network: network.bdkNetwork,
                    persister: persister
                )
            }
        } else {
            self.wallet = try Wallet(
                descriptor: externalDesc,
                changeDescriptor: internalDesc,
                network: network.bdkNetwork,
                persister: persister
            )
        }
        _ = try? self.wallet.persist(persister: persister)
    }

    /// Converts a BDK descriptor public key such as
    /// `[73c5da0a/84'/0'/0']xpub6Cat.../*` into the bare BIP32 extended public
    /// key (`xpub6Cat...` or `tpubDC8m...`) expected by utreexod's WatchOnlyWallet.
    static func extractBareExtendedPublicKey(from descriptorKey: String) -> String {
        var key = descriptorKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let closeBracket = key.firstIndex(of: "]") {
            key = String(key[key.index(after: closeBracket)...])
        }
        if let slash = key.firstIndex(of: "/") {
            key = String(key[..<slash])
        }
        return key
    }

    func snapshotBalance() -> WalletBalanceSnapshot {
        let b = wallet.balance()
        return WalletBalanceSnapshot(
            confirmed: b.confirmed.toSat(),
            trustedPending: b.trustedPending.toSat(),
            untrustedPending: b.untrustedPending.toSat(),
            immature: b.immature.toSat(),
            total: b.total.toSat()
        )
    }

    func nextUnusedAddress() -> (address: String, index: UInt32) {
        let info = wallet.nextUnusedAddress(keychain: .external)
        _ = try? wallet.persist(persister: persister)
        return (info.address.description, info.index)
    }

    func revealFreshAddress() -> (address: String, index: UInt32) {
        let info = wallet.revealNextAddress(keychain: .external)
        _ = try? wallet.persist(persister: persister)
        return (info.address.description, info.index)
    }

    func listTransactions() -> [WalletTransactionItem] {
        let canonical = wallet.transactions()
        var items: [WalletTransactionItem] = []
        items.reserveCapacity(canonical.count)

        for ctx in canonical {
            let txid = ctx.transaction.computeTxid()
            let details = wallet.txDetails(txid: txid)
            let sent = details?.sent.toSat() ?? 0
            let received = details?.received.toSat() ?? 0
            let delta = details?.balanceDelta ?? (Int64(received) - Int64(sent))
            let fee = details?.fee?.toSat()

            let confirmed: Bool
            let height: UInt32?
            let timestamp: Date?

            switch ctx.chainPosition {
            case .confirmed(let confirmationBlockTime, _):
                confirmed = true
                height = confirmationBlockTime.blockId.height
                timestamp = Date(timeIntervalSince1970: TimeInterval(confirmationBlockTime.confirmationTime))
            case .unconfirmed(let seenTs):
                confirmed = false
                height = nil
                timestamp = seenTs.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            }

            items.append(WalletTransactionItem(
                id: txid.description,
                sent: sent,
                received: received,
                fee: fee,
                balanceDelta: delta,
                confirmed: confirmed,
                confirmationHeight: height,
                timestamp: timestamp
            ))
        }

        return items.sorted { lhs, rhs in
            if lhs.confirmed != rhs.confirmed {
                return !lhs.confirmed // Unconfirmed first
            }
            return (lhs.timestamp ?? .distantFuture) > (rhs.timestamp ?? .distantFuture)
        }
    }

    func listUTXOs() -> [WalletUTXOItem] {
        wallet.listUnspent().map { output in
            let confirmed: Bool
            let height: UInt32?
            switch output.chainPosition {
            case .confirmed(let cbt, _):
                confirmed = true
                height = cbt.blockId.height
            case .unconfirmed:
                confirmed = false
                height = nil
            }
            return WalletUTXOItem(
                txid: output.outpoint.txid.description,
                vout: output.outpoint.vout,
                amount: output.txout.value.toSat(),
                isChange: output.keychain == .internal,
                derivationIndex: output.derivationIndex,
                confirmed: confirmed,
                confirmationHeight: height
            )
        }
    }

    func sync(electrumAddr: String, fullScan: Bool) throws {
        let client = try ElectrumClient(url: "tcp://\(electrumAddr)")
        // fetchPrevTxouts: false because utreexod's watch-only Electrum server
        // stores only transactions relevant to our registered xpub (no full txindex).
        let update: Update
        if fullScan {
            let request = try wallet.startFullScan().build()
            update = try client.fullScan(
                request: request,
                stopGap: 20,
                batchSize: 10,
                fetchPrevTxouts: false
            )
        } else {
            let request = try wallet.startSyncWithRevealedSpks().build()
            update = try client.sync(
                request: request,
                batchSize: 10,
                fetchPrevTxouts: false
            )
        }
        try wallet.applyUpdate(update: update)
        _ = try wallet.persist(persister: persister)
    }

    func buildPreview(
        recipient: String,
        amountSat: UInt64,
        feeRateSatPerVb: UInt64,
        drain: Bool
    ) throws -> SendPreview {
        let addr = try Address(address: recipient, network: network.bdkNetwork)
        let rate = try FeeRate.fromSatPerVb(satVb: max(1, feeRateSatPerVb))

        var builder = TxBuilder().feeRate(feeRate: rate)
        if drain {
            builder = builder.drainWallet().drainTo(script: addr.scriptPubkey())
        } else {
            guard amountSat > 0 else { throw WalletManagerError.invalidAmount }
            builder = builder.addRecipient(
                script: addr.scriptPubkey(),
                amount: Amount.fromSat(satoshi: amountSat)
            )
        }

        let psbt = try builder.finish(wallet: wallet)
        let feeSat = try psbt.fee()
        _ = try? wallet.sign(psbt: psbt, signOptions: nil)
        let tx = try psbt.extractTxUncheckedFeeRate()

        let effectiveAmount: UInt64
        if drain {
            let totalSpendable = wallet.balance().trustedSpendable.toSat()
            effectiveAmount = totalSpendable > feeSat ? (totalSpendable - feeSat) : 0
        } else {
            effectiveAmount = amountSat
        }

        return SendPreview(
            recipient: recipient,
            amountSat: effectiveAmount,
            feeSat: feeSat,
            feeRateSatPerVb: max(1, feeRateSatPerVb),
            isDrain: drain,
            vsize: tx.vsize()
        )
    }

    func signAndBroadcast(
        recipient: String,
        amountSat: UInt64,
        feeRateSatPerVb: UInt64,
        drain: Bool,
        electrumAddr: String
    ) throws -> String {
        let addr = try Address(address: recipient, network: network.bdkNetwork)
        let rate = try FeeRate.fromSatPerVb(satVb: max(1, feeRateSatPerVb))

        var builder = TxBuilder().feeRate(feeRate: rate)
        if drain {
            builder = builder.drainWallet().drainTo(script: addr.scriptPubkey())
        } else {
            guard amountSat > 0 else { throw WalletManagerError.invalidAmount }
            builder = builder.addRecipient(
                script: addr.scriptPubkey(),
                amount: Amount.fromSat(satoshi: amountSat)
            )
        }

        let psbt = try builder.finish(wallet: wallet)
        let finalized = try wallet.sign(psbt: psbt, signOptions: nil)
        guard finalized else {
            throw WalletManagerError.psbtNotFinalized
        }

        let tx = try psbt.extractTx()
        let client = try ElectrumClient(url: "tcp://\(electrumAddr)")
        let txid = try client.transactionBroadcast(tx: tx)
        _ = try? wallet.persist(persister: persister)
        return txid.description
    }
}

@MainActor
final class WalletManager: ObservableObject {
    @Published private(set) var isLoaded: Bool = false
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var balance: WalletBalanceSnapshot = WalletBalanceSnapshot()
    @Published private(set) var currentAddress: String = ""
    @Published private(set) var currentAddressIndex: UInt32 = 0
    @Published private(set) var accountXpub: String = ""
    @Published private(set) var transactions: [WalletTransactionItem] = []
    @Published private(set) var utxos: [WalletUTXOItem] = []
    @Published private(set) var lastSyncedAt: Date?
    @Published var errorMessage: String?

    private let keychain = KeychainStore()
    private let workQueue = DispatchQueue(label: "org.utreexo.wallet.bdk", qos: .userInitiated)
    private var engine: WalletEngine?
    private var hasCompletedInitialFullScan = false

    func hasSavedWallet(for network: BitcoinNetwork) -> Bool {
        keychain.hasMnemonic(for: network)
    }

    func savedMnemonic(for network: BitcoinNetwork) -> String? {
        keychain.loadMnemonic(for: network)
    }

    func createNewWallet(for network: BitcoinNetwork) async throws -> String {
        let phrase = Mnemonic(wordCount: .words12).description
        try await restoreWallet(mnemonicPhrase: phrase, for: network)
        return phrase
    }

    func restoreWallet(mnemonicPhrase: String, for network: BitcoinNetwork) async throws {
        let normalized = mnemonicPhrase
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased()

        // Validate BIP39 phrase before saving.
        do {
            _ = try Mnemonic.fromString(mnemonic: normalized)
        } catch {
            throw WalletManagerError.invalidMnemonic
        }

        try keychain.saveMnemonic(normalized, for: network)
        // Reset previous SQLite cache on restore so BDK performs a clean scan.
        if let dbURL = try? Self.walletDatabaseURL(for: network),
           FileManager.default.fileExists(atPath: dbURL.path) {
            try? FileManager.default.removeItem(at: dbURL)
        }
        hasCompletedInitialFullScan = false
        try await openEngine(mnemonicPhrase: normalized, network: network, createIfMissing: true)
    }

    func loadSavedWallet(for network: BitcoinNetwork) async throws -> Bool {
        guard let phrase = keychain.loadMnemonic(for: network) else {
            clearState()
            return false
        }
        hasCompletedInitialFullScan = false
        try await openEngine(mnemonicPhrase: phrase, network: network, createIfMissing: false)
        return true
    }

    func sync(electrumAddr: String, forceFullScan: Bool = false) async {
        guard let engine = self.engine else { return }
        guard !electrumAddr.isEmpty else { return }
        guard !isSyncing else { return }

        isSyncing = true
        errorMessage = nil
        let doFullScan = forceFullScan || !hasCompletedInitialFullScan

        do {
            let result = try await runOnWorkQueue {
                try engine.sync(electrumAddr: electrumAddr, fullScan: doFullScan)
                return (
                    engine.snapshotBalance(),
                    engine.nextUnusedAddress(),
                    engine.listTransactions(),
                    engine.listUTXOs()
                )
            }
            self.balance = result.0
            self.currentAddress = result.1.address
            self.currentAddressIndex = result.1.index
            self.transactions = result.2
            self.utxos = result.3
            self.hasCompletedInitialFullScan = true
            self.lastSyncedAt = Date()
        } catch {
            self.errorMessage = "Wallet sync failed: \(error.localizedDescription)"
        }

        isSyncing = false
    }

    func revealNextAddress() async {
        guard let engine = self.engine else { return }
        let next = await runOnWorkQueue {
            engine.revealFreshAddress()
        }
        self.currentAddress = next.address
        self.currentAddressIndex = next.index
    }

    func buildSendPreview(
        recipient: String,
        amountSat: UInt64,
        feeRateSatPerVb: UInt64,
        drain: Bool
    ) async throws -> SendPreview {
        guard let engine = self.engine else {
            throw WalletManagerError.walletNotLoaded
        }
        return try await runOnWorkQueue {
            try engine.buildPreview(
                recipient: recipient.trimmingCharacters(in: .whitespacesAndNewlines),
                amountSat: amountSat,
                feeRateSatPerVb: feeRateSatPerVb,
                drain: drain
            )
        }
    }

    func signAndBroadcast(
        recipient: String,
        amountSat: UInt64,
        feeRateSatPerVb: UInt64,
        drain: Bool,
        electrumAddr: String
    ) async throws -> String {
        guard let engine = self.engine else {
            throw WalletManagerError.walletNotLoaded
        }
        guard !electrumAddr.isEmpty else {
            throw WalletManagerError.nodeElectrumUnavailable
        }
        let txid = try await runOnWorkQueue {
            try engine.signAndBroadcast(
                recipient: recipient.trimmingCharacters(in: .whitespacesAndNewlines),
                amountSat: amountSat,
                feeRateSatPerVb: feeRateSatPerVb,
                drain: drain,
                electrumAddr: electrumAddr
            )
        }
        await sync(electrumAddr: electrumAddr, forceFullScan: false)
        return txid
    }

    func wipeWallet(for network: BitcoinNetwork) {
        keychain.deleteMnemonic(for: network)
        if let dbURL = try? Self.walletDatabaseURL(for: network),
           FileManager.default.fileExists(atPath: dbURL.path) {
            try? FileManager.default.removeItem(at: dbURL)
        }
        clearState()
    }

    private func clearState() {
        engine = nil
        isLoaded = false
        balance = WalletBalanceSnapshot()
        currentAddress = ""
        currentAddressIndex = 0
        accountXpub = ""
        transactions = []
        utxos = []
        lastSyncedAt = nil
        hasCompletedInitialFullScan = false
    }

    private func openEngine(mnemonicPhrase: String, network: BitcoinNetwork, createIfMissing: Bool) async throws {
        let dbURL = try Self.walletDatabaseURL(for: network)
        let opened = try await runOnWorkQueue {
            let eng = try WalletEngine(
                mnemonicPhrase: mnemonicPhrase,
                network: network,
                dbPath: dbURL.path,
                createIfMissing: createIfMissing
            )
            return (
                eng,
                eng.snapshotBalance(),
                eng.nextUnusedAddress(),
                eng.listTransactions(),
                eng.listUTXOs()
            )
        }
        self.engine = opened.0
        self.accountXpub = opened.0.accountXpub
        self.balance = opened.1
        self.currentAddress = opened.2.address
        self.currentAddressIndex = opened.2.index
        self.transactions = opened.3
        self.utxos = opened.4
        self.isLoaded = true
    }

    private static func walletDatabaseURL(for network: BitcoinNetwork) throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var dir = base
            .appendingPathComponent("utreexod-wallet", isDirectory: true)
            .appendingPathComponent(network.rawValue, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir.appendingPathComponent("bdk.sqlite")
    }

    private func runOnWorkQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            workQueue.async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func runOnWorkQueue<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            workQueue.async {
                continuation.resume(returning: work())
            }
        }
    }
}
