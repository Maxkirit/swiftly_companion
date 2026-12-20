// Small wrappers around the Web Crypto API (`crypto.subtle`), built into Workers.

const enc = new TextEncoder();
const dec = new TextDecoder();

// base64url = base64 with `-` and `_` instead of `+` and `/`, and no `=` padding so the value is safe inside URLs and cookies
export function toB64url(bytes: Uint8Array): string {
	let bin = '';
	for (const b of bytes) bin += String.fromCharCode(b);
	return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

// Also accepts plain base64 (output of openssl rand -base64 32 for cookie_key and otc_key).
export function fromB64url(s: string): Uint8Array<ArrayBuffer> {
	const b64 = s.replace(/-/g, '+').replace(/_/g, '/');
	const bin = atob(b64 + '='.repeat((4 - (b64.length % 4)) % 4));
	return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

export function randomB64url(byteCount: number): string {
	return toB64url(crypto.getRandomValues(new Uint8Array(byteCount)));
}

// ---- Signed values (HMAC-SHA256): readable by anyone, changeable by no one ----

function hmacKey(secret: string): Promise<CryptoKey> {
	return crypto.subtle.importKey('raw', fromB64url(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);
}

// Returns "<payload>.<signature>", both base64url.
export async function sign(payload: object, secret: string): Promise<string> {
	const body = toB64url(enc.encode(JSON.stringify(payload)));
	const sig = await crypto.subtle.sign('HMAC', await hmacKey(secret), enc.encode(body));
	return `${body}.${toB64url(new Uint8Array(sig))}`;
}

// Returns the payload, or null if the value was changed or is malformed.
export async function verify<T>(token: string, secret: string): Promise<T | null> {
	try {
		const [body, sig] = token.split('.');
		if (!body || !sig) return null;
		// `verify` compares in constant time, so timing can't leak the signature
		const ok = await crypto.subtle.verify('HMAC', await hmacKey(secret), fromB64url(sig), enc.encode(body));
		return ok ? (JSON.parse(dec.decode(fromB64url(body))) as T) : null;
	} catch {
		return null;
	}
}

// ---- Encrypted values (AES-GCM): unreadable and unchangeable without the key ----

function aesKey(secret: string): Promise<CryptoKey> {
	return crypto.subtle.importKey('raw', fromB64url(secret), 'AES-GCM', false, ['encrypt', 'decrypt']);
}

// Returns base64url(iv + ciphertext). The 12-byte IV is random for every call,
// so the same payload never encrypts to the same value twice.
export async function encrypt(payload: object, secret: string): Promise<string> {
	const iv = crypto.getRandomValues(new Uint8Array(12));
	const ct = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await aesKey(secret), enc.encode(JSON.stringify(payload)));
	const out = new Uint8Array(iv.length + ct.byteLength);
	out.set(iv);
	out.set(new Uint8Array(ct), iv.length);
	return toB64url(out);
}

// Reverse of `encrypt`. Returns null if the value was changed, made with another key, or is malformed:
// AES-GCM checks an authentication tag, so a single flipped bit makes decrypt throw.
export async function decrypt<T>(token: string, secret: string): Promise<T | null> {
	try {
		const bytes = fromB64url(token);
		const iv = bytes.slice(0, 12);
		const ct = bytes.slice(12);
		const pt = await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, await aesKey(secret), ct);
		return JSON.parse(dec.decode(pt)) as T;
	} catch {
		return null;
	}
}

// ---- Hash ----

// base64url(SHA-256(text)): how the app turns its verifier into the challenge.
export async function sha256B64url(text: string): Promise<string> {
	return toB64url(new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(text))));
}
