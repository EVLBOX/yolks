# hytale

Runtime image for the EVLBOX Hytale egg (Nitro Panel egg 180, "Hytale Official").
The egg's source is in the eggs repo, `hytale/`.

```
ghcr.io/evlbox/hytale:latest
```

The `java_25` yolk, with its entrypoint kept as `/java.sh`, and our own `/entrypoint.sh`,
which runs first. It installs or updates the Hytale server with Hytale's downloader, then
hands the egg's startup command to `/java.sh`. It replaces Pterodactyl's
`ghcr.io/pterodactyl/games:hytale`.

## What differs from Pterodactyl's image

| | Pterodactyl's image | This image |
|---|---|---|
| Hytale unreachable at boot | crashes (`set -e`); Wings gives up after two quick crashes | starts the installed version and says why |
| Downloader login expired (`invalid_grant`) | crashes on every start | starts the installed version and explains how to sign in again |
| Update check hangs | waits indefinitely | gives up after 60 s (`EVLBOX_UPDATE_CHECK_TIMEOUT`) |
| No downloader login saved | the check waits for a sign-in | skips the check and says how to sign in |
| Download fails mid-update | crashes | keeps the installed version |
| Third-party plugin | installs physgun's Source Query plugin, newest GitHub release, on every boot (default on) | none; `mods/` is left to the customer |
| Hytale provider-program token paths (`HYTALE_SERVER_SESSION_TOKEN`, `HytaleMount/`) | present | removed: no EVLBOX egg sets them |

A first start with nothing installed still needs the download, so if that fails the
server stops with a message. That is the only case that exits.

The crash case happened on 2026-11-12: after the Wolfhound power cut, server 8e823a2c
could not reach `account-data.hytale.com` at boot and stayed down until someone
pressed Start.

## Downloader facts (checked 2026-12-11, hytale-downloader 2026.05.13)

- Saves its login to `.hytale-downloader-credentials.json` in the working directory
  (`/home/container`).
- No network: exits 1 at once.
- No saved login: prints a sign-in link and waits until it is approved.
- Expired, revoked or unreadable login: exits 1 at once with `oauth2: "invalid_grant"`
  (or `error loading saved session`). It does **not** offer a new sign-in; the file
  has to be deleted first.
- `-print-version` prints only the version on stdout; logs go to stderr.

## Licences

This image redistributes no Hytale files. The downloader is fetched by the egg's
install script from `downloader.hytale.com`, and the server is downloaded on first
start with the customer's own Hytale account.

| Part | Source | Licence |
|---|---|---|
| Base image and `/java.sh` | `ghcr.io/pterodactyl/yolks:java_25` | MIT (header in `/java.sh`) |
| `entrypoint.sh` | ours; its version-file approach started from pterodactyl/yolks `games/hytale/entrypoint.sh` | MIT, `licenses/pterodactyl-yolks.txt` |

The licence text is also in the image at `/opt/evlbox/licenses/`.

## Testing

```bash
bash hytale/test/run-tests.sh
REAL_DOWNLOADER=/path/to/hytale-downloader-linux-amd64 bash hytale/test/run-tests.sh
```

Needs Docker; no Hytale account. A fake downloader plays every case (first install,
up to date, update, unreachable, expired login, hang, failed download, no login), and
two more check the image adds nothing to `mods/` and needs no network of its own. With `REAL_DOWNLOADER`, two more cases run Hytale's real
downloader: without a network, and with a saved login Hytale rejects.
