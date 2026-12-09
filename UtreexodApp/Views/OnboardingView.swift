import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    @State private var selectedNetwork: BitcoinNetwork = .signet
    @State private var showRestoreSheet = false
    @State private var mnemonicInput = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Image(systemName: "cube.transparent.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.orange)
                            .padding(.top, 24)

                        Text("Utreexod Mobile")
                            .font(.largeTitle.bold())

                        Text("Run a full-validating Bitcoin Utreexo node on your iPhone with fast AssumeUtreexo sync and a built-in BDK wallet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Bitcoin Network")
                            .font(.headline)

                        ForEach(BitcoinNetwork.allCases) { net in
                            Button {
                                selectedNetwork = net
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(net.displayName)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(net.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: selectedNetwork == net ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selectedNetwork == net ? .orange : .secondary)
                                        .font(.title3)
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color(.secondarySystemGroupedBackground))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(selectedNetwork == net ? Color.orange : Color.clear, lineWidth: 1.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(spacing: 12) {
                        Button {
                            createNewWallet()
                        } label: {
                            HStack {
                                if isWorking {
                                    ProgressView().tint(.white)
                                }
                                Text("Create New Wallet & Start Node")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(isWorking)

                        Button {
                            showRestoreSheet = true
                        } label: {
                            Text("Restore Existing 12/24-Word Wallet")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isWorking)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Label("Keys stay in iOS Keychain (never shared with Go)", systemImage: "lock.shield")
                        Label("AssumeUtreexo skips historical IBD storage", systemImage: "bolt.fill")
                        Label("Local Electrum server on 127.0.0.1:50001", systemImage: "network")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                selectedNetwork = coordinator.network
            }
            .sheet(isPresented: $showRestoreSheet) {
                NavigationStack {
                    Form {
                        Section {
                            TextEditor(text: $mnemonicInput)
                                .frame(minHeight: 120)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } header: {
                            Text("Recovery Phrase (\(selectedNetwork.displayName))")
                        } footer: {
                            Text("Enter 12 or 24 BIP39 words separated by spaces. Note: AssumeUtreexo CSN tracks outputs received after the AssumeUtreexo checkpoint height.")
                        }

                        if let errorMessage {
                            Section {
                                Text(errorMessage).foregroundStyle(.red)
                            }
                        }
                    }
                    .navigationTitle("Restore Wallet")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showRestoreSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Restore") { restoreWallet() }
                                .disabled(isWorking || mnemonicInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }
    }

    private func createNewWallet() {
        isWorking = true
        errorMessage = nil
        Task {
            do {
                _ = try await coordinator.createWallet(on: selectedNetwork)
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func restoreWallet() {
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await coordinator.restoreWallet(mnemonic: mnemonicInput, on: selectedNetwork)
                showRestoreSheet = false
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}
