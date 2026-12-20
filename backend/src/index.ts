// Stateless OAuth helper for the 42 API. See zzz_my_doc.md for the full flow.
// Routes (milestone 1 adds /login and /callback):
//   GET  /login?challenge=...
//   GET  /callback?code&state
//   POST /token   { otc, verifier }

export default {
	async fetch(request, env, ctx): Promise<Response> {
		const url = new URL(request.url);

		switch (url.pathname) {
			default:
				return new Response('Not found', { status: 404 });
		}
	},
} satisfies ExportedHandler<Env>;
