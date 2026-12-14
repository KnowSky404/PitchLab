# Cloudflare Workers Static Assets

The assets-only Worker is named `pitchlab`. Wrangler reads `wrangler.jsonc` and serves Vite's `dist/` with SPA navigation fallback. The compatibility date is pinned. There is no Worker script, binding or backend.

- Install Bun 1.4.4 and Node 24, then run `bun install --frozen-lockfile`.
- Use `bun run dev` for Vite development. For the static bundle, run `bun run build` and `bun run preview`. For Workers routing, run `bun x wrangler dev --local` after building. Open the printed origin at /direction, /explorer, /history and /settings and reload each. Use browser navigation requests, since asset fetches have different fallback semantics.
- Run `bun run deploy:dry-run` to rebuild and validate packaging without uploading. This cannot verify account permissions, production URLs or DNS.
- Only for a later authorized production release, use an account with Workers Scripts Edit access to the intended account. Authenticate locally with `bun x wrangler login`, or supply `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` through the process environment or protected secret store. Confirm the target with `bun x wrangler whoami` before running `bun run deploy`. A deployment can replace an existing Worker with this name. Never store credentials in source, logs or Vite client variables.

CI has read-only repository permissions and no deployment credentials. Deployment stays manual. No production resources, domains or DNS changes are required for bootstrap validation. Use a stable HTTPS origin for the released app. Browser data is scoped to the origin and will not automatically move between development, preview and production.

For this development branch, also reload /monitor, /control and /matching. Verify the hashed processor JavaScript asset loads as a module, the site is a secure context and microphone permission is allowed for this origin. No new bindings or network APIs are required. Use local Wrangler and a synthetic input for pre-release checks. A dry run grants no publication authorization.

Before rollout, back up v1 history and settings separately. Rolling back assets cannot downgrade IndexedDB v3 or v2 sync envelopes. Preserve upgraded data. Use a compatible build to export or recover mixed records. Use a separate test origin and the original v1 backup with legacy builds. Never clear an upgraded store to force an older client to open it.
