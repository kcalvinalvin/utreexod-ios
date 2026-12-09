import SwiftUI
import UIKit

struct NodeView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var nodeManager: NodeManager

    @State private var showRoots = false
    @State private var copiedElectrum = false

    var body: some View {
        NavigationStack {
            List {
                // Status & Start/Stop control
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(statusDotColor)
                                    .frame(width: 10, height: 10)
                                Text(nodeManager.status.syncPhaseLabel)
                                    .font(.headline)
                            }
                            Text("utreexod \(nodeManager.utreexodVersion) • \(coordinator.network.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task {
                                if nodeManager.isRunning {
                                    await coordinator.stopNodeManually()
                                } else {
                                    await coordinator.startNodeAndSync()
                                }
                            }
                        } label: {
                            if nodeManager.isTransitioning {
                                ProgressView()
                            } else {
                                Text(nodeManager.isRunning ? "Stop" : "Start")
                                    .fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(nodeManager.isRunning ? .red : .orange)
                        .disabled(nodeManager.isTransitioning)
                    }

                    if nodeManager.isRunning {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("AssumeUtreexo Sync")
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Text(String(format: "%.1f%%", nodeManager.status.syncProgress * 100))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: nodeManager.status.syncProgress)
                                .tint(nodeManager.status.synced ? .green : .orange)
                        }
                        .padding(.vertical, 2)
                    }
                }

                // Chain & AssumeUtreexo stats
                Section("Chain State") {
                    LabeledContent("Validated Block", value: "\(nodeManager.status.blockHeight)")
                    LabeledContent("Best Header", value: "\(nodeManager.status.headerHeight)")
                    if nodeManager.status.assumeUtreexoHeight > 0 {
                        LabeledContent("AssumeUtreexo Point", value: "\(nodeManager.status.assumeUtreexoHeight)")
                    }
                    if !nodeManager.status.blockHash.isEmpty {
                        LabeledContent("Tip Hash") {
                            Text(BitcoinFormatters.shortHash(nodeManager.status.blockHash))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                    LabeledContent("Mempool Txs", value: "\(nodeManager.status.mempoolCount)")
                }

                // Utreexo accumulator
                Section("Utreexo Accumulator") {
                    LabeledContent("Accumulator Leaves", value: "\(nodeManager.status.numLeaves)")
                    DisclosureGroup("Forest Roots (\(nodeManager.status.roots.count))", isExpanded: $showRoots) {
                        if nodeManager.status.roots.isEmpty {
                            Text("Waiting for Utreexo state initialization...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(nodeManager.status.roots.enumerated()), id: \.offset) { idx, root in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Root #\(idx)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(root)
                                        .font(.caption2.monospaced())
                                        .textSelection(.enabled)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }

                // Local Electrum server
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Loopback Endpoint")
                                .font(.subheadline)
                            Text(nodeManager.status.electrumAddr.isEmpty ? "Not listening" : nodeManager.status.electrumAddr)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !nodeManager.status.electrumAddr.isEmpty {
                            Button(copiedElectrum ? "Copied" : "Copy") {
                                UIPasteboard.general.string = nodeManager.status.electrumAddr
                                copiedElectrum = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    copiedElectrum = false
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                    }
                } header: {
                    Text("Personal Electrum Server")
                } footer: {
                    Text("Backed by your watch-only Utreexo proofs. Used by this built-in BDK wallet and reachable on localhost while the app is active.")
                }

                // Network & Resources
                Section("Network & Resources") {
                    LabeledContent("Connected Peers", value: "\(nodeManager.status.peerCount) (\(nodeManager.status.utreexoPeerCount) Utreexo)")
                    LabeledContent("Downloaded", value: BitcoinFormatters.bytes(nodeManager.status.bytesReceived))
                    LabeledContent("Uploaded", value: BitcoinFormatters.bytes(nodeManager.status.bytesSent))
                    LabeledContent("Go Heap In-Use", value: BitcoinFormatters.bytes(nodeManager.status.heapInUseBytes))
                }

                // Connected Peers list
                if !nodeManager.peers.isEmpty {
                    Section("Connected Peers (\(nodeManager.peers.count))") {
                        ForEach(nodeManager.peers) { peer in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(peer.addr)
                                        .font(.caption.monospaced().weight(.semibold))
                                    Spacer()
                                    if peer.utreexo {
                                        Text("UTREEXO")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.18), in: Capsule())
                                            .foregroundStyle(.orange)
                                    }
                                }
                                HStack {
                                    Text(peer.userAgent)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("Height \(peer.lastBlock)")
                                        .monospacedDigit()
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Utreexo Node")
            .refreshable {
                nodeManager.refreshNow()
            }
        }
    }

    private var statusDotColor: Color {
        if !nodeManager.status.running { return .gray }
        if nodeManager.status.synced { return .green }
        return .orange
    }
}
