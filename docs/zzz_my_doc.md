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

## Profile screen and top banner (2026-12-20)

API facts behind these choices (fields, pagination, rate limit, errors) are in `docs/42-api.md`, built from the saved 42 doc pages in `docs/`.

### Data: one call per profile
- `GET /v2/users/:login` returns everything the profile needs: picture, details, `cursus_users` (level, grade, skills) and `projects_users`. `:id` accepts a login. `GET /v2/me` returns the same fields for the logged-in user.
- An unknown login gives `404`, so `NotFound`: the screen says "No 42 user with the login …" with **no Retry button** (retrying won't help). Every other error shows a message and a Retry button.
- The JSON is read **once**, in `lib/models/user_profile.dart` (`UserProfile.fromJson`), into typed classes: `UserProfile`, `CursusInfo`, `Skill`, `ProjectResult`. Screens never touch raw JSON.
- Missing data never crashes: no picture, no campus or no cursus gives `null` or an empty list, and the screen shows a placeholder.
- **Not confirmed yet:** the shape of a skill. The docs never show one, so `{name, level}` is assumed. Check it against a real response.

### Top banner (`lib/widgets/top_banner.dart`)
- On every screen: app name, a **button with my login** that opens my profile, and a **logout** button.
- The login shows `…` while `/v2/me` loads. On my own profile the button is disabled (no second copy stacked on top).
- `AppBar` adds the back arrow by itself on pushed screens. That's the subject's "navigate back to the first view".
- **Logout closes every pushed screen** (`navigatorKey` + `popUntil` in `main.dart`). Without it, `main.dart` swaps only the bottom screen, and a profile opened on top would stay visible after logout. This also covers the automatic logout when the refresh token is refused.

### Navigation
- `HomeScreen` (first view) loads `/v2/me` for the banner. Its body is a placeholder until search exists.
- `ProfileScreen.open(...)` pushes a profile for any login: my own now, search results later.

### Profile layout
Top to bottom: header → cursus + level → details → skills → projects.

| Section | Shows | Choices |
|---|---|---|
| Header | picture, name, login · campus | `image.versions.medium`, downloaded with the token (see below); a person icon while loading, on error, or without a picture. Campus = the one marked `is_primary`. |
| Cursus + level | `Level 8 · 42 % · Cadet` and a bar | A picker appears only with more than one cursus. Opens on **42cursus** if the user has it, otherwise the newest cursus. Level and skills change with the picked cursus. |
| Details | email, phone, wallet, evaluation points, location | The subject wants at least 4; we show 5. The email gets a full line (it's long). Phone: `null` → "Not shared", `"hidden"` → "Hidden". Location `null` → "Not at school". |
| Skills | name, level, percentage, bar | Highest level first. |
| Projects | name, mark, passed ✅ / failed ❌ | **Graded projects only** (`validated?` true or false, which is the subject's "completed, including failed ones"), sub-projects (`parent_id` set) hidden, only those of the picked cursus, newest first. Filter: All / Passed / Failed. |

- **Profile picture needs the token.** `cdn.intra.42.fr` answers 403 without `Authorization: Bearer`, so Flutter's `NetworkImage` (which sends no token) shows nothing. The picture is downloaded with `ApiClient.getBytes(url)`, which uses the same wrapper as API calls (token, renewal on 401, 429 retries, `ApiError`), and shown with `MemoryImage`. Screens still never see the token.
  - `getBytes` only accepts `https://….intra.42.fr` URLs. The URL comes from API data, and the token must never be sent anywhere else.
  - The download starts once per profile (`late final` in `ProfileView`), not on every rebuild. A failed picture only logs `Profile picture failed: …` (`debugPrint`); the rest of the profile still shows.
- **Level and percentage:** `8.42` = level 8, 42 %. Computed in hundredths (`splitLevel`), because `8.42` is stored as `8.41999…` and would show 41 %. Every bar shows progress toward the *next* level.
- **Screen sizes:** under 720 px wide, one scrolling column. From 720 px (tablet, landscape), two columns: header, level and details on the left, skills and projects on the right, at most 1100 px wide. Long text ends in `…` instead of overflowing.
- **Code split:** `profile_screen.dart` loads the data and arranges the sections. `ProfileView` keeps the two choices (cursus, filter) with `setState`. `widgets/profile_sections.dart` has one widget per section; they only display what they're given.

### Tests
- `test/user_profile_test.dart`: JSON reading (primary campus, main cursus, graded/sub-projects, missing data, `splitLevel`).
- `test/auth_test.dart`: `getBytes` sends the token to the picture server and refuses any URL outside `*.intra.42.fr`.
- `test/profile_view_test.dart`: renders `ProfileView` with fake data at phone (360 px) and tablet (1024 px) widths. It checks the level text, the filter, switching cursus, the two columns, and that the picture is downloaded once and shown. Overflowing text fails these tests.

## Search screen (2026-12-20)

The body of `HomeScreen` (the first view). Kept as simple as possible.

- A field and a **Search** button, centered, at most 400 px wide. The keyboard's Enter key searches too.
- The input is **trimmed and lowercased** (42 logins are lowercase; phone keyboards add capitals and spaces). Nothing else is checked: `ProfileScreen` already encodes the login in the URL.
- **Empty input:** "Enter a login" under the field, no navigation. The message goes away as soon as you type.
- Otherwise it calls `ProfileScreen.open(login: …)`. The search screen makes **no API call of its own**: an unknown login is the profile screen's `NotFound` message ("No 42 user with the login …"), then back.
- The typed text stays in the field, so a typo is fixed by going back and changing one letter. No search history.
- `test/home_search_test.dart`: empty search shows the error; `"  MTurgeon2 "` asks for `/v2/users/mturgeon2` and shows the not-found message.

TODO NEXT TIME:
- ~~backend: replace `backend/` with the wrangler project, set up `wrangler.jsonc`, add secrets~~ (done)
- `npx wrangler login` (you), then delete the old `backend/.env` and `backend/src/.env`
- ~~milestone 1: `/login` + `/callback`, log the token response field names~~ (done: there is a `refresh_token`)
- ~~`/token` + `/refresh` on the Worker~~ (done, `bash backend/scripts/test-flow.sh` passes end to end)
- ~~the Flutter side (`flutter_web_auth_2`, `AuthService`, the request wrapper, the errors)~~ (written, 9 unit tests pass with `flutter test`, the APK builds). You: try a real login on the emulator
- ~~the profile screen + top banner~~ (written and tried on the emulator 2026-12-20, 22 tests pass). You: commit
- check the skill JSON shape on a real `/v2/users/<login>` response (see "Not confirmed yet" above)
- ~~the search screen: search a login, then open its profile~~ (done, 24 tests pass). You: try it on the emulator, then commit
