# Deploying Utreexod iOS to TestFlight (No Mac Required)

This repository ships [`.github/workflows/testflight.yml`](../.github/workflows/testflight.yml), which builds `Utreexod.xcframework`, archives the iOS app without minting an ephemeral Development certificate, and uses Apple Cloud Managed Signing (`xcodebuild -exportArchive`) to upload straight to **TestFlight**.

You can **reuse the exact same App Store Connect API key** (`.p8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`) across all of your apps (e.g., the same 4 secrets already used in `revue`).

---

## 1. Register the New App ID & App Store Connect Entry (2 minutes)

An App Store Connect API key is team-wide, so you do **not** need a new key. You only register this app's Bundle ID once:

1. **Bundle ID**: Open [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list) → **+** → **App IDs** → **App**:
   - Description: `Utreexod`
   - Explicit Bundle ID: `info.kcalvinalvin.utreexod`
   - Click **Continue** → **Register**.
2. **App Store Connect App**: Open [App Store Connect → Apps](https://appstoreconnect.apple.com/apps) → **+ → New App**:
   - Platforms: **iOS**
   - Name: `Utreexod` (or `Utreexod Wallet`)
   - Bundle ID: `info.kcalvinalvin.utreexod`
   - SKU: `utreexod-ios-001`
   - Click **Create**.

---

## 2. Add the Same 4 Secrets to GitHub

Open **Settings → Secrets and variables → Actions** on `utreexod-ios` and add the same 4 secrets you already have for `revue`:

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | Your 10-character Apple Team ID |
| `ASC_KEY_ID` | Your App Store Connect API Key ID |
| `ASC_ISSUER_ID` | Your App Store Connect Issuer UUID |
| `ASC_PRIVATE_KEY` | Contents of your existing `AuthKey_XXXX.p8` (raw PEM or base64) |

*(Optional: if you registered a different Bundle ID than `info.kcalvinalvin.utreexod`, set a Repository Variable `APP_BUNDLE_ID` to that Bundle ID.)*

---

## 3. Run the TestFlight Workflow

1. Open **Actions → Deploy to TestFlight → Run workflow** and click **Run workflow**.
2. Wait ~10–15 minutes for `macos-15` to build `Utreexod.xcframework`, archive, cloud-sign, and upload.
3. Open **App Store Connect → Utreexod → TestFlight → Internal Testing** → add your Apple ID to an internal group (instant, no Apple Beta Review required).
4. Open the **TestFlight** app on your iPhone and tap **Install**.
