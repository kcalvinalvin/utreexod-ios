import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct ReceiveSheet: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var walletManager: WalletManager
    @Environment(\.dismiss) private var dismiss

    @State private var copied = false

    private let ciContext = CIContext()
    private let qrFilter = CIFilter.qrCodeGenerator()

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("Native SegWit (BIP84) • \(coordinator.network.displayName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if let qrImage = generateQRCode(from: "bitcoin:\(walletManager.currentAddress)") {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                        .padding(16)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                }

                VStack(spacing: 8) {
                    Text("Address #\(walletManager.currentAddressIndex)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(walletManager.currentAddress)
                        .font(.footnote.monospaced())
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = walletManager.currentAddress
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    } label: {
                        Label(copied ? "Copied!" : "Copy Address", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(copied ? .green : .orange)

                    Button {
                        Task { await walletManager.revealNextAddress() }
                    } label: {
                        Label("New", systemImage: "plus")
                            .padding(.vertical, 10)
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("Receive Bitcoin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func generateQRCode(from string: String) -> UIImage? {
        qrFilter.message = Data(string.utf8)
        qrFilter.correctionLevel = "M"
        guard let outputImage = qrFilter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
