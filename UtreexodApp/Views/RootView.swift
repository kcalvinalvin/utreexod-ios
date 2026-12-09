import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var walletManager: WalletManager

    var body: some View {
        Group {
            if coordinator.isBootstrapping {
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("Starting Utreexod...")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            } else if coordinator.needsOnboarding {
                OnboardingView()
            } else {
                MainTabView()
                    .alert("Back Up Your Recovery Phrase", isPresented: Binding(
                        get: { coordinator.pendingBackupMnemonic != nil },
                        set: { if !$0 { coordinator.pendingBackupMnemonic = nil } }
                    )) {
                        Button("Copy Phrase") {
                            if let phrase = coordinator.pendingBackupMnemonic {
                                UIPasteboard.general.string = phrase
                            }
                            coordinator.pendingBackupMnemonic = nil
                        }
                        Button("I Wrote It Down", role: .cancel) {
                            coordinator.pendingBackupMnemonic = nil
                        }
                    } message: {
                        Text((coordinator.pendingBackupMnemonic ?? "") + "\n\nWrite these 12 words down and store them safely offline. You can view them again anytime in Settings.")
                    }
            }
        }
    }
}

private struct MainTabView: View {
    var body: some View {
        TabView {
            WalletView()
                .tabItem {
                    Label("Wallet", systemImage: "bitcoinsign.circle.fill")
                }

            NodeView()
                .tabItem {
                    Label("Node", systemImage: "cpu.fill")
                }

            LogsView()
                .tabItem {
                    Label("Logs", systemImage: "terminal.fill")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
    }
}
