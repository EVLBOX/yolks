#!/bin/bash
#
# EVLBOX Hytale entrypoint.
#
# Runs before the egg's startup command: it installs or updates the Hytale
# server with Hytale's downloader, then hands the startup to /java.sh (the
# java_25 yolk's entrypoint). The version-file approach started from
# pterodactyl/yolks games/hytale/entrypoint.sh, MIT License: see
# licenses/pterodactyl-yolks.txt (in the image: /opt/evlbox/licenses/).
#
# What it does differently from that script, and why (README.md has more):
#
#   * A failed update check or download never stops a server that is already
#     installed: it starts the installed version and says why in the console.
#     Upstream ran under `set -e`, so any Hytale API error at boot crashed the
#     server, and Wings gives up after two quick crashes.
#   * An expired downloader login (oauth2 "invalid_grant") is named, with the
#     fix. Upstream crashed on it at every start.
#   * The version check has a time limit and is skipped when no downloader
#     login is saved, because the downloader would wait for a sign-in instead.
#   * No third-party plugins are installed, and nothing is downloaded except
#     Hytale's own server files.
#
# No `set -e`: every failure is handled where it happens.

cd /home/container || exit 1

DL=./hytale-downloader/hytale-downloader-linux
CREDS=.hytale-downloader-credentials.json
PATCHLINE="${HYTALE_PATCHLINE:-release}"
CHECK_TIMEOUT="${EVLBOX_UPDATE_CHECK_TIMEOUT:-60}"
DOWNLOAD_TIMEOUT="${EVLBOX_DOWNLOAD_TIMEOUT:-1800}"

TMPD=$(mktemp -d 2>/dev/null) || { TMPD=/home/container/.evlbox-tmp; mkdir -p "$TMPD"; }
DL_OUT=$TMPD/out
DL_ERR=$TMPD/err
DL_LOG=$TMPD/log
: > "$DL_LOG"
trap 'rm -rf "$TMPD"' EXIT

say()  { printf '\033[1m\033[36m[EVLBOX]\033[0m %s\n' "$*"; }
warn() { printf '\033[1m\033[33m[EVLBOX]\033[0m %s\n' "$*"; }
fail() { printf '\033[1m\033[31m[EVLBOX]\033[0m %s\n' "$*"; }

# The files the egg's startup command needs.
installed() { [[ -f Server/HytaleServer.jar && -e Assets.zip ]]; }

# Asks Hytale which server version is current on $PATCHLINE. Prints the
# version on success. The downloader prints the version alone on stdout;
# errors go to stderr, which is passed on to the console.
latest_version() {
    timeout "$CHECK_TIMEOUT" "$DL" -skip-update-check -patchline "$PATCHLINE" -print-version >"$DL_OUT" 2>"$DL_ERR"
    local rc=$?
    cat "$DL_ERR" >&2
    cat "$DL_ERR" >>"$DL_LOG"
    if [[ $rc -eq 124 ]]; then
        echo "Hytale's servers did not answer within ${CHECK_TIMEOUT} seconds." >>"$DL_LOG"
    fi
    local v
    v=$(grep -v '^[[:space:]]*$' "$DL_OUT" | tail -n 1 | tr -d '\r')
    [[ $rc -eq 0 && -n "$v" && "$v" != *[[:space:]]* ]] || return 1
    printf '%s\n' "$v"
}

# Downloads the server and unpacks it over the folder. Shown live, because on
# a first start the downloader prints a sign-in link and waits for it. $1 is a
# time limit in seconds, 0 for none.
download_server() {
    local limit=$1
    rm -f HytaleServer.zip
    if [[ $limit -gt 0 ]]; then
        timeout "$limit" "$DL" -patchline "$PATCHLINE" -download-path HytaleServer.zip 2>&1 | tee -a "$DL_LOG"
    else
        "$DL" -patchline "$PATCHLINE" -download-path HytaleServer.zip 2>&1 | tee -a "$DL_LOG"
    fi
    local rc=${PIPESTATUS[0]}
    if [[ $rc -eq 124 ]]; then
        echo "The download did not finish within ${limit} seconds." >>"$DL_LOG"
    fi
    if [[ $rc -ne 0 || ! -s HytaleServer.zip ]]; then
        rm -f HytaleServer.zip
        return 1
    fi
    say "Unpacking the Hytale server..."
    if ! unzip -oq HytaleServer.zip -d .; then
        echo "Could not unpack the download (is the disk full?)." >>"$DL_LOG"
        rm -f HytaleServer.zip
        return 1
    fi
    rm -f HytaleServer.zip
}

# Says, in plain words, why the last downloader call failed.
explain_failure() {
    if grep -q -e 'invalid_grant' -e 'error loading saved session' -e '401 Unauthorized' "$DL_LOG"; then
        warn "The saved Hytale downloader login has expired or is no longer valid."
        warn "To sign in again: in the Files tab delete '$CREDS' and the file named 'version',"
        warn "then start the server and open the sign-in link that appears here."
    elif grep -q 'did not answer within\|did not finish within' "$DL_LOG"; then
        warn "$(grep -h 'did not answer within\|did not finish within' "$DL_LOG" | tail -n 1)"
    elif grep -q 'Could not unpack' "$DL_LOG"; then
        warn "Could not unpack the download. Check the server has free disk space."
    else
        warn "Could not reach Hytale's servers."
    fi
}

if installed && [[ -s version ]]; then
    current=$(tr -d '\r\n' < version)

    if [[ ! -f "$CREDS" ]]; then
        warn "No saved Hytale downloader login, so the update check was skipped."
        warn "Starting the installed version ($current). To sign in and update, delete the file"
        warn "named 'version' in the Files tab and restart; a sign-in link will appear here."
    else
        say "Checking for a Hytale server update ($PATCHLINE)..."
        if latest=$(latest_version); then
            if [[ "$latest" == "$current" ]]; then
                say "Hytale server $current is up to date."
            else
                say "Updating the Hytale server from $current to $latest..."
                if download_server "$DOWNLOAD_TIMEOUT"; then
                    printf '%s\n' "$latest" > version
                    say "Updated to $latest."
                else
                    explain_failure
                    warn "The update failed. Starting the installed version ($current)."
                fi
            fi
        else
            explain_failure
            warn "Starting the installed version ($current) without updating. Players on a newer"
            warn "Hytale version may not be able to join until the server updates. Restart to try again."
        fi
    fi

else
    say "Downloading the Hytale server ($PATCHLINE)."
    say "If a link appears below, open it and sign in with the Hytale account that owns the game."
    if download_server 0; then
        if latest=$(latest_version); then
            printf '%s\n' "$latest" > version
            say "Installed Hytale server $latest."
        else
            # Without a recorded version the next start downloads again.
            rm -f version
            warn "Installed the Hytale server, but could not read its version. The next start downloads it again."
        fi
    elif installed; then
        explain_failure
        warn "The download failed. Starting the server files already in this folder."
    else
        explain_failure
        fail "The Hytale server is not installed yet, so it cannot start. Fix the problem above and start the server again."
        exit 1
    fi
fi

rm -rf "$TMPD"
trap - EXIT
exec /java.sh "$@"
