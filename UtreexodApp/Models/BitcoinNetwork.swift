import Foundation
import BitcoinDevKit

enum BitcoinNetwork: String, CaseIterable, Identifiable, Codable {
    case mainnet
    case signet
    case testnet

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mainnet: return "Mainnet"
        case .signet: return "Signet"
        case .testnet: return "Testnet3"
        }
    }

    var subtitle: String {
        switch self {
        case .mainnet: return "Real Bitcoin (AssumeUtreexo CSN)"
        case .signet: return "Recommended for testing (fast sync, free coins)"
        case .testnet: return "Bitcoin Testnet3"
        }
    }

    var utreexodName: String {
        switch self {
        case .mainnet: return "mainnet"
        case .signet: return "signet"
        case .testnet: return "testnet"
        }
    }

    var bdkNetwork: Network {
        switch self {
        case .mainnet: return .bitcoin
        case .signet: return .signet
        case .testnet: return .testnet
        }
    }

    var bdkNetworkKind: NetworkKind {
        switch self {
        case .mainnet: return .main
        case .signet, .testnet: return .test
        }
    }

    /// Standard BIP84 account derivation path producing a depth-3 account xpub/tpub.
    var bip84AccountPath: String {
        switch self {
        case .mainnet: return "m/84'/0'/0'"
        case .signet, .testnet: return "m/84'/1'/0'"
        }
    }

    var isTestNetwork: Bool {
        self != .mainnet
    }

    var ticker: String {
        switch self {
        case .mainnet: return "BTC"
        case .signet: return "sBTC"
        case .testnet: return "tBTC"
        }
    }
}
