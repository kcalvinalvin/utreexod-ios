# Deploying Utreexod iOS to TestFlight (No Mac Required)

This repository ships a GitHub Actions workflow ([`.github/workflows/testflight.yml`](../.github/workflows/testflight.yml)) that runs on GitHub's `macos-15` runner to compile `Utreexod.xcframework`, build and sign the iOS app, and upload directly to **TestFlight**.

## Prerequisites
- An active **Apple Developer Program** membership ($99/year).
- Everything below is done in a web browser + Linux terminal — no local Mac needed.

---

## 1. One-Time Apple Portal Setup (in your browser)

### A. Register your Bundle ID
1. Open [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list) and click **+**.
2. Choose **App IDs** → **App**.
3. Enter Description: `Utreexod` and an Explicit Bundle ID (e.g. `org.utreexo.wallet` or your own reverse-domain ID like `info.kcalvinalvin.utreexod`).
4. Click **Continue** → **Register**.

### B. Create the App in App Store Connect
1. Open [App Store Connect → Apps](https://appstoreconnect.apple.com/apps) and click **+ → New App**.
2. Select **iOS**, pick the Bundle ID you just registered, give it a name (e.g. `Utreexod Wallet`) and SKU, and click **Create**.

### C. Create an App Store Connect API Key (`.p8`)
1. Open [App Store Connect → Users and Access → Integrations → App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api).
2. Click **+** (Generate API Key), name it `GitHub Actions TestFlight`, and grant **Admin** (or **App Manager** + Cloud Managed Distribution).
3. Download `AuthKey_XXXXXXXXXX.p8` (Apple lets you download it only once!).
4. Note down:
   - **Key ID** (10 characters, e.g. `2X94YYY9YK`)
   - **Issuer ID** (UUID at top of the API page)
   - **Team ID** (10 characters from [developer.apple.com/account](https://developer.apple.com/account) → Membership details)

---

## 2. Choose Your Signing Setup

### Option A (Recommended — Zero Certificate Churn Forever): `.p12` + Provisioning Profile on Linux
Because GitHub runners are ephemeral, generating a single persistent Apple Distribution certificate on Linux avoids Apple's 3-certificate cap.

1. Generate a CSR on Linux (outside the git repo or in a gitignored folder):
   ```bash
   ./scripts/make-apple-cert-p12.sh csr ~/apple-signing
   ```
2. Upload `~/apple-signing/apple_dist.csr` at [Apple Developer → Certificates → +](https://developer.apple.com/account/resources/certificates/add) choosing **Apple Distribution**, and download `distribution.cer`.
3. Package it into a macOS-compatible `.p12` + base64 file:
   ```bash
   ./scripts/make-apple-cert-p12.sh p12 ~/apple-signing ~/Downloads/distribution.cer
   ```
4. Create an **App Store Connect** provisioning profile at [Apple Developer → Profiles → +](https://developer.apple.com/account/resources/profiles/add):
   - Select **App Store Connect** → your App ID → the Apple Distribution certificate you just created.
   - Download `Utreexod_AppStore.mobileprovision` and base64-encode it:
     ```bash
     base64 -w 0 ~/Downloads/Utreexod_AppStore.mobileprovision
     ```

### Option B (Quickest Start): API Key Only (Xcode Cloud Signing)
Skip Option A and add only the 4 App Store Connect secrets below. The workflow automatically falls back to Xcode Cloud Signing (`-allowProvisioningUpdates`). Note that each ephemeral runner run may create a new "Created via API" certificate in your Apple Developer portal (Apple caps these at 3, after which you either revoke old ones in the portal or switch to Option A).

---

## 3. Add GitHub Repository Secrets & Variables

In your `utreexod-ios` GitHub repo → **Settings → Secrets and variables → Actions**:

### Required Secrets (both Option A and Option B)
| Secret | Value |
|---|---|
| `APP_STORE_CONNECT_API_KEY_P8` | Contents of `AuthKey_XXXXXXXXXX.p8` (raw PEM text or base64) |
| `APP_STORE_CONNECT_API_KEY_ID` | 10-character Key ID |
| `APP_STORE_CONNECT_API_ISSUER_ID` | Issuer UUID |
| `APPLE_TEAM_ID` | 10-character Apple Team ID |

### Additional Secrets (for Option A — Recommended)
| Secret | Value |
|---|---|
| `IOS_DIST_CERT_P12_BASE64` | Contents of `~/apple-signing/distribution.p12.base64` |
| `IOS_DIST_CERT_PASSWORD` | Password you chose when creating `distribution.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | Base64-encoded `.mobileprovision` file |

### Optional Repository Variable
| Variable | Value |
|---|---|
| `APP_BUNDLE_ID` | Your registered Bundle ID (if different from `org.utreexo.wallet`) |

---

## 4. Trigger the TestFlight Upload

1. Push your `ios-mobile-library` branch from `utreexod` to GitHub (e.g. `kcalvinalvin/utreexod`).
2. Push this `utreexod-ios` repo to GitHub.
3. Open **Actions → Deploy to TestFlight → Run workflow**.
4. In ~10–15 minutes, the build appears in **App Store Connect → TestFlight** (export compliance is already declared via `ITSAppUsesNonExemptEncryption = false` in `Info.plist`).
5. Add yourself (and any testers) under **Internal Testing** (instant, no Apple Beta Review required!) or **External Testing** (public invite link after a quick Beta App Review), then install on your iPhone via the **TestFlight** app!
