#!/bin/bash
# Stand-in for hytale-downloader-linux, for test/run-tests.sh.
#
#   FAKE_CHECK     ok | offline | expired | hang      (-print-version)
#   FAKE_VERSION   version printed by a successful check
#   FAKE_DOWNLOAD  ok | fail                          (-download-path)
#   FAKE_PROMPT    1 prints the sign-in lines before a download
#
# Every call is appended to .fake-downloader-calls, so a test can tell whether
# the entrypoint ran the downloader at all.

echo "$*" >> /home/container/.fake-downloader-calls

case " $* " in
*" -print-version "*)
    # Real downloads log this kind of noise on stderr; the entrypoint must
    # read the version from stdout only.
    echo "2026/12/11 12:00:00 deprecated: golang.org/x/oauth2: Transport.CancelRequest no longer does anything; use contexts" >&2
    case "${FAKE_CHECK:-ok}" in
    ok)      echo "${FAKE_VERSION:-v1}" ;;
    offline) echo '2026/12/11 12:00:01 error printing version: error fetching server manifest: could not get signed URL for manifest: could not get signed URL: Get "https://account-data.hytale.com/game-assets/version/release.json": dial tcp: lookup account-data.hytale.com: no such host' >&2; exit 1 ;;
    expired) echo '2026/12/11 12:00:01 error printing version: error fetching server manifest: could not get signed URL for manifest: could not get signed URL: Get "https://account-data.hytale.com/game-assets/version/release.json": oauth2: "invalid_grant" "The provided authorization grant is invalid"' >&2; exit 1 ;;
    hang)    sleep 600 ;;
    esac
    ;;
*" -download-path "*)
    [[ "${FAKE_PROMPT}" == "1" ]] && printf 'Please visit the following URL to authenticate:\nhttps://oauth.accounts.hytale.com/oauth2/device/verify?user_code=TEST\n'
    if [[ "${FAKE_DOWNLOAD:-ok}" == "ok" ]]; then
        dest=""; prev=""
        for a in "$@"; do [[ "$prev" == "-download-path" ]] && dest="$a"; prev="$a"; done
        cp /fixture/HytaleServer.zip "$dest"
        echo "downloaded"
    else
        echo '2026/12/11 12:00:02 error fetching manifest: could not get signed URL for manifest: net/http: request canceled while waiting for connection' >&2
        exit 1
    fi
    ;;
esac
