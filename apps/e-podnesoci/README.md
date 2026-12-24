# ZDNP e-PODNESOCI App

Standalone Flutter clients for Android and Windows. The app uses its own Cloudflare Worker and SQLite-backed Durable Object store; it does not use the website's D1 database.

## Current scope

- NGAD-managed accounts for closed, open, and semi-open units, the director, main gate, and visitation;
- requests from the three units to the director, approval/rejection, and forwarding approved requests to main gate and/or visitation;
- shared weekly visits calendar, editable by every authenticated user;
- one visit group Monday through Friday and three groups Saturday and Sunday;
- separate free-viewing entries, with edits broadcast to connected clients in real time;
- secure local session storage and forced first-login password change.

This remains a test system. Do not enter real personal or correctional data.

## Local setup

Install Flutter with Android and Windows desktop support. From this directory, generate the native platform scaffolding once:

```sh
flutter create --project-name zdnp_e_podnesoci --platforms=android,windows .
flutter pub get
flutter run -d windows --dart-define=ZDNP_API_BASE_URL=https://zdnp-e-podnesoci-app-api.workers.dev
```

For Android, select a connected device or emulator:

```sh
flutter run --dart-define=ZDNP_API_BASE_URL=https://zdnp-e-podnesoci-app-api.workers.dev
```

The API base URL can be overridden with `ZDNP_API_BASE_URL`. The separate app API is deployed independently from the public website.

## Build

```sh
flutter build apk --release --dart-define=ZDNP_API_BASE_URL=https://zdnp-e-podnesoci-app-api.workers.dev
flutter build windows --release --dart-define=ZDNP_API_BASE_URL=https://zdnp-e-podnesoci-app-api.workers.dev
```

The app uses the Worker's existing `sid` session cookie. Its value is stored in Android secure storage or Windows protected storage and sent only over HTTPS to the configured API origin. The user's password is never stored.

## Windows operational upgrade (0.2.0)
- Visible dashboard, calendar, conversation list, open thread and import history refresh every five seconds; each offers manual refresh. Polling is suspended for covered routes and does not reset text inputs.
- Visits have 16 tables per group and 16 separate free-viewing entries per day. Rosters and PDF print/export include the authenticated scheduling user. Editing preserves the original scheduler and records the editor separately. Older records can only reflect the name recorded by the previous version; no historical user identity is invented.
- Chat messages and attachments are visible for 30 days; older pages can be loaded in the thread. Completed rejected/forwarded requests expire 30 days after the last update. Pending and approved-but-not-forwarded requests are protected from deletion. Visits expire 30 days after the visit date, not booking creation. Accounts, settings and audit records are retained; this is not a records-archive management module.
- Select encrypted offline files through the native system file chooser before entering the file passphrase. The server keeps an opaque offline import ID receipt even after operational data expires, preventing reimport duplicates.
- Daily Online recovery checkpoint: 17:30 Europe/Skopje, including daylight saving. NGAD can see the latest successful day. It uses Cloudflare SQLite Durable Object PITR, including KV attachments, within Cloudflare's 30-day recovery window. A checkpoint is **not an independent exported/offsite backup**. No automatic restore endpoint is exposed. Deployment requires the updated Worker and cron trigger; use authorized Cloudflare recovery procedures and test restores against non-production data. Previously expired data cannot be reconstructed.
