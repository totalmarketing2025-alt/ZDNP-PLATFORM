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
