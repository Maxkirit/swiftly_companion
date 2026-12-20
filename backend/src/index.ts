// Stateless OAuth helper for the 42 API. See zzz_my_doc.md for the full flow.
//   GET  /login?challenge=...   -> 302 to 42, sets the signed `oauth` cookie
//   GET  /callback?code&state   -> trades the code for tokens, 302 to the app with an otc
//   POST /token                 -> next step

import { encrypt, randomB64url, sign, verify } from './crypto';

const AUTHORIZE_URL = 'https://api.intra.42.fr/oauth/authorize';
const TOKEN_URL = 'https://api.intra.42.fr/oauth/token';
const COOKIE = 'oauth';
const COOKIE_TTL = 600; // time the user has to log in at 42
const OTC_TTL = 60; // time the app has to redeem the otc

type LoginCookie = { state: string; challenge: string; exp: number };

const now = () => Math.floor(Date.now() / 1000); // seconds since epoch

export default {
	async fetch(request, env): Promise<Response> {
		const url = new URL(request.url);
		try {
			switch (`${request.method} ${url.pathname}`) {
				case 'GET /login':
					return await login(url, env);
				case 'GET /callback':
					return await callback(request, url, env);
				default:
					return new Response('Not found', { status: 404 });
			}
		} catch (e) {
			// e.g. a key that isn't valid base64. Never log env values here.
			console.error('unexpected error', e instanceof Error ? e.message : e);
			return toApp(env, { error: 'server_error' });
		}
	},
} satisfies ExportedHandler<Env>;

async function login(url: URL, env: Env): Promise<Response> {
	const challenge = url.searchParams.get('challenge');
	// base64url of a SHA-256 hash: 32 bytes -> 43 characters
	if (!challenge || !/^[A-Za-z0-9_-]{43}$/.test(challenge)) {
		return toApp(env, { error: 'invalid_request' });
	}

	const state = randomB64url(32); // random base64 url generated
    // encrypt state in cookie: state + challenge + expiration are payload, signature generated with cookie_key so only payloads valid are the ones matching our secret key
	const cookie = await sign({ state, challenge, exp: now() + COOKIE_TTL } satisfies LoginCookie, env.COOKIE_KEY);

	const authorize = new URL(AUTHORIZE_URL);
	authorize.search = new URLSearchParams({
		client_id: env.CLIENT_ID,
		redirect_uri: env.REDIRECT_URI,
		scope: 'public',
		state,
		response_type: 'code',
	}).toString();

	return new Response(null, {
		status: 302,
		headers: {
			Location: authorize.toString(),
			// Path=/callback: the browser only sends this cookie back to /callback
			'Set-Cookie': `${COOKIE}=${cookie}; Path=/callback; Max-Age=${COOKIE_TTL}; HttpOnly; Secure; SameSite=Lax`, //same site lax vs strict ?
		},
	});
}

async function callback(request: Request, url: URL, env: Env): Promise<Response> {
	const q = url.searchParams;

	// The user clicked "deny" at 42, or 42 refused the request
	const authError = q.get('error');
	if (authError) {
		return toApp(env, { error: authError === 'access_denied' ? 'denied' : 'authorize_failed' });
	}

	// CSRF check: the state 42 sends back must be the one in our signed cookie
	const code = q.get('code');
	const state = q.get('state');
	const raw = readCookie(request, COOKIE);
	const saved = raw ? await verify<LoginCookie>(raw, env.COOKIE_KEY) : null;
	if (!code || !state || !saved || saved.exp < now() || saved.state !== state) {
		return toApp(env, { error: 'bad_state' });
	}

	const res = await fetch(TOKEN_URL, {
		method: 'POST',
		// a URLSearchParams body is sent as application/x-www-form-urlencoded
		body: new URLSearchParams({
			grant_type: 'authorization_code',
			client_id: env.CLIENT_ID,
			client_secret: env.CLIENT_SECRET,
			code, //send back the code 42 auth server gives us
			redirect_uri: env.REDIRECT_URI,
		}),
	});
	const json = await res.json<Record<string, unknown>>().catch(() => ({}) as Record<string, unknown>);

	if (!res.ok) {
		// `error` is a short code like "invalid_grant", safe to log
		console.log('token exchange failed', res.status, json.error);
		return toApp(env, { error: json.error === 'invalid_client' ? 'invalid_client' : 'exchange_failed' });
	}

	const otc = await encrypt(
		{
			tokens: { access_token: json.access_token, refresh_token: json.refresh_token, expires_in: json.expires_in },
			challenge: saved.challenge,
			exp: now() + OTC_TTL,
		},
		env.OTC_KEY,
	);
	return toApp(env, { otc });
}

// Every end of the flow lands back in the app (swiftlycompanion42://callback?...),
// so the user never gets stuck in the browser. Also deletes the login cookie.
function toApp(env: Env, params: Record<string, string>): Response {
	const target = new URL(env.APP_CALLBACK);
	for (const [k, v] of Object.entries(params)) target.searchParams.set(k, v);
	return new Response(null, {
		status: 302,
		headers: {
			Location: target.toString(),
			'Set-Cookie': `${COOKIE}=; Path=/callback; Max-Age=0; HttpOnly; Secure; SameSite=Lax`,
		},
	});
}

function readCookie(request: Request, name: string): string | null {
	for (const part of (request.headers.get('Cookie') ?? '').split(';')) {
		const [k, ...v] = part.trim().split('=');
		if (k === name) return v.join('=');
	}
	return null;
}
