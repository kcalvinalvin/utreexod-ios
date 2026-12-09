import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var nodeManager: NodeManager
    @EnvironmentObject private var walletManager: WalletManager

    @State private var showSeedSheet = false
    @State private var confirmResetChain = false
    @State private var confirmWipeWallet = false
    @State private var copiedXpub = false
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            Form {
                // Network selection
                Section {
                    Picker("Active Network", selection: Binding(
                        get: { coordinator.network },
                        set: { newNet in
                            Task { await coordinator.switchNetwork(to: newNet) }
                        }
                    )) {
                        ForEach(BitcoinNetwork.allCases) { net in
                            Text(net.displayName).tag(net)
                        }
                    }
                } header: {
                    Text("Network")
                } footer: {
                    Text("Each network keeps its own isolated Keychain seed, BDK wallet SQLite database, and pruned Utreexo blockchain state.")
                }

                // Node runtime preferences
                Section {
                    Toggle("Keep Screen Awake While Syncing", isOn: $nodeManager.keepScreenAwake)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Custom Utreexo Peer(s)")
                            .font(.subheadline)
                        TextField("host:port,host2:port (optional)", text: $coordinator.customPeers)
                            .font(.caption.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text("Node Settings")
                } footer: {
                    Text("iOS suspends background daemons shortly after leaving the app. Keeping the screen awake lets initial AssumeUtreexo catch-up finish uninterrupted; changes to custom peers apply on next node restart.")
                }

                // Wallet backup & xpub
                Section("Wallet Security & Keys") {
                    Button {
                        showSeedSheet = true
                    } label: {
                        Label("View 12-Word Recovery Phrase", systemImage: "key.fill")
                    }

                    if !walletManager.accountXpub.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Account xpub (\(coordinator.network.bip84AccountPath))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(copiedXpub ? "Copied" : "Copy") {
                                    UIPasteboard.general.string = walletManager.accountXpub
                                    copiedXpub = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        copiedXpub = false
                                    }
                                }
                                .font(.caption)
                            }
                            Text(walletManager.accountXpub)
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Maintenance / Danger Zone
                Section("Maintenance") {
                    Button {
                        nodeManager.handleMemoryWarning()
                        statusBanner = "Requested Go runtime to return unused heap memory."
                    } label: {
                        Label("Release Unused Go Memory", systemImage: "memorychip")
                    }

                    Button(role: .destructive) {
                        confirmResetChain = true
                    } label: {
                        Label("Reset Blockchain Data (\(coordinator.network.displayName))", systemImage: "arrow.counterclockwise")
                    }

                    Button(role: .destructive) {
                        confirmWipeWallet = true
                    } label: {
                        Label("Wipe Wallet From Device", systemImage: "trash")
                    }
                }

                if let statusBanner {
                    Section {
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("About") {
                    LabeledContent("App Version", value: appVersionString)
                    LabeledContent("Embedded utreexod", value: nodeManager.utreexodVersion)
                    LabeledContent("Wallet Engine", value: "bdk-swift 3.2.0 (BIP84)")
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showSeedSheet) {
                SeedBackupSheet(
                    mnemonic: walletManager.savedMnemonic(for: coordinator.network) ?? "",
                    network: coordinator.network
                )
            }
            .confirmationDialog(
                "Reset \(coordinator.network.displayName) blockchain data?",
                isPresented: $confirmResetChain,
                titleVisibility: .visible
            ) {
                Button("Reset & Resync From AssumeUtreexo", role: .destructive) {
                    Task {
                        do {
                            try await nodeManager.resetBlockchainData(for: coordinator.network)
                            await coordinator.startNodeAndSync()
                            statusBanner = "Blockchain data cleared; resyncing from AssumeUtreexo."
                        } catch {
                            statusBanner = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text("Your wallet recovery phrase in Keychain is kept safe. Only pruned block files and chainstate for \(coordinator.network.displayName) will be deleted.")
            }
            .confirmationDialog(
                "Wipe \(coordinator.network.displayName) wallet from Keychain?",
                isPresented: $confirmWipeWallet,
                titleVisibility: .visible
            ) {
                Button("Wipe Wallet Permanently", role: .destructive) {
                    Task {
                        await coordinator.wipeWalletAndStop()
                    }
                }
            } message: {
                Text("Make sure you have backed up your 12-word recovery phrase first. Without it, funds cannot be recovered.")
            }
        }
    }

    private var appVersionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

private struct SeedBackupSheet: View {
    let mnemonic: String
    let network: BitcoinNetwork
    @Environment(\.dismiss) private var dismiss
    @State private var revealed = false
    @State private var copied = false

    private var words: [String] {
        mnemonic.split(separator: " ").map(String.init)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Recovery Phrase (\(network.displayName))")
                    .font(.headline)

                Text("Anyone with these words can spend your Bitcoin. Keep them offline and never share them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if revealed {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                            HStack {
                                Text("\(idx + 1).")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .trailing)
                                Text(word)
                                    .font(.body.monospaced().weight(.medium))
                                Spacer()
                            }
                            .padding(10)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    Button {
                        UIPasteboard.general.string = mnemonic
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    } label: {
                        Label(copied ? "Copied!" : "Copy Phrase", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        revealed = true
                    } label: {
                        Label("Tap to Reveal Recovery Phrase", systemImage: "eye.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
