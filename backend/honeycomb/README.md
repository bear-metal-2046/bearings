# Honeycomb

Bearings's backend written with Dart Frog. Stores Grove entities, revisions, audit history, and offline mutation receipts in SQLite, serving data over `/api/grove/ws`.

## Local development

Run `dart pub get` from the repository root and make sure system SQLite is installed (`libsqlite3-dev` on Debian/Ubuntu). Install the Dart Frog CLI (`dart pub global activate dart_frog_cli`) and run `dart_frog dev` inside `backend/honeycomb`. The root route (`/`) is a health check.

## Deploy to Ubuntu VM

From a Linux x64 checkout with Flutter/Dart on `PATH`:

```sh
INSTANCE=prod ./backend/honeycomb/deploy/deploy.sh honeycomb [honeycomb.example.org]
```

Pass `--uploaded` if you already copied the compiled bundle to `~/bundle` on the VM.

- First install opens `/etc/honeycomb.env`, creates the `honeycomb` systemd service, and configures Caddy when a hostname is provided (requires inbound HTTP/HTTPS).
- Routine updates build, upload, switch `/opt/honeycomb/current`, restart the service, and roll back automatically if the Grove WebSocket health check fails.
- SQLite lives at `/var/lib/honeycomb/honeycomb.sqlite` outside the release directory. Run a single Honeycomb process per SQLite database, and configure off-VM backups before live events.

### SQLite backups

Local snapshots live in `/var/backups/honeycomb/`. The `hourly/` directory retains 24 hours, and `daily/` retains 14 days. The daily timer runs at 00:05 UTC. The `deployment/` directory retains the latest 10 pre-deployment snapshots. An update stops before switching releases if its snapshot fails.

Check the timers with `systemctl list-timers 'honeycomb-backup-*'` and backup logs with `sudo journalctl -u 'honeycomb-backup@*'`. To take an on-demand snapshot in the daily tier, run `sudo systemctl start honeycomb-backup@daily.service`.

To inspect a backup, copy the `.sqlite` snapshot to a private temporary directory and run `sqlite3 -readonly /path/to/copied.sqlite 'PRAGMA quick_check;'`. To restore to the live path, stop Honeycomb first, move the current database and any `-wal` and `-shm` sidecar files aside, and install the selected snapshot at `HONEYCOMB_DATABASE` with owner and group `honeycomb` and mode `0600`. Start Honeycomb and verify the API before removing the old files.

### PR previews (one-time setup)

- Use the existing production hostname (defaults to `bearings-honeycomb.westus2.cloudapp.azure.com`) as `BASE_DOMAIN` and put the same lowercase hostname in root-owned `/etc/honeycomb-preview-domain`. Preview URLs are `https://<base-domain>/pr-N/api/`; no extra DNS records or certificates are required. The installer adds path routes to the generated production Caddy site, preserving its existing fallback to port 8080. It refuses unexpected site layouts or legacy top-level preview imports for manual review.
- Set up dev with a separate Auth0 test tenant. In `/etc/honeycomb-dev.env`, set plain, nonempty `AUTH0_ISSUER` (HTTPS, trailing slash), `AUTH0_AUDIENCE`, and `HONEYCOMB_BOOTSTRAP_SUBJECT`. PRs inherit only these three settings; each gets an empty local database. Ensure curl, sqlite3, Caddy (running), Python 3 and sudo are installed on the VM.
- Create the dedicated SSH login `honeycomb-preview`. Manually install the reviewed `install.sh`, `remove.sh`, `preview-common.sh`, `preview-command.sh`, and `preview-ssh.sh` under root-owned, non-writable `/usr/local/libexec/honeycomb-preview/` (scripts mode 0755). Install the reviewed `honeycomb-preview.sudoers` using visudo under `/etc/sudoers.d/honeycomb-preview` (mode 0440, sudo 1.9.10+). Set the dedicated public key's authorized_keys options to `restrict,command="/usr/local/libexec/honeycomb-preview/preview-ssh.sh"`; allow no other SSH access or sudo privileges for this account.
- Create the GitHub environment `honeycomb-preview`, restrict access to trusted contributors/branches, and configure its secrets `SSH_KEY`, `SSH_HOST`, `SSH_USER` (the dedicated login), and `SSH_KNOWN_HOSTS` (verified VM host key). Set repository variable `BASE_DOMAIN` to match the server. Review changes to the preview workflow and server scripts before enabling access.

Same-repo PRs touching Honeycomb get a preview URL in a maintained PR comment. Closing a PR removes its instance. At most five previews can exist at once. Preview bundles run as dedicated unprivileged system users on the **production VM**; the forced command limits privileged operations but does not turn arbitrary PR code into trusted code. Auth0 verification requires network access; PR code could still make network calls, contact local services or exhaust shared VM resources. Path previews also share production's browser origin, so untrusted preview responses may access same-origin data and APIs. Use only trusted PRs and test credentials; use a separate preview VM and origin for stronger isolation.

## Configuration

| Variable | Purpose |
| --- | --- |
| `AUTH0_ISSUER` | Auth0 tenant HTTPS issuer (including trailing slash). |
| `AUTH0_AUDIENCE` | Auth0 API audience used by Bearings clients. |
| `HONEYCOMB_DATABASE` | Writable SQLite file path on persistent storage. |
| `HONEYCOMB_BOOTSTRAP_SUBJECT` | Exact Auth0 `sub` of the initial administrator (remove once a durable admin role is assigned in Beariscope). |
| `TBA_API_KEY` | The Blue Alliance v3 read key for competition imports and historical lookups. |
| `NEXUS_API_KEY` | FRC Nexus API key for event discovery, live status, and pit layouts. |
| `NEXUS_WEBHOOK_TOKEN` | Secret token from the Nexus dashboard to authenticate incoming webhooks (`Nexus-Token` header). |
| `AUTH0_MANAGEMENT_CLIENT_ID` / `AUTH0_MANAGEMENT_CLIENT_SECRET` | Auth0 M2M client with `read:users`, `update:users`, `delete:users` for directory sync, profile updates, password resets, and deletion. |
| `AUTH0_WEBHOOK_TOKEN` | Bearer token for the optional Auth0 Event Streams webhook. |
| `HONEYCOMB_PUBLIC_API_URL` | Public HTTPS base URL ending in `/api/` for profile photo URLs. |
| `BEARIMETRIC_AUTH0_CLIENT_ID` / `BEARIMETRIC_AUTH0_CLIENT_SECRET` | Separate Auth0 M2M credentials returned to authorized device provisioners (`device.provision`). |

Build apps against a non-default server with `--dart-define=HONEYCOMB_URL=https://your-honeycomb.example` (or override it in Beariscope's Server Connection settings). The endpoint must support WebSocket upgrades.

## Roles and permissions

- First-time users can view their own profile; assign roles in Beariscope's **Users & Roles**.
- Bearimetric devices appear under their Auth0 machine subject after first connection and need `gamepack.read`, `gamepack.report.submit`, `scouting.scout.read`, and `external.read`.
- GamePack permissions: `gamepack.read`, `gamepack.manage`, `gamepack.report.read`, `gamepack.report.submit`, `gamepack.report.correct`.

## Webhooks and external imports

- **Auth0 Event Streams (optional):** Point a Bearer Token webhook at `https://<honeycomb-host>/api/auth0/webhook` using `AUTH0_WEBHOOK_TOKEN`, subscribed to `user.created`, `user.updated`, and `user.deleted`. Directory sync also reconciles every 5 minutes without a webhook.
- **FRC Nexus:** Register `https://<honeycomb-host>/api/nexus/webhook` in the [Nexus API dashboard](https://frc.nexus/api) for **All events (excluding demos)** and **Live event status**.
- **The Blue Alliance:** Starts importing automatically from 2026 forward when `TBA_API_KEY` is set, resuming from checkpoints on restart. Competition data is powered by [The Blue Alliance](https://www.thebluealliance.com/).
