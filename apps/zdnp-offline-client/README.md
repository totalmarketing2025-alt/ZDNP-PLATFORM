# ZDNP e-PODNESOCI Offline Client

A separate client for preparing **Molba** and **Baranje** records without a network connection, saving each record as an encrypted `.zdnp` file to a user-selected location (USB included), and uploading selected files later through an authenticated source-unit account.

- Android client: Flutter.
- Windows client: .NET Framework 4.8 WinForms, so the Windows executable does not depend on Flutter's Windows engine and can run on Windows 7 SP1 with .NET Framework 4.8 installed.
- The Windows 7 operating system itself is out of support; use this only on an isolated/trusted network and plan to move to a supported Windows release.
- Online uploads use the separate e-PODNESOCI Worker API and its SQLite-backed Durable Object store. The public website's D1 database is not used.
- The server accepts upload requests only from `closed_unit`, `open_unit`, `semi_open_unit`, `female_unit`, `internal_clinic`, `social_service`, and `admission_unit` accounts. Other roles are rejected by the API.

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

## Windows operational upgrade (0.2.0)
The offline app has no chat or shared visit calendar; those are in the main authenticated Online app. The Windows offline client now uses the standard file chooser for local disks, USB and folders. It retains encrypted copies of newly saved or successfully decrypted/validated selected files in the current Windows user's local application data, without scanning disks or changing original files.

- Managed encrypted copies: `%LOCALAPPDATA%\ZDNP\Offline\records` (permanent retention from 0.3.1).
- Daily dated encrypted snapshot folders: `%LOCALAPPDATA%\ZDNP\Offline\backups` (30-day snapshot retention; originals are unaffected). Backup copies remain encrypted with their original passphrase; keep that passphrase separately. The backup is on the same machine, so copy encrypted backup folders to an approved separate drive for hardware-loss protection.
- A per-user Windows scheduled task runs daily at 17:30 local PC time, even when the app is closed if the user is signed in. A missed task catches up at the next app launch; the daily folder includes the actual completion time. Ensure the PC time zone is Europe/Skopje. When task registration fails, the UI warns and runs backup while the app is open.
- The status auto-refreshes every 5 seconds and has a manual refresh button. Uninstall removes the scheduled task, not encrypted data.
- CI produces `ZDNP-Offline-Setup.exe` and the existing portable client; install .NET Framework 4.8 first. Modern Inno Setup compatibility can differ from the Windows 7-compatible portable executable; use the portable build on Windows 7 SP1 if the installer is unsupported. Windows 7 remains out of support.

## Windows 0.3.0 installer

This installer keeps the previous AppId, installation path, encrypted envelope
format and local `%LOCALAPPDATA%\ZDNP\Offline` records/backups. Upgrade by closing
the app and running the new setup using the same Windows account; do not
uninstall first. The existing daily backup task is registered again in place.
The offline app remains a form/export tool; online profiles, analytics and
realization confirmations require the online e-PODNESOCI client and Worker.
The portable variant is upgraded by replacing the program files after closing
the app, not the encrypted records. Take a backup before updating.

## 0.3.1 permanent local archive

Encrypted managed records are no longer deleted automatically. Existing dated backup folders are checked for missing managed records before the 30-day snapshot rotation; original files are never modified. Keep the original passphrases. Both new source roles are accepted by the upload client.

## 0.3.2 purpose-based requests

The Windows and mobile offline forms require the same structured purpose and
item/quantity fields as Online. The encrypted V1 format remains unchanged. Old
files can be decrypted and uploaded; old visit flags are recognized and other
legacy files require an explicit item/other choice at import. The original
encrypted file, passphrase and offline ID are preserved. Existing program IDs
and local archive directories remain unchanged.

### 0.3.3 Windows

Close/minimize to the tray, open or exit from its menu, and optionally disable
start with Windows. Connect using the upload tab's account credentials to receive
generic notifications while online. A valid saved session is DPAPI-encrypted for
the current Windows user; passwords are never saved. Expired sessions require
sign-in again. Offline entry and daily 17:30 backup do not require Internet.

Exit the background client before installing a new version. Setup verifies a
backup of the previous application and managed offline data under
`%LOCALAPPDATA%\ZDNP\UpgradeBackups\Offline`. Original user-selected disks/USB
files and permanent managed records are not deleted. Verified snapshots remain
after uninstall; separate daily snapshot retention is unchanged.
