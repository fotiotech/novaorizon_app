# Native content links (deep links)

The customer app opens storefront content links natively. The API runs on
**Railway**, the storefront/admin on **Vercel** — no Docker/ECS anywhere.

## The short version

1. **Custom scheme — `novaorizon://...`** — works today, no setup. Only links
   that explicitly use this scheme open the app.
2. **HTTPS links — `https://novaorizon.com/products/...`** (App Links /
   Universal Links) — normal website links open the app instead of the browser.
   The phone proves ownership of the domain by downloading two public files
   from the Vercel-hosted storefront:

| Platform | File served at | Contains |
|---|---|---|
| Android | `https://novaorizon.com/.well-known/assetlinks.json` | app package id + SHA‑256 of the Android **signing certificate** |
| iOS | `https://novaorizon.com/.well-known/apple-app-site-association` | Apple **Team ID** + bundle id |

That is everything “finish HTTPS deep links” means. The app code, routes and
server resolver are already done.

## Current status (this workspace)

- ✅ Release signing key created: `app/android/app/release-keystore.jks` +
  `app/android/key.properties` (both gitignored — **back them up**; the
  passwords live in `key.properties`).
- ✅ Android verification file generated from that key:
  `client/public/.well-known/assetlinks.json`
  (SHA‑256 `C2:0B:1E:9F:DF:11:13:07:A8:23:20:8D:CD:6E:87:9E:CF:DB:AE:7F:BF:4D:5D:1A:0E:2F:BE:6F:5A:9A:A2:E4`).
- ⏳ Remaining: deploy the client on Vercel, and add the Apple Team ID to
  generate `apple-app-site-association` (iOS Universal Links).

> If you enable **Play App Signing** (recommended), Google re-signs the app:
> add the *app signing key* SHA‑256 from Play Console → Setup → App integrity
> to the same `assetlinks.json` later. Multiple fingerprints are allowed.

## Where the two values come from

### Android SHA‑256 — yes, from the command line (after the keystore exists)

The fingerprint belongs to the **release signing keystore**. The project had no
release keystore, so release builds were temporarily signed with the debug key.
Create the release key once:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/create-android-signing.ps1
```

It creates `app/android/app/release-keystore.jks` + `app/android/key.properties`
(both gitignored), configures the release build, and prints the SHA‑256.
Back both files up — losing the keystore means you cannot update the app on
Google Play (enable Play App Signing as a safety net).

If the keystore already exists somewhere, read the fingerprint directly:

```powershell
keytool -list -v -keystore <path-to-release.jks> -alias <alias> | Select-String SHA256
```

### Apple Team ID — no, not from code/command line

The Team ID only exists in your **Apple Developer account**
(developer.apple.com → Account → Membership → Team ID), or in Xcode once you are
signed in (Signing & Capabilities → Team). It is not stored in this repo — the
iOS project currently has no `DEVELOPMENT_TEAM` and no Associated Domains
entitlement. You need a paid Apple Developer account to create it.

## Generate and deploy the files

Once you have one or both values, generate the files (partial generation is
supported):

```powershell
# Android only (works as soon as the keystore exists)
node scripts/generate-deep-link-files.mjs --android-sha256 "AA:BB:...:FF"

# Full setup
node scripts/generate-deep-link-files.mjs `
  --android-sha256 "AA:BB:...:FF" `
  --apple-team-id "A1B2C3D4E5"
```

The files land in `client/public/.well-known/`; `client/next.config.mjs` serves
the extensionless Apple file as `application/json` (required by Apple). Commit
and deploy the client on Vercel — Railway is not involved.

### iOS extra step

In Xcode → Runner target → Signing & Capabilities, add **Associated Domains**:

```
applinks:novaorizon.com
applinks:www.novaorizon.com
```

## Verify

```powershell
# Android: files fetched + filters approved (after deploy)
adb shell pm get-app-links com.novaorizon.novaorizon

# Android: a normal website link should open the app
adb shell am start -a android.intent.action.VIEW -d "https://novaorizon.com/products/<slug>/<id>"

# Custom scheme (works without the files)
adb shell am start -a android.intent.action.VIEW -d "novaorizon://products/<slug>/<id>"
```

If the HTTPS link opens the browser on Android: confirm the JSON is reachable,
the fingerprint matches the cert that signed the installed build, and force a
retry with `adb shell pm verify-app-links --re-verify com.novaorizon.novaorizon`.

## What is already implemented

- App: `app/lib/services/deep_links.dart`, `app/lib/navigation/content_navigator.dart`
  (resolver + offline fallback), Android intent filters, iOS `novaorizon` scheme.
- Server: canonical parser (`server/utils/content-links.ts`) + resolver endpoint.
- Web: `/brands`, `/promotions/[id]`, `/pages/[slug]`, legacy `/brandStore` redirect.
- Account links: `/reset-password?token=…` and `/verify?token=…` open native screens.

## Supported routes

```
/products/<slug>/<id>
/category/<slug>/<id>
/collections/<slug>/<id>
/brands/<slug>/<id>
/promotions/<id>            (or /promotions/<name-slug>)
/pages/<slug>
/stores/<slug>
/reset-password?token=<token>
/verify?token=<token>
```

Legacy links keep working: `/collections/<id>`, `/brands/<id>`,
`/brandStore?brandId=<id>`, `/pages/<slug>/<id>`.
