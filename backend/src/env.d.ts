// `wrangler types` only sees bindings declared in wrangler.jsonc. These live in
// the Cloudflare dashboard, so we declare them here; this merges into the
// generated global `Env`. The names must match the dashboard exactly.
interface Env {
	// plain variables
	CLIENT_ID: string;
	REDIRECT_URI: string; // https://swiftly-companion.maximeturgeon.workers.dev/callback
	APP_CALLBACK: string; // swiftlycompanion42://callback
	// secrets
	CLIENT_SECRET: string;
	COOKIE_KEY: string;
	OTC_KEY: string;
}
