# swiftly_companion

Ecole 42 Advanced Curriculum project by mturgeon.

A Flutter app (Android) that searches 42 users and shows their profile through the [42 API v2](https://api.intra.42.fr/apidoc). A stateless Cloudflare Worker (TypeScript) handles OAuth2 so the client secret never ships in the app.

## Features

- **Login** with 42 OAuth2. Tokens are kept in Android Keystore (`flutter_secure_storage`).
- **Search** (first view): type a login, open its profile. An unknown login shows "No 42 user with the login …".
- **Profile** (second view), from one call to `GET /v2/users/:login`:
  - picture, name, login, primary campus
  - cursus picker (defaults to 42cursus), level and percentage
  - email, phone, wallet, evaluation points, location
  - skills with level and percentage
  - graded projects (passed and failed), filter All / Passed / Failed
- **Top banner** on every screen: own login (opens own profile) and logout. Back arrow returns to search.
- **Layout:** one column under 720 px, two columns from 720 px (tablet, landscape), max 1100 px wide. Long text is ellipsized.
- **Tokens:** one access token is reused for all requests and renewed 60 s before expiry (bonus).

## Requirements

- Flutter SDK (Dart `^3.13`), Android SDK and an emulator (tested on Pixel 9 Pro XL)
- Node.js and a Cloudflare account (only to deploy your own Worker)
- A 42 API application with redirect URI `https://<worker>.workers.dev/callback`, scope `public`

## Build and run

The app uses the deployed Worker set in `swiftly/lib/config.dart`, so step 2 is only needed for your own Worker.

**1. App**

```sh
cd swiftly
flutter pub get        # package update
flutter run            # with an emulator running
flutter test           # unit and widget tests
flutter analyze
```

**2. Worker (optional)**

```sh
cd backend
npm install
npx wrangler login
openssl rand -base64 32 | npx wrangler secret put COOKIE_KEY
openssl rand -base64 32 | npx wrangler secret put OTC_KEY
npx wrangler secret put CLIENT_SECRET          # 42 app secret
npm run deploy
npm run tail                                   # live logs
bash scripts/test-flow.sh                      # end-to-end check of /login, /token, /refresh
```

Set the plain variables `CLIENT_ID`, `REDIRECT_URI` and `APP_CALLBACK` (`swiftlycompanion42://callback`) in the Cloudflare dashboard. `keep_vars: true` in `wrangler.jsonc` keeps `deploy` from removing them. Run `npm run cf-typegen` after editing `wrangler.jsonc`. Then set `workerUrl` in `swiftly/lib/config.dart`.

**Secrets:** none are in the repository. `CLIENT_SECRET`, `COOKIE_KEY` and `OTC_KEY` exist only as Worker secrets. `.env*` and `.dev.vars*` are gitignored. Renew `CLIENT_SECRET` before the 42 app's `secret_valid_until`, or logins fail with `invalid_client`.

## Architecture

```
backend/src/index.ts     Worker: /login, /callback, /token, /refresh
backend/src/crypto.ts    HMAC cookie signing, AES-GCM, SHA-256 helpers
swiftly/lib/
  auth/token_storage.dart   secure storage only
  auth/auth_service.dart    login, in-memory tokens, renewal, logout
  api/api_client.dart       request wrapper (screens only use this)
  models/user_profile.dart  JSON -> typed classes, parsed once
  screens/                  login, home (search), profile
  widgets/                  top banner, profile sections, error view
```

### OAuth flow

42 has no PKCE, so the app and the Worker emulate it. The Worker stores nothing.

```mermaid
sequenceDiagram
    participant App
    participant W as Worker
    participant 42 as 42 OAuth
    App->>App: verifier = random 32 B, challenge = b64url(SHA-256(verifier))
    App->>W: GET /login?challenge (in browser)
    W-->>42: 302 authorize?state, cookie {state, challenge, exp 10 min} + HMAC
    42-->>W: GET /callback?code&state (+ cookie)
    W->>W: check HMAC, expiry, state
    W->>42: POST /oauth/token (code, client_secret)
    W-->>App: 302 swiftlycompanion42://callback?otc=AES-GCM({tokens, challenge, exp 60 s})
    App->>W: POST /token {otc, verifier}
    W->>W: decrypt otc, check expiry and SHA-256(verifier) == challenge
    W-->>App: {access_token, refresh_token, expires_in}
    App->>W: POST /refresh {refresh_token} (on expiry)
    W-->>App: new tokens
```

- The cookie is signed, not encrypted: `state` and `challenge` are not secret. The `otc` carries tokens, so it is encrypted.
- An intercepted redirect is useless without the Worker key and the `verifier`. The `otc` is not single-use (no storage) but expires after 60 s.
- `SameSite=Lax`: the callback is a cross-site navigation from 42.
- Every Worker error redirects to `swiftlycompanion42://callback?error=<code>`, so the user never gets stuck in the browser.
- After login the app calls `api.intra.42.fr` directly with `Authorization: Bearer`.

### Tokens

- `expires_at = now + expires_in` on the phone clock. `expires_in` is not always 7200: a re-login returns the current token with its remaining lifetime.
- 42 rotates refresh tokens: the old one dies on use. The new one is saved after every refresh, and only one renewal runs at a time (concurrent callers await the same `Future`).
- A refused refresh token logs out and pops all screens back to login.

### Request wrapper (`ApiClient`)

1. `getValidToken()`, renewed if it expires within 60 s
2. 10 s timeout → `NetworkError`
3. `401` → renew and retry once, then `Unauthorized` (logout)
4. `429` → retry up to 2 times after `Retry-After` + 0–300 ms jitter (limit: 2 req/s, 1200/h)
5. `404` → `NotFound`, other codes → `ServerError`

Errors are sealed classes (`ApiError`, `AuthError`), so every `switch` handles all cases.

### Notes

- Profile pictures on `cdn.intra.42.fr` return 403 without the token. They are downloaded with `ApiClient.getBytes`, which only accepts `https://*.intra.42.fr` URLs.
- Levels are split in hundredths (`splitLevel`): `8.42` is stored as `8.4199…` and would otherwise show 41 %.
- Projects shown are graded (`validated?` set), not sub-projects (`parent_id` null), and belong to the selected cursus.
- Missing fields (picture, campus, cursus) produce placeholders, never a crash.
