# Native content links (deep links)

The customer app opens storefront content links natively. Deployment today:
the API runs on **Railway**, the storefront/admin on **Vercel** — no Docker,
ECS or ECR involved.

## The short version

There are two different kinds of links:

1. **Custom scheme — `novaorizon://...`** (works today, no setup).
   Only links that explicitly use this scheme open the app. Normal website
   links do not.

2. **HTTPS links — `https://novaorizon.com/products/...`** (App Links /
   Universal Links).
   These are what customers share from the website, WhatsApp, email, etc.
   For the phone to open the app instead of the browser, the app must *prove*
   it owns the domain. It does that by reading two small public files from the
   website:

   | Platform | File on the website | What it contains |
   |---|---|---|
   | Android | `https://novaorizon.com/.well-known/assetlinks.json` | app package id + SHA-256 fingerprint of the Android **signing certificate** |
   | iOS | `https://novaorizon.com/.well-known/apple-app-site-association` | Apple **Team ID** + iOS bundle id |

   That is the entire “finish HTTPS deep links” task — it is **release setup,
   not app code**. The app code and the web routes are already done.

## Why it is not finished yet

The verification files must contain real values that only release setup can
produce:

- **Android**: the SHA-256 of the *release* signing keystore (not the debug
  keystore).
- **iOS**: your Apple Developer Team ID, and the **Associated Domains**
  capability enabled for the app id in Xcode.

So the remaining steps need the release signing key and the Apple Developer
account. Once you have them, it is one command + a Vercel deploy.

## Generate the files

```powershell
# Android fingerprint (run where the release keystore is)
keytool -list -v -keystore release.keystore -alias <alias> | Select-String SHA256

# Generate both files (Vercel will serve them from client/public)
node scripts/generate-deep-link-files.mjs `
  --android-sha256 "AA:BB:CC:...:FF" `
  --apple-team-id "A1B2C3D4E5"
```

This writes:

- `client/public/.well-known/assetlinks.json`
- `client/public/.well-known/apple-app-site-association`

Commit them and deploy the client to Vercel. `client/next.config.mjs` already
serves the extensionless Apple file as `application/json`, which Apple requires.
The server on Railway is not involved.

### iOS extra step

In Xcode → Runner target → Signing & Capabilities, add **Associated Domains**
and include:

```
applinks:novaorizon.com
applinks:www.novaorizon.com
```

The custom `novaorizon://` scheme is already registered in
`ios/Runner/Info.plist`.

## Verify

```powershell
# Android: files fetched + filters approved (after deploy)
adb shell pm get-app-links com.novaorizon.novaorizon

# Android: open a normal website link on the device — it should open the app
adb shell am start -a android.intent.action.VIEW -d "https://novaorizon.com/products/<slug>/<id>"

# Custom scheme (works without any of the above)
adb shell am start -a android.intent.action.VIEW -d "novaorizon://products/<slug>/<id>"
```

If the HTTPS link still opens the browser on Android, check:

1. `assetlinks.json` is reachable at the exact URL (200, JSON).
2. The fingerprint belongs to the cert that signed the *installed* build.
3. The installed build was installed after the site was deployed (Android
   re-verifies periodically; `adb shell pm verify-app-links --re-verify com.novaorizon.novaorizon`
   forces a retry).

## What is already implemented

- **App resolver**: `app/lib/navigation/content_navigator.dart` resolves links
  through `GET /api/catalog/resolve-link` and opens native screens; it also has
  an offline fallback for id-based links.
- **App listener**: `app/lib/services/deep_links.dart` handles cold-start and
  running-app links (custom scheme + https).
- **Android**: intent filters for `novaorizon://` and App Links for
  `/products`, `/category`, `/collections`, `/brands`, `/promotions`, `/pages`,
  `/stores` on `novaorizon.com`/`www.novaorizon.com`.
- **iOS**: `novaorizon` URL scheme registered.
- **Server**: canonical link parser (`server/utils/content-links.ts`) + resolver.
- **Web**: `/brands`, `/promotions/[id]`, `/pages/[slug]` render every content
  type the storefront can emit; legacy `/brandStore?brandId=` redirects to
  `/brands/<id>`.

## Supported content routes

```
/products/<slug>/<id>
/category/<slug>/<id>
/collections/<slug>/<id>
/brands/<slug>/<id>
/promotions/<id>            (or /promotions/<name-slug>)
/pages/<slug>
/stores/<slug>
```

Account links also open natively (from password-reset / verify emails):

```
/reset-password?token=<token>
/verify?token=<token>
```

Legacy links keep working: `/collections/<id>`, `/brands/<id>`,
`/brandStore?brandId=<id>`, `/pages/<slug>/<id>`.
