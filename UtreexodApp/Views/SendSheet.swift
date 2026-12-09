import SwiftUI
import UIKit

struct SendSheet: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var nodeManager: NodeManager
    @EnvironmentObject private var walletManager: WalletManager
    @Environment(\.dismiss) private var dismiss

    @State private var recipientAddress = ""
    @State private var amountSatText = ""
    @State private var sendMax = false
    @State private var feeRateSatPerVb: Double = 2
    @State private var preview: SendPreview?
    @State private var broadcastTxID: String?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let txid = broadcastTxID {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(.green)
                            Text("Transaction Broadcast!")
                                .font(.headline)
                            Text("Proved against Utreexo accumulator and relayed via your embedded node.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Text(txid)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .padding(8)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                            Button("Copy TXID") {
                                UIPasteboard.general.string = txid
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                } else {
                    Section("Recipient") {
                        HStack {
                            TextField("bc1q... / tb1q...", text: $recipientAddress)
                                .font(.footnote.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Paste") {
                                if let pasted = UIPasteboard.general.string {
                                    recipientAddress = cleanBitcoinURI(pasted)
                                }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }

                    Section {
                        Toggle("Send Max (Drain Wallet)", isOn: $sendMax)
                            .onChange(of: sendMax) { _ in preview = nil }

                        if !sendMax {
                            HStack {
                                TextField("Amount in sats", text: $amountSatText)
                                    .keyboardType(.numberPad)
                                    .onChange(of: amountSatText) { _ in preview = nil }
                                Text("sats")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("Amount")
                    } footer: {
                        Text("Available: \(BitcoinFormatters.sats(walletManager.balance.total))")
                    }

                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Fee Rate")
                                Spacer()
                                Text("\(Int(feeRateSatPerVb)) sat/vB")
                                    .font(.body.monospacedDigit().weight(.semibold))
                            }
                            Slider(value: $feeRateSatPerVb, in: 1...100, step: 1)
                                .tint(.orange)
                                .onChange(of: feeRateSatPerVb) { _ in preview = nil }

                            HStack(spacing: 8) {
                                feePresetButton(title: "1 sat/vB", rate: 1)
                                feePresetButton(title: "2 sat/vB", rate: 2)
                                feePresetButton(title: "5 sat/vB", rate: 5)
                                if nodeManager.status.feeRateSatPerVB >= 1 {
                                    let est = max(1, Int(nodeManager.status.feeRateSatPerVB.rounded()))
                                    feePresetButton(title: "Node (\(est))", rate: Double(est))
                                }
                            }
                        }
                    } header: {
                        Text("Network Fee")
                    }

                    if let preview {
                        Section("Transaction Review") {
                            LabeledContent("Sending", value: BitcoinFormatters.sats(preview.amountSat))
                            LabeledContent("Mining Fee", value: BitcoinFormatters.sats(preview.feeSat))
                            LabeledContent("Virtual Size", value: "\(preview.vsize) vB")
                            LabeledContent("Total", value: BitcoinFormatters.sats(preview.amountSat + preview.feeSat))
                        }
                    }

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        if preview == nil {
                            Button {
                                buildPreview()
                            } label: {
                                HStack {
                                    if isWorking { ProgressView() }
                                    Text("Review Transaction")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .disabled(isWorking || recipientAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        } else {
                            Button {
                                signAndSend()
                            } label: {
                                HStack {
                                    if isWorking { ProgressView().tint(.white) }
                                    Text("Sign & Broadcast via Utreexod")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .disabled(isWorking)
                        }
                    }
                }
            }
            .navigationTitle("Send Bitcoin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(broadcastTxID == nil ? "Cancel" : "Done") { dismiss() }
                }
            }
            .onAppear {
                if nodeManager.status.feeRateSatPerVB >= 1 {
                    feeRateSatPerVb = min(100, max(1, nodeManager.status.feeRateSatPerVB.rounded()))
                }
            }
        }
    }

    private func feePresetButton(title: String, rate: Double) -> some View {
        Button(title) {
            feeRateSatPerVb = rate
            preview = nil
        }
        .font(.caption)
        .buttonStyle(.bordered)
    }

    private func cleanBitcoinURI(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("bitcoin:") {
            s = String(s.dropFirst("bitcoin:".count))
        }
        if let q = s.firstIndex(of: "?") {
            s = String(s[..<q])
        }
        return s
    }

    private func buildPreview() {
        isWorking = true
        errorMessage = nil
        let parsedAmount = UInt64(amountSatText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        Task {
            do {
                preview = try await walletManager.buildSendPreview(
                    recipient: recipientAddress,
                    amountSat: parsedAmount,
                    feeRateSatPerVb: UInt64(feeRateSatPerVb),
                    drain: sendMax
                )
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func signAndSend() {
        isWorking = true
        errorMessage = nil
        let parsedAmount = UInt64(amountSatText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let electrumAddr = nodeManager.electrumAddr
        Task {
            do {
                broadcastTxID = try await walletManager.signAndBroadcast(
                    recipient: recipientAddress,
                    amountSat: parsedAmount,
                    feeRateSatPerVb: UInt64(feeRateSatPerVb),
                    drain: sendMax,
                    electrumAddr: electrumAddr
                )
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}
