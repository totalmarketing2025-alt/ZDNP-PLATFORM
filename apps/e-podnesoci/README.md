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
- Chat messages and attachments are visible for 30 days; older pages can be loaded in the thread. All requests and realization confirmations are retained indefinitely as of 0.3.1. Visits expire 30 days after the visit date, not booking creation. Accounts, settings and audit records are retained; this is not a records-archive management module.
- Select encrypted offline files through the native system file chooser before entering the file passphrase. The server keeps an opaque offline import ID receipt even after operational data expires, preventing reimport duplicates.
- Daily Online recovery checkpoint: 17:30 Europe/Skopje, including daylight saving. NGAD can see the latest successful day. It uses Cloudflare SQLite Durable Object PITR, including KV attachments, within Cloudflare's 30-day recovery window. A checkpoint is **not an independent exported/offsite backup**. No automatic restore endpoint is exposed. Deployment requires the updated Worker and cron trigger; use authorized Cloudflare recovery procedures and test restores against non-production data. Previously expired data cannot be reconstructed.

## Windows operational upgrade (0.3.0+7)

- Profiles aggregate each account's retained requests across types and statuses,
  including approved/forwarded and realized/awaiting realization. Director and
  NGAD can view user/department analytics and export or print PDF. Counts are
  cumulative for the retained archive; previously deleted data is not reconstructed.
- Director can view all request statuses, search content, ID, creator, department
  and filter by creation period (Skopje calendar days), with larger request text.
- Prison police and resocialization accounts are read-only for all departments'
  requests, with PDF printing/download; the API denies chat, visits, analytics
  for other accounts and mutation routes.
- Main gate/visitation can confirm approved requests; if forwarded to both,
  both must confirm. If not forwarded, either confirmation completes the
  request; another department can still independently record its own confirmation.
  A completed request cannot be forwarded again. Existing source scope remains.
- Confirmation actor, time and approval time appear in the list and PDFs.
  Database changes are additive; existing request IDs and decisions are retained.
- The online installer keeps its AppId, executable and destination. Close the
  application and launch the new installer over the old one, without uninstalling.
  Secure storage and server data are not installer-managed. Back up any local
  exports before upgrade. The offline installer keeps its independent AppId
  and same-user local data directory. CI checks repeat installation and sentinel
  preservation; it does not replace interactive Windows acceptance testing.

## 0.3.1 permanent archive

Social service and admission unit are source roles with the same submission, import, forwarding and department-scope rights as existing source units. All request statuses and realization history are retained indefinitely; chats, visits and recovery points keep the existing 30-day retention. Previously deleted server records are not restored by this change. The list displays requests in increments of 100 while all records remain searchable. Upgrade over the existing installation.

## 0.3.2 purpose-based routing and permanent history

All new submissions require a structured purpose: one-time visit, item entry, or
other. Item entry requires an item name and a whole-number quantity (1–1,000,000).
Approval stays with the director. The submitting user manually forwards approved
requests: visits to main gate, item entry to visitation, other requests to
either/both for read-only review. Both service roles can list all approved
requests, but can confirm realization only after forwarding and only for their
own purpose. Rejected/pending requests cannot be forwarded. The API enforces
every rule, independently of the Windows client. The 5-second refresh, permanent
archive, visit capacity and existing backup/retention policies remain unchanged.

Old one-time records with the explicit checkbox migrate automatically; old
non-visit records are marked unclassified and the director can classify active
ones as item entry or other. Incompatible old forwarding is recorded and requires
a new manual forward. Completed history is not rewritten. Older clients must
upgrade for new submissions. Audit entries record actor ID, name, role, time,
action and routing details and are displayed in the request and PDF.

### 0.3.3 Windows background and upgrade safety

- Close/minimize to the Windows notification area; right-click to open, toggle
  start at Windows sign-in, or exit completely. A second launch restores the
  running window. Windows notifications contain only generic event counts.
- Events are polled independently of dashboard filters every five seconds while
  authenticated, even with the window hidden. The server checks audience and chat
  membership; no background password or new account permission is granted.
- If the eight-hour session expires, sign in again; Windows must be signed in
  and online to receive notices. The OS can suppress balloons via notification
  preferences. The first connection starts at the current event cursor.
- Before updating, use **Exit completely** in the tray menu. Setup preserves a
  SHA-256-verified snapshot of the previous installation in
  `%ProgramFiles%\ZDNP Upgrade Backups\Online`; setup fails before writing files
  if snapshot verification fails. Live requests remain in Cloudflare, and secure
  session tokens are deliberately not included. Daily Cloudflare recovery
  checkpoints remain separate. Uninstall does not delete upgrade snapshots.
