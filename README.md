# Utreexod iOS

A native SwiftUI Bitcoin full node and wallet for iOS powered by an embedded **utreexod** Utreexo Compact State Node (CSN) with **AssumeUtreexo** fast sync and **Bitcoin Dev Kit (`bdk-swift` 3.2.0)**.

## Architecture

```text
┌────────────────────────────────────────────────────────────────┐
│                  SwiftUI iOS App (Utreexod)                    │
│                                                                │
│  ┌──────────────────────────┐    ┌──────────────────────────┐  │
│  │  bdk-swift 3.2.0 Wallet  │    │  iOS Keychain            │  │
│  │  - BIP84 Native SegWit   │◄───│  - 12/24-word mnemonic   │  │
│  │  - SQLite Persister      │    │  - Never leaves Swift    │  │
│  │  - PSBT signing          │    └──────────────────────────┘  │
│  └────────────┬─────────────┘                                  │
│               │ Electrum JSON-RPC 2.0                          │
│               │ tcp://127.0.0.1:50001                          │
│               ▼                                                │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │       Utreexod.xcframework (Go via gomobile bind)        │  │
│  │  - Utreexo CSN + AssumeUtreexo (no full UTXO set)        │  │
│  │  - Pruned block storage (550 MiB target)                 │  │
│  │  - WatchOnlyWallet (tracks BIP84 xpub + Utreexo proofs)  │  │
│  │  - Personal Electrum server (proves outgoing txs)        │  │
│  └──────────────────────────┬───────────────────────────────┘  │
└─────────────────────────────┼──────────────────────────────────┘
                              │ Bitcoin P2P (Utreexo peers)
                              ▼
                     Bitcoin P2P Network
```

### Key Properties
- **Fast sync on mobile**: Starts from `utreexod`'s hardcoded AssumeUtreexo snapshot (Mainnet, Signet, or Testnet3), downloading headers and validating only post-checkpoint blocks and Utreexo proofs.
- **Trustless spending from a CSN**: Your BIP39 private keys stay in the iOS Keychain (used only by `bdk-swift`). Only the depth-3 BIP84 account `xpub`/`tpub` is registered with `utreexod`'s `WatchOnlyWallet`, which maintains live Utreexo inclusion proofs for your UTXOs and proves outgoing transactions before relaying them to peers.
- **Mobile-safe defaults**: 384 MiB `GOMEMLIMIT`, `GOGC=25`, 550 MiB block pruning, max 8 peers, iCloud backup exclusion on blockchain data, graceful flush on backgrounding, and `BGProcessingTask` catch-up while charging.

## Deploying to TestFlight (No Mac Required)

See [`docs/TESTFLIGHT.md`](docs/TESTFLIGHT.md) for the complete browser + GitHub Actions TestFlight setup (supports both persistent `.p12` signing generated on Linux via `scripts/make-apple-cert-p12.sh` and `.p8`-only Xcode Cloud Signing via `.github/workflows/testflight.yml`).

## Building Unsigned IPA via GitHub Actions

1. Push the `ios-mobile-library` branch from `utreexod` to your fork (e.g., `kcalvinalvin/utreexod`).
2. Push this `utreexod-ios` repo to GitHub.
3. Run **Build Utreexod iOS** (`.github/workflows/build-ios.yml`) for an unsigned `.ipa`, or **Deploy to TestFlight** (`.github/workflows/testflight.yml`) to sign and upload directly to TestFlight.

## Local Build (if you have a Mac with Xcode)

```bash
brew install xcodegen
./scripts/build-xcframework.sh /path/to/utreexod-mobile
xcodegen generate
open UtreexodWallet.xcodeproj
```

## Notes on AssumeUtreexo & Restoring Older Wallets
Because AssumeUtreexo CSN starts validating full blocks from the AssumeUtreexo checkpoint height, a freshly restored wallet automatically sees transactions confirmed **after** the checkpoint height. For newly created mobile wallets (or wallets receiving funds after setup), every output and Utreexo proof is tracked automatically.
