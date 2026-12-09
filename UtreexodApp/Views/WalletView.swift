import SwiftUI
import UIKit

struct WalletView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var nodeManager: NodeManager
    @EnvironmentObject private var walletManager: WalletManager

    @State private var showReceive = false
    @State private var showSend = false
    @State private var showUTXOs = false
    @State private var showSatsUnit = true

    var body: some View {
        NavigationStack {
            List {
                // Balance & actions card
                Section {
                    VStack(spacing: 16) {
                        HStack {
                            NodeSyncBadge(status: nodeManager.status, network: coordinator.network)
                            Spacer()
                            Button {
                                showSatsUnit.toggle()
                            } label: {
                                Text(showSatsUnit ? "sats" : coordinator.network.ticker)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(spacing: 6) {
                            Text(
                                showSatsUnit
                                ? BitcoinFormatters.sats(walletManager.balance.total)
                                : BitcoinFormatters.btc(walletManager.balance.total, ticker: coordinator.network.ticker)
                            )
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)

                            if walletManager.balance.pending > 0 {
                                Text("Pending: \(BitcoinFormatters.sats(walletManager.balance.pending))")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else if let syncedAt = walletManager.lastSyncedAt {
                                Text("Synced \(syncedAt, style: .relative) ago via local utreexod")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Waiting for local utreexod node...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 12) {
                            Button {
                                showReceive = true
                            } label: {
                                Label("Receive", systemImage: "arrow.down.left")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)

                            Button {
                                showSend = true
                            } label: {
                                Label("Send", systemImage: "arrow.up.right")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .disabled(walletManager.balance.total == 0 || !nodeManager.isRunning)
                        }
                    }
                    .padding(.vertical, 8)
                }

                // Inline sync progress banner while catching up
                if nodeManager.isRunning && !nodeManager.status.synced {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(nodeManager.status.syncPhaseLabel)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(Int(nodeManager.status.syncProgress * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: nodeManager.status.syncProgress)
                                .tint(.orange)
                            HStack {
                                Text("Blocks: \(nodeManager.status.blockHeight) / \(nodeManager.status.headerHeight)")
                                Spacer()
                                Text("Peers: \(nodeManager.status.utreexoPeerCount)")
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let err = walletManager.errorMessage ?? nodeManager.errorMessage {
                    Section {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                // Transactions
                Section {
                    if walletManager.transactions.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text("No transactions yet")
                                .font(.subheadline.weight(.medium))
                            Text("Tap Receive to get a Native SegWit address verified by your embedded Utreexo node.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    } else {
                        ForEach(walletManager.transactions) { tx in
                            TransactionRow(tx: tx, ticker: coordinator.network.ticker, showSats: showSatsUnit)
                        }
                    }
                } header: {
                    HStack {
                        Text("Transactions")
                        Spacer()
                        if !walletManager.utxos.isEmpty {
                            Button("UTXOs (\(walletManager.utxos.count))") {
                                showUTXOs = true
                            }
                            .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Wallet")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await coordinator.syncWalletNow(fullScan: true) }
                    } label: {
                        if walletManager.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(walletManager.isSyncing || !nodeManager.isRunning)
                }
            }
            .refreshable {
                await coordinator.syncWalletNow(fullScan: false)
            }
            .sheet(isPresented: $showReceive) {
                ReceiveSheet()
            }
            .sheet(isPresented: $showSend) {
                SendSheet()
            }
            .sheet(isPresented: $showUTXOs) {
                UTXOListSheet(utxos: walletManager.utxos)
            }
        }
    }
}

private struct NodeSyncBadge: View {
    let status: NodeStatus
    let network: BitcoinNetwork

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(network.displayName)
                .font(.caption.weight(.semibold))
            Text("•")
                .foregroundStyle(.secondary)
            Text(status.running ? (status.synced ? "Height \(status.blockHeight)" : "Syncing") : "Stopped")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private var dotColor: Color {
        if !status.running { return .gray }
        if status.synced { return .green }
        return .orange
    }
}

private struct TransactionRow: View {
    let tx: WalletTransactionItem
    let ticker: String
    let showSats: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: tx.isIncoming ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill")
                .font(.title2)
                .foregroundStyle(tx.isIncoming ? .green : .orange)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tx.isIncoming ? "Received" : "Sent")
                        .font(.body.weight(.medium))
                    if !tx.confirmed {
                        Text("Unconfirmed")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.18), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }
                Text(BitcoinFormatters.shortHash(tx.id))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                let sign = tx.isIncoming ? "+" : "-"
                let formatted = showSats
                    ? BitcoinFormatters.sats(tx.absDelta)
                    : BitcoinFormatters.btc(tx.absDelta, ticker: ticker)
                Text("\(sign)\(formatted)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tx.isIncoming ? .green : .primary)

                if let height = tx.confirmationHeight {
                    Text("Block #\(height)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button {
                UIPasteboard.general.string = tx.id
            } label: {
                Label("Copy TXID", systemImage: "doc.on.doc")
            }
        }
    }
}

private struct UTXOListSheet: View {
    let utxos: [WalletUTXOItem]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(utxos) { utxo in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(BitcoinFormatters.sats(utxo.amount))
                            .font(.headline.monospacedDigit())
                        Spacer()
                        Text(utxo.isChange ? "Change #\(utxo.derivationIndex)" : "Receive #\(utxo.derivationIndex)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("\(BitcoinFormatters.shortHash(utxo.txid)):\(utxo.vout)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if let h = utxo.confirmationHeight {
                        Text("Confirmed at block #\(h)")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    } else {
                        Text("Unconfirmed (mempool)")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Unspent Outputs (UTXOs)")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
