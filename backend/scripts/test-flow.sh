#!/usr/bin/env bash
# Manual end-to-end test of the deployed Worker: /login -> /callback -> /token -> /refresh.
# Plays the part of the app. Prints statuses, field names and lengths, never token values.
# Run it in your own terminal (it asks you to paste a URL):  bash backend/scripts/test-flow.sh
set -euo pipefail
BASE=${BASE:-https://swiftly-companion.maximeturgeon.workers.dev}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT # the tokens only ever live in this folder, deleted on exit

b64url() { base64 | tr '+/' '-_' | tr -d '=\n'; }

# POST <path> <json body>: saves the response in $tmp/body and prints the HTTP status
post() { curl -s -o "$tmp/body" -w '%{http_code}' -X POST "$BASE$1" -H 'content-type: application/json' --data-binary @- <<<"$2"; }

# JSON bodies built by jq, so a value can never break the JSON
token_body() { jq -nc --arg otc "$1" --arg verifier "$2" '{otc: $otc, verifier: $verifier}'; }
refresh_body() { jq -nc --arg t "$1" '{refresh_token: $t}'; }

# The token fields with their type and length instead of their value
shape() { jq -c 'with_entries(.value |= (if type == "string" then "string(\(length))" else . end))' "$tmp/body"; }

check() { # check <name> <expected status> <actual status>
	if [ "$2" = "$3" ]; then echo "  ok    $1 -> $3"; else echo "  FAIL  $1 -> $3 (expected $2): $(cat "$tmp/body")"; fi
}

# What the app does before opening the browser
verifier=$(openssl rand 32 | b64url)
challenge=$(printf %s "$verifier" | openssl dgst -sha256 -binary | b64url)

echo "1. Open this URL in your browser and log in:"
echo "   $BASE/login?challenge=$challenge"
echo "2. Open the dev console, copy the swiftlycompanion42://callback?... URL it shows,"
echo "   and paste it here within 60 s (the paste stays hidden):"
read -r -s cb
echo

# Keep only base64url characters after otc=, so quotes or text the browser adds around the URL are dropped
otc=$(grep -o 'otc=[A-Za-z0-9_-]*' <<<"$cb" | head -1 | cut -d= -f2 || true)
if [ -z "$otc" ]; then
	echo "No otc in that URL. It says: $(sed -n 's/.*[?&]\(error=[^&]*\).*/\1/p' <<<"$cb")"
	exit 1
fi

echo "/token"
other=$(openssl rand 32 | b64url)
check "wrong verifier" 401 "$(post /token "$(token_body "$otc" "$other")")"
status=$(post /token "$(token_body "$otc" "$verifier")")
check "right verifier" 200 "$status"
[ "$status" = 200 ] || { echo "Stopping: no tokens, so the steps below can't run."; exit 1; }
echo "        fields: $(shape)"
cp "$tmp/body" "$tmp/first"
check "same otc again (allowed until it expires)" 200 "$(post /token "$(token_body "$otc" "$verifier")")"

access=$(jq -r .access_token "$tmp/first")
old_refresh=$(jq -r .refresh_token "$tmp/first")

echo "42 API"
status=$(curl -s -o "$tmp/body" -w '%{http_code}' -H "Authorization: Bearer $access" https://api.intra.42.fr/v2/me)
check "GET /v2/me with the access token" 200 "$status"

echo "/refresh"
check "refresh" 200 "$(post /refresh "$(refresh_body "$old_refresh")")"
echo "        fields: $(shape)"
[ "$(jq -r .access_token "$tmp/body")" != "$access" ] && echo "        new access token: yes" || echo "        new access token: no"
[ "$(jq -r .refresh_token "$tmp/body")" != "$old_refresh" ] && echo "        new refresh token: yes" || echo "        new refresh token: no"

# Does 42 cancel a refresh token once it has been used? This decides whether the app must save the new one.
status=$(post /refresh "$(refresh_body "$old_refresh")")
echo "  info  old refresh token reused -> $status $(cat "$tmp/body")"
