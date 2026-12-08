# Step by step

## backend
- cloudflare worker will run as minimal backend to do the oauth exchange
- client id and oauth link are in env var in cloudflare
- client_secret is in cloudflare secrets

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

TODO NEXT TIME:
- oauth flow backend and frontend
- refresh token mechanics (that way we're gucci for the boring parts)