# Step by step

## backend
- cloudflare worker will run as minimal backend to do the oauth exchange
- client id and oauth link are in env var in cloudflare
- client_secret is in cloudflare secrets
- Run npm run cf-typegen again whenever you change wrangler.jsonc
- npm run deploy and npm run tail for logs
## frontend

- api client that wraps requests around the http dart package

### state management

We want a clean and secure way to handle access and refresh tokens.

- `StatefulWidget` + `setState` (like react useState): local to one widget and its children (gone when widget leaves the screen), wrong for tokens (used for loading wheels and stuff)
- app wide in-memory state (close to react context/redux): in flutter, create one object that lives outside the widget tree and pass it to the screen that needs it. **Gone when the app is closed**, not what we want for tokens 
- persistent secure storage: (react doesn't have that, we'd store refresh tokens in the cookies of the browser or use localStorage). On mobile the OS provides an **encrypted vault**: `Keychain` on macOs, `Keystore` on android. Reach it through flutter_secure_storage package (async api)

For tokens, pattern is:
- use in memory state in which you load tokens from secure storage at startup, use copy for requests
- whenever these changes (login, refresh, logout), update the store and the memory

## OAuth flow (stateless)

42's OAuth endpoint has no PKCE support, so we mimic it between the app and our worker:
- the app makes a random `verifier` and sends only its SHA-256 hash (`challenge`) to `/login`
- the worker never puts the 42 tokens in plain text in the `swiftlycompanion42://` redirect. It sends an encrypted one-time code (`otc`) instead.
- the app trades `otc` + `verifier` for the tokens at `/token`. An app that intercepts the redirect can't decrypt the `otc` without the worker's key, and can't redeem it without the `verifier`.

The worker stores nothing (no KV, no Durable Objects), so no data can be stale:
- `state` + `challenge` travel in a **signed cookie** (HMAC). The worker can check the signature, and any change to the cookie breaks it.
- tokens + `challenge` travel inside the **`otc`, encrypted** with AES-GCM. Only the worker holds the key.

Worker secrets: `CLIENT_SECRET` (42), `COOKIE_KEY` (HMAC), `OTC_KEY` (AES-GCM).

```mermaid
sequenceDiagram
    autonumber
    participant App as Flutter app
    participant Br as Browser (flutter_web_auth_2)
    participant W as Cloudflare Worker (stateless)
    participant 42 as 42 OAuth server

    App->>App: verifier = random 32 bytes<br/>challenge = base64url(SHA-256(verifier))
    App->>Br: open W/login?challenge=...
    Br->>W: GET /login?challenge=...
    W->>W: state = random<br/>cookie = {state, challenge, exp: now+10min} + HMAC(COOKIE_KEY)
    W-->>Br: 302 to 42 /oauth/authorize?client_id&redirect_uri&scope=public&state&response_type=code<br/>Set-Cookie: oauth (HttpOnly, Secure, SameSite=Lax, Max-Age=600)
    Br->>42: GET /oauth/authorize
    42-->>Br: login + authorize page
    Br->>42: user authorizes
    42-->>Br: 302 to W/callback?code&state
    Br->>W: GET /callback?code&state (+ oauth cookie)
    W->>W: HMAC valid? not expired? state from URL == cookie state?
    alt any check fails
        W-->>Br: error page (possible CSRF / tampering)
    else all good
        W->>42: POST /oauth/token (form body: grant_type=authorization_code,<br/>client_id, client_secret, code, redirect_uri)
        42-->>W: { access_token, refresh_token, expires_in }
        W->>W: otc = AES-GCM(OTC_KEY, random IV,<br/>{tokens, challenge (from cookie), exp: now+60s})
        W-->>Br: 302 to swiftlycompanion42://callback?otc=...<br/>Set-Cookie: oauth (Max-Age=0, deleted)
        Br-->>App: flutter_web_auth_2 returns the callback URL
        App->>W: POST /token { otc, verifier }
        W->>W: decrypt otc (fails if tampered)<br/>not expired? base64url(SHA-256(verifier)) == challenge?
        alt any check fails
            W-->>App: 401
        else all good
            W-->>App: { access_token, refresh_token, expires_in }
            App->>App: TokenStorage (secure storage) + in-memory copy
        end
    end

    Note over App,42: later, when the access token expires (~2h)
    App->>W: POST /refresh { refresh_token }
    W->>42: POST /oauth/token (grant_type=refresh_token, client_id, client_secret, refresh_token)
    42-->>W: new { access_token, refresh_token }
    W-->>App: new tokens → update storage + memory
```

Notes:
- **Signed vs. encrypted:** the cookie is only *signed*. Anyone can read it, but nobody can change it, and that's enough because state and challenge aren't secret. The `otc` holds tokens, so it must be *encrypted* (AES-GCM also detects tampering).
- **Tradeoff:** with no storage, the `otc` isn't strictly single-use. It stays valid until it expires 60 seconds later. That's acceptable because only the app holding the `verifier` can redeem it.
- `SameSite=Lax`, not `Strict`: the callback comes from 42's site, and a `Strict` cookie would not be sent with it
- once the app has its tokens it calls `api.intra.42.fr` directly with `Authorization: Bearer <access_token>`

## Decisions (design review, 2026-12-20)

### Setup
- **Android only**, tested on the `Pixel_9_Pro_XL` emulator. `swiftly/android/` is committed; ios/macos/web/linux/windows stay ignored.
- **Worker:** `swiftly-companion` on `workers.dev`. Registered 42 callback: `https://swiftly-companion.maximeturgeon.workers.dev/callback`
- Plain TypeScript `fetch` handler (no framework), created with `npm create cloudflare` to replace the Node/dotenv stub. `wrangler` is a dev dependency of `backend/`.
- **Dev loop:** test only against the deployed Worker: `npx wrangler deploy`, then watch logs with `npx wrangler tail`. No `.dev.vars`, no `.env`.
- **Plain variables**, set in the Cloudflare dashboard: `CLIENT_ID`, `REDIRECT_URI`, `APP_CALLBACK`. `wrangler.jsonc` has `keep_vars: true` so `wrangler deploy` doesn't delete them. Their types are in `backend/src/env.d.ts`.
- **Secrets**, set in the dashboard (or `npx wrangler secret put`): `CLIENT_SECRET`, `COOKIE_KEY`, `OTC_KEY`
  - generate the keys with `openssl rand -base64 32 | npx wrangler secret put COOKIE_KEY` (same for `OTC_KEY`). Each is 32 random bytes and they must be different.
- **Scope:** `public` only (the 42 app is registered for that)
- Watch the 42 app's `secret_valid_until`: once the client secret expires, logins fail with `invalid_client`. Generate a new secret before then and `wrangler secret put` it.

### Login
- The app opens the login with `flutter_web_auth_2`; the callback scheme is `swiftlycompanion42://callback`
- Stateless flow as in the diagram above: signed cookie (state + challenge, 10 min), encrypted `otc` (tokens + challenge, 60 s), PKCE-like verifier
- Any Worker error sends the browser back to `swiftlycompanion42://callback?error=<code>` (deny at 42, state check failed, token exchange failed, `invalid_client`), so the user never gets stuck in the browser view
- After login the app calls `api.intra.42.fr` directly. The Worker is only used for login (and `/refresh` if it exists).

### First milestone: is there a refresh token?
- Build `/login` + `/callback` only, and log the **field names** of 42's token response (`Object.keys(json)`), never the values
- if it has a `refresh_token`, build `/refresh` as in the diagram
- if not, "renewing" = throw `Unauthorized`, which sends the user to the login screen (one tap, since the 42 browser session is kept). The wrapper never opens a browser by itself.

**Result (2026-12-20):** 42 does send a refresh token. The token response fields are `access_token`, `token_type`, `expires_in`, `refresh_token`, `scope`, `created_at`, `secret_valid_until`. So we build `/refresh`.

**Result of the end-to-end test (2026-12-20):**
- **42 rotates refresh tokens.** Each `/refresh` returns a new refresh token, and the old one is dead right away (`invalid_grant`). So the app must save the new refresh token after every refresh, and "one renewal at a time" is required: two renewals in parallel with the same token would make the second one fail and log the user out.
- **`expires_in` isn't always 7200.** Logging in again while a token is still valid returns that same token with its remaining lifetime (we saw `4232`). So `expires_at` always comes from `expires_in`, never from a fixed 2 h.

Known from the public mirror of the 42 docs (https://leeoocca.github.io/42apidocs/):
- access tokens expire after 2 h (`expires_in: 7200`)
- limits: 2 requests/s and 1200/hour per 42 app

### App structure
- `TokenStorage`: secure storage only
- `AuthService`: owns the in-memory tokens and `expires_at` and provides `Future<String> getValidToken()`. It is the only class that uses `TokenStorage`.
- `ApiClient`: HTTP only, gets its token from `AuthService`. Screens only use `ApiClient`.
- `expires_at = DateTime.now() + expires_in` (the phone's clock, not 42's `created_at`). A token counts as expired 60 s early.
- **One renewal at a time:** `AuthService` keeps the renewal in progress (a `Future`), and every request that needs a renewal awaits that same one

### The request wrapper (every API call)
1. `getValidToken()` (renews if it's within 60 s of expiring), then add the `Authorization: Bearer` header
2. 10 s timeout, which fails as `NetworkError`
3. `401`: renew once and retry once. If it still fails, throw `Unauthorized`, which logs out and goes to login.
4. `429`: retry at most 2 times, waiting `Retry-After` (or about 1 s) + a random 0–300 ms jitter to avoid many retries firing at once

### Errors (sealed classes, so a `switch` must handle every case)
- `ApiError`: `NotFound` (unknown login), `Unauthorized`, `RateLimited(retryAfter)`, `NetworkError(cause)`, `ServerError(statusCode)` (5xx, or a 4xx not covered above)
- `AuthError`, used only on the login screen: `LoginCancelled` (the user closed the browser), `LoginDenied` (deny at 42), `LoginFailed(code)` (any other `?error=`)

### App startup and logout
- **Startup:** a loading screen shows while `AuthService` loads tokens from storage
  - valid or renewable token: main screen (the profile, eventually)
  - no token: login screen
- **Logout:** clear the tokens from storage and memory. No revoke call to 42, and the 42 browser session is kept.

TODO NEXT TIME:
- ~~backend: replace `backend/` with the wrangler project, set up `wrangler.jsonc`, add secrets~~ (done)
- `npx wrangler login` (you), then delete the old `backend/.env` and `backend/src/.env`
- ~~milestone 1: `/login` + `/callback`, log the token response field names~~ (done: there is a `refresh_token`)
- ~~`/token` + `/refresh` on the Worker~~ (done, `bash backend/scripts/test-flow.sh` passes end to end)
- ~~the Flutter side (`flutter_web_auth_2`, `AuthService`, the request wrapper, the errors)~~ (written, 9 unit tests pass with `flutter test`, the APK builds). You: try a real login on the emulator
- then the real screens: search a login, then the profile (the temporary home screen only shows `Logged in as <login>`)
