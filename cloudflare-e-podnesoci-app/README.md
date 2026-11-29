# e-PODNESOCI standalone app service

This Worker is isolated from the public ZDNP website and from the existing `zdnp-platform` Worker/D1 database. It uses its own `workers.dev` endpoint and has no D1 or website route binding.

## Presentation mode

Until persistent storage is configured, the API:
- verifies only the NGAD account using the server-side `NGAD_LOGIN_PASSWORD` secret;
- uses a randomly generated server-only signing key for short-lived app sessions;
- returns clearly fictional sample users, cases, and activity;
- does not save or accept real submissions, users, or case changes.

The native Android and Windows builds are made by the separate deployment workflow, which passes the new Worker URL as `ZDNP_API_BASE_URL`. Never put the login password or session-signing key in the app binary or source code. The existing NGAD recovery token remains on the original Worker and is not copied into this isolated service.

## Storage later

There is deliberately no D1 binding here. Add a dedicated storage design before enabling real records. R2 can hold uploaded documents; structured case records, users, and sessions need a persistent data store and access-control design. No real personal or correctional data should be entered in presentation mode.

## Required GitHub Actions secrets

- `CLOUDFLARE_API_TOKEN`: account token with Workers Scripts Edit.
- `CLOUDFLARE_ACCOUNT_ID`.
- `NGAD_LOGIN_PASSWORD`.

The workflow deploys only this Worker on its `workers.dev` address; it does not change `zdnp.org` routes.
