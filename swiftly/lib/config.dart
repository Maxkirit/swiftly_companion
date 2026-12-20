// Addresses the app talks to. None of these are secret: the client secret lives only in the Worker.

/// Our Cloudflare Worker: /login, /token, /refresh.
const workerUrl = 'https://swiftly-companion.maximeturgeon.workers.dev';

/// The 42 API, called directly with the access token.
const apiUrl = 'https://api.intra.42.fr';

/// The Worker ends every login with a redirect to swiftlycompanion42://callback?...
/// Must match the <data android:scheme> in AndroidManifest.xml.
const callbackScheme = 'swiftlycompanion42';
