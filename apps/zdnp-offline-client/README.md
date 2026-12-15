# ZDNP e-PODNESOCI Offline Client

A separate client for preparing **Molba** and **Baranje** records without a network connection, saving each record as an encrypted `.zdnp` file to a user-selected location (USB included), and uploading selected files later through an authenticated source-unit account.

- Android client: Flutter.
- Windows client: .NET Framework 4.8 WinForms, so the Windows executable does not depend on Flutter's Windows engine and can run on Windows 7 SP1 with .NET Framework 4.8 installed.
- The Windows 7 operating system itself is out of support; use this only on an isolated/trusted network and plan to move to a supported Windows release.
- Online uploads use the separate e-PODNESOCI Worker API and its SQLite-backed Durable Object store. The public website's D1 database is not used.
- The server accepts upload requests only from `closed_unit`, `open_unit`, `semi_open_unit`, `female_unit`, and `internal_clinic` accounts. Other roles are rejected by the API.

## Offline file format

Each `.zdnp` file contains one AES-256-CBC encrypted JSON record with encrypt-then-MAC integrity protection. Keys are derived from the user's file passphrase using PBKDF2-HMAC-SHA256 (210,000 iterations, random 16-byte salt). The passphrase is separate from the account password and is never uploaded. Keep it safely; without it, the file cannot be recovered.

Use the same passphrase for files that will be imported together. The app does not keep decrypted drafts on disk. It leaves the encrypted source files in place after upload.

## Android

Open the Offline tab, complete the form, select **Save encrypted file**, set a passphrase of at least 16 characters, then choose a folder or attached USB drive in the system save dialog. To upload later, select one or more `.zdnp` files, enter the file passphrase and your account credentials, and upload.

## Windows 7 SP1 and newer

Run `ZdnpOfflineClient.exe`. The **Offline request** tab saves an encrypted file through the Windows Save As dialog; choose the USB drive. The **Upload files** tab imports `.zdnp` files, then asks for the file passphrase and the authorized account credentials.

.NET Framework 4.8 is required. On Windows 7 SP1 it may need to be installed once using the official Microsoft offline installer. Windows 7 is no longer supported by Microsoft.

## Build and API address

The default API is `https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev`. To build against a different API, pass `ZDNP_API_BASE_URL` as a Dart define for Android; set `ZDNP_API_BASE_URL` in `App.config` for Windows. The server must include the offline-upload idempotency update before publishing the app; repeated imports of the same file then do not create duplicate requests.

The client is designed for Android and Windows desktop. Windows 7 support applies only to the .NET Framework Windows client, not the existing Flutter desktop application.

## Sector/wing compatibility

New offline requests use the same sector and wing choices as the main e-PODNESOCI application. Older encrypted `.zdnp` files remain readable; if their location is missing or not canonical, the upload client asks for the correct sector and wing before submission. The original file and its offline ID remain unchanged. Import uses the offline client, not the main app. Android release builds explicitly grant and verify INTERNET permission for the upload step.
