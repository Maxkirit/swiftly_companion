// Stateless OAuth helper for the 42 API. See zzz_my_doc.md for the full flow.
//   GET  /login?challenge=...        -> 302 to 42, sets the signed `oauth` cookie
//   GET  /callback?code&state        -> trades the code for tokens, 302 to the app with an otc
//   POST /token   { otc, verifier }  -> the tokens, as JSON
//   POST /refresh { refresh_token }  -> new tokens, as JSON

import { decrypt, encrypt, randomB64url, sha256B64url, sign, verify } from './crypto';

const AUTHORIZE_URL = 'https://api.intra.42.fr/oauth/authorize';
const TOKEN_URL = 'https://api.intra.42.fr/oauth/token';
const COOKIE = 'oauth';
const COOKIE_TTL = 600; // time the user has to log in at 42
const OTC_TTL = 60; // time the app has to redeem the otc

// base64url of 32 bytes -> 43 characters. Used for both the challenge and the verifier.
const B64URL_32 = /^[A-Za-z0-9_-]{43}$/;

type LoginCookie = { state: string; challenge: string; exp: number };
type Tokens = { access_token: string; refresh_token: string; expires_in: number };
type Otc = { tokens: Tokens; challenge: string; exp: number };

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
				case 'POST /token':
					return await token(request, env);
				case 'POST /refresh':
					return await refresh(request, env);
				default:
					return new Response('Not found', { status: 404 });
			}
		} catch (e) {
			// e.g. a key that isn't valid base64, or 42 unreachable. Never log env values here.
			console.error('unexpected error', e instanceof Error ? e.message : e);
			// The browser routes (GET) must land back in the app; the app's own calls (POST) get JSON.
			return request.method === 'GET' ? toApp(env, { error: 'server_error' }) : json({ error: 'server_error' }, 500);
		}
	},
} satisfies ExportedHandler<Env>;

async function login(url: URL, env: Env): Promise<Response> {
	const challenge = url.searchParams.get('challenge');
	if (!challenge || !B64URL_32.test(challenge)) {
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

	const result = await askFortyTwo(env, {
		grant_type: 'authorization_code',
		code, //send back the code 42 auth server gives us
		redirect_uri: env.REDIRECT_URI,
	});
	if (!result.ok) {
		return toApp(env, { error: result.error === 'invalid_client' ? 'invalid_client' : 'exchange_failed' });
	}

	const otc = await encrypt({ tokens: result.tokens, challenge: saved.challenge, exp: now() + OTC_TTL } satisfies Otc, env.OTC_KEY);
	return toApp(env, { otc });
}

// The app sends the otc from the redirect plus the verifier it kept in memory since /login.
async function token(request: Request, env: Env): Promise<Response> {
	const body = await readJson(request);
	const otc = body?.otc;
	const verifier = body?.verifier;
	if (typeof otc !== 'string' || typeof verifier !== 'string' || !B64URL_32.test(verifier)) {
		return json({ error: 'invalid_request' }, 400);
	}

	// All three failures get the same answer, so a caller learns nothing about which check failed.
	const saved = await decrypt<Otc>(otc, env.OTC_KEY); // null if tampered or not ours
	if (!saved || saved.exp < now() || (await sha256B64url(verifier)) !== saved.challenge) {
		return json({ error: 'invalid_otc' }, 401);
	}
	return json(saved.tokens);
}

// The app sends its refresh token when the access token is about to expire.
async function refresh(request: Request, env: Env): Promise<Response> {
	const body = await readJson(request);
	const refreshToken = body?.refresh_token;
	if (typeof refreshToken !== 'string' || refreshToken === '') {
		return json({ error: 'invalid_request' }, 400);
	}

	const result = await askFortyTwo(env, { grant_type: 'refresh_token', refresh_token: refreshToken });
	if (result.ok) return json(result.tokens);
	// invalid_grant: the refresh token is expired, revoked or already used -> the app must log in again.
	// Anything else is our problem or 42's, not the user's, so the app should not log out for it.
	return result.error === 'invalid_grant' ? json({ error: 'invalid_grant' }, 401) : json({ error: 'refresh_failed' }, 502);
}

// One POST to 42's token endpoint, used by both /callback and /refresh.
// Adds our client credentials, and keeps only the three fields the app needs.
async function askFortyTwo(
	env: Env,
	params: Record<string, string>,
): Promise<{ ok: true; tokens: Tokens } | { ok: false; error: unknown }> {
	const res = await fetch(TOKEN_URL, {
		method: 'POST',
		// a URLSearchParams body is sent as application/x-www-form-urlencoded
		body: new URLSearchParams({ ...params, client_id: env.CLIENT_ID, client_secret: env.CLIENT_SECRET }),
	});
	const data = await res.json<Record<string, unknown>>().catch(() => ({}) as Record<string, unknown>);
	if (!res.ok) {
		// `error` is a short code like "invalid_grant", safe to log
		console.log(`42 token request (${params.grant_type}) failed`, res.status, data.error);
		return { ok: false, error: data.error };
	}
	const { access_token, refresh_token, expires_in } = data as Tokens;
	return { ok: true, tokens: { access_token, refresh_token, expires_in } };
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

// no-store: responses holding tokens must never be cached by anything in between
function json(data: unknown, status = 200): Response {
	return Response.json(data, { status, headers: { 'Cache-Control': 'no-store' } });
}

// The request body as an object, or null if it isn't valid JSON.
async function readJson(request: Request): Promise<Record<string, unknown> | null> {
	try {
		const data = await request.json();
		return typeof data === 'object' && data !== null ? (data as Record<string, unknown>) : null;
	} catch {
		return null;
	}
}

function readCookie(request: Request, name: string): string | null {
	for (const part of (request.headers.get('Cookie') ?? '').split(';')) {
		const [k, ...v] = part.trim().split('=');
		if (k === name) return v.join('=');
	}
	return null;
}
