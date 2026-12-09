import Foundation

struct NodeStatus: Codable, Equatable {
    var running: Bool = false
    var state: String = "stopped"
    var network: String = "signet"
    var version: String = ""
    var blockHeight: Int32 = 0
    var blockHash: String = ""
    var blockTime: Int64 = 0
    var headerHeight: Int32 = 0
    var headerHash: String = ""
    var assumeUtreexoHeight: Int32 = 0
    var synced: Bool = false
    var syncProgress: Double = 0.0
    var peerCount: Int = 0
    var utreexoPeerCount: Int = 0
    var numLeaves: UInt64 = 0
    var roots: [String] = []
    var electrumAddr: String = ""
    var bytesReceived: UInt64 = 0
    var bytesSent: UInt64 = 0
    var mempoolCount: Int = 0
    var feeRateSatPerVB: Double = 0.0
    var heapInUseBytes: UInt64 = 0

    var syncPhaseLabel: String {
        if !running {
            return state.capitalized
        }
        if synced && blockHeight > 0 {
            return "Synced"
        }
        if peerCount == 0 {
            return "Finding Utreexo peers..."
        }
        if assumeUtreexoHeight > 0 && blockHeight < assumeUtreexoHeight {
            return "Syncing headers to AssumeUtreexo"
        }
        return "Validating blocks & Utreexo proofs"
    }
}

struct PeerInfo: Codable, Identifiable, Equatable {
    let id: Int32
    let addr: String
    let userAgent: String
    let startingHeight: Int32
    let lastBlock: Int32
    let utreexo: Bool
    let inbound: Bool
    let bytesSent: UInt64
    let bytesReceived: UInt64
    let pingMicros: Int64
}

struct WalletBalanceSnapshot: Equatable {
    var confirmed: UInt64 = 0
    var trustedPending: UInt64 = 0
    var untrustedPending: UInt64 = 0
    var immature: UInt64 = 0
    var total: UInt64 = 0

    var pending: UInt64 {
        trustedPending + untrustedPending
    }
}

struct WalletTransactionItem: Identifiable, Equatable {
    let id: String
    let sent: UInt64
    let received: UInt64
    let fee: UInt64?
    let balanceDelta: Int64
    let confirmed: Bool
    let confirmationHeight: UInt32?
    let timestamp: Date?

    var isIncoming: Bool {
        balanceDelta >= 0
    }

    var absDelta: UInt64 {
        balanceDelta >= 0 ? UInt64(balanceDelta) : UInt64(-balanceDelta)
    }
}

struct WalletUTXOItem: Identifiable, Equatable {
    let txid: String
    let vout: UInt32
    let amount: UInt64
    let isChange: Bool
    let derivationIndex: UInt32
    let confirmed: Bool
    let confirmationHeight: UInt32?

    var id: String { "\(txid):\(vout)" }
}

struct SendPreview: Equatable {
    let recipient: String
    let amountSat: UInt64
    let feeSat: UInt64
    let feeRateSatPerVb: UInt64
    let isDrain: Bool
    let vsize: UInt64
}

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

enum BitcoinFormatters {
    private static let satFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        return f
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .binary
        return f
    }()

    static func sats(_ value: UInt64) -> String {
        let formatted = satFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
        return "\(formatted) sats"
    }

    static func btc(_ sats: UInt64, ticker: String) -> String {
        let btcVal = Double(sats) / 100_000_000.0
        return String(format: "%.8f %@", btcVal, ticker)
    }

    static func bytes(_ count: UInt64) -> String {
        byteFormatter.string(fromByteCount: Int64(min(count, UInt64(Int64.max))))
    }

    static func shortHash(_ hash: String) -> String {
        guard hash.count > 16 else { return hash }
        return "\(hash.prefix(8))...\(hash.suffix(8))"
    }
}
