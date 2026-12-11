#!/bin/bash
#
# Tests for the EVLBOX Hytale entrypoint. Needs Docker; no Hytale account.
#
#   bash hytale/test/run-tests.sh
#       builds evlbox-hytale:test from hytale/ and runs every case against it
#   IMAGE=ghcr.io/evlbox/hytale:latest bash hytale/test/run-tests.sh
#       runs the cases against an image that is already built
#   REAL_DOWNLOADER=/path/to/hytale-downloader-linux-amd64 bash hytale/test/run-tests.sh
#       adds two cases with Hytale's real downloader: no network, and a
#       saved login Hytale rejects (this one talks to Hytale's login server)
#
# Each case is a throwaway server folder mounted at /home/container. A fake
# downloader (fake-downloader.sh) plays Hytale's part, and the egg's startup
# is replaced by `echo EVLBOX-TEST-BOOT`, so "the server started" means the
# entrypoint handed over to /java.sh.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
IMAGE=${IMAGE:-evlbox-hytale:test}
if [[ "$IMAGE" == "evlbox-hytale:test" ]]; then
    echo "Building $IMAGE..."
    docker build -q -t "$IMAGE" "$HERE/.." >/dev/null || { echo "build failed"; exit 1; }
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
FIX=$WORK/fixture
mkdir -p "$FIX"
python3 -I - "$FIX/HytaleServer.zip" <<'EOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("Server/HytaleServer.jar", "jar-v2\n")
    z.writestr("Assets.zip", "assets-v2\n")
EOF

passed=0
failed=0
check() {  # check <description> <command...>
    local d=$1; shift
    if "$@"; then echo "  ok   $d"; passed=$((passed + 1)); else echo "  FAIL $d"; failed=$((failed + 1)); fi
}
has()    { grep -qF -- "$1" <<<"$OUT"; }
hasnt()  { ! grep -qF -- "$1" <<<"$OUT"; }
booted() { has "EVLBOX-TEST-BOOT"; }
file_is() { [[ "$(cat "$S/$1" 2>/dev/null)" == "$2" ]]; }

# new_server [installed-version] [creds]
new_server() {
    S=$(mktemp -d "$WORK/srv.XXXXXX")
    mkdir -p "$S/hytale-downloader"
    cp "$HERE/fake-downloader.sh" "$S/hytale-downloader/hytale-downloader-linux"
    chmod +x "$S/hytale-downloader/hytale-downloader-linux"
    if [[ -n "${1:-}" ]]; then
        mkdir -p "$S/Server"
        echo "jar-$1" > "$S/Server/HytaleServer.jar"
        echo "assets-$1" > "$S/Assets.zip"
        echo "$1" > "$S/version"
    fi
    if [[ "${2:-}" == "creds" ]]; then
        echo '{}' > "$S/.hytale-downloader-credentials.json"
    fi
}

# boot [docker run args...]: starts the image on $S, sets OUT and RC.
boot() {
    OUT=$(docker run --rm --user "$(id -u):$(id -g)" \
        -v "$S:/home/container" -v "$FIX:/fixture:ro" \
        -e SERVER_PORT=5520 -e SERVER_MEMORY=4096 -e HYTALE_PATCHLINE=release \
        -e STARTUP='echo EVLBOX-TEST-BOOT' \
        "$@" "$IMAGE" 2>&1)
    RC=$?
}

echo "1. first start, download works"
new_server; boot -e FAKE_PROMPT=1 -e FAKE_VERSION=v2
check "sign-in link is shown live"            has "oauth2/device/verify"
check "server files unpacked"                 file_is Server/HytaleServer.jar jar-v2
check "version recorded"                      file_is version v2
check "zip removed"                           test ! -e "$S/HytaleServer.zip"
check "server started"                        booted

echo "2. first start, Hytale unreachable"
new_server; boot -e FAKE_DOWNLOAD=fail
check "stops with exit 1"                     test "$RC" -eq 1
check "says it is not installed yet"          has "not installed yet"
check "server not started"                    bash -c '! grep -qF EVLBOX-TEST-BOOT <<<"$0"' "$OUT"

echo "3. installed, up to date"
new_server v1 creds; boot -e FAKE_VERSION=v1
check "says up to date"                       has "Hytale server v1 is up to date."
check "stderr noise did not break the check"  hasnt "without updating"
check "no download"                           bash -c '! grep -q download-path "$0"' "$S/.fake-downloader-calls"
check "server started"                        booted

echo "4. installed, update available"
new_server v1 creds; boot -e FAKE_VERSION=v2
check "says it is updating"                   has "Updating the Hytale server from v1 to v2"
check "new files unpacked"                    file_is Server/HytaleServer.jar jar-v2
check "version recorded"                      file_is version v2
check "server started"                        booted

echo "5. installed, Hytale unreachable at boot (Wolfhound, 2026-11-12)"
new_server v1 creds; boot -e FAKE_CHECK=offline
check "names the problem"                     has "Could not reach Hytale's servers."
check "starts the installed version"          has "Starting the installed version (v1) without updating."
check "files untouched"                       file_is Server/HytaleServer.jar jar-v1
check "server started"                        booted

echo "6. installed, downloader login expired"
new_server v1 creds; boot -e FAKE_CHECK=expired
check "says the login expired"                has "login has expired"
check "gives the fix"                         has "delete '.hytale-downloader-credentials.json'"
check "server started"                        booted

echo "7. installed, update check hangs"
new_server v1 creds; boot -e FAKE_CHECK=hang -e EVLBOX_UPDATE_CHECK_TIMEOUT=3
check "gives up after the time limit"         has "did not answer within 3 seconds"
check "server started"                        booted

echo "8. installed, update found but download fails"
new_server v1 creds; boot -e FAKE_VERSION=v2 -e FAKE_DOWNLOAD=fail
check "says the update failed"                has "The update failed. Starting the installed version (v1)."
check "old files kept"                        file_is Server/HytaleServer.jar jar-v1
check "old version kept"                      file_is version v1
check "server started"                        booted

echo "9. installed, no saved downloader login"
new_server v1; boot -e FAKE_VERSION=v2
check "says the check was skipped"            has "update check was skipped"
check "downloader never ran"                  test ! -e "$S/.fake-downloader-calls"
check "server started"                        booted

echo "10. mods are the customer's"
new_server v1 creds; mkdir -p "$S/mods"; echo keep > "$S/mods/hytale-sourcequery.jar"; echo keep > "$S/mods/other.jar"
boot -e FAKE_VERSION=v1 -e INSTALL_SOURCEQUERY_PLUGIN=1
check "existing jars untouched"               bash -c '[[ "$(cat "$0/mods/hytale-sourcequery.jar" "$0/mods/other.jar")" == "keep
keep" ]]' "$S"
check "no plugin added"                       test "$(ls "$S/mods" | wc -l)" -eq 2
check "server started"                        booted

echo "11. nothing downloaded but Hytale's own files"
new_server v1 creds; boot --network none -e FAKE_VERSION=v1
check "starts with no network at all"         booted
check "no plugin folder created"              test ! -e "$S/mods"

if [[ -n "${REAL_DOWNLOADER:-}" ]]; then
    echo "12. real downloader, no network"
    new_server v1 creds
    cp "$REAL_DOWNLOADER" "$S/hytale-downloader/hytale-downloader-linux"
    boot --network none
    check "names the problem"                 has "Could not reach Hytale's servers."
    check "server started"                    booted

    echo "13. real downloader, saved login rejected by Hytale"
    new_server v1
    cp "$REAL_DOWNLOADER" "$S/hytale-downloader/hytale-downloader-linux"
    printf '%s' '{"access_token":"x","token_type":"Bearer","refresh_token":"bogus","expiry":"2020-01-01T00:00:00Z"}' \
        > "$S/.hytale-downloader-credentials.json"
    boot
    check "says the login expired"            has "login has expired"
    check "server started"                    booted
fi

echo
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
