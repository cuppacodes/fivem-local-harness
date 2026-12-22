#!/usr/bin/env bash
# txAdmin from a shell: txa.sh <action> [parameter]
#   actions: restart_res | start_res | stop_res | ensure_res | refresh_res | admin_broadcast | kick_all ...
#   server_restart | server_stop | server_start: the whole FXServer (txAdmin controls; maps need it to load properly)
# Login from $TXA_CRED_DIR/txadmin.local (line 1 user, line 2 password): set TXA_CRED_DIR to a mounted encrypted volume; unset it
# falls back to ~/.claude, where no plain-text login belongs. Never in this repo. TXA_URL overrides the panel.
# The session (cookie jar + CSRF token) is kept in $TXA_CRED_DIR/txadmin.session.* and reused: txAdmin blocks logins for
# 15 minutes after a handful in a row, so logging in per call locked us out mid-install. A dead session logs in again.
set -euo pipefail
case "${1:-}" in ""|-h|--help) sed -n 2,8p "$0"; exit 2 ;; esac
URL="${TXA_URL:-http://localhost:40120}"
CRED_DIR="${TXA_CRED_DIR:-$HOME/.claude}"   # where the login and the session live (a mounted encrypted volume, say)
CRED="$CRED_DIR/txadmin.local"
JAR="$CRED_DIR/txadmin.session.jar"; TOK="$CRED_DIR/txadmin.session.csrf"

login() {
  local U P LOGIN CODE
  [ -r "$CRED" ] || { echo "no txAdmin login at $CRED (mount the secrets volume, or set TXA_CRED_DIR)" >&2; exit 1; }
  U="$(sed -n 1p "$CRED" | tr -d '\r')"; P="$(sed -n 2p "$CRED" | tr -d '\r')"
  LOGIN="$(curl -s -w '\n%{http_code}' -c "$JAR" -H 'Content-Type: application/json' \
    --data-binary "$(printf '{"username":"%s","password":"%s"}' "$U" "$P")" "$URL/auth/password" || true)"
  CODE="${LOGIN##*$'\n'}"
  printf '%s' "$LOGIN" | sed -n 's/.*"csrfToken":"\([^"]*\)".*/\1/p' > "$TOK"
  [ -s "$TOK" ] || { rm -f "$TOK"; echo "txAdmin login failed (HTTP $CODE; 000 = no answer): wrong login, or locked for 15 minutes after several tries" >&2; exit 1; }   # never print the answer: it can hold session values
}

case "$1" in
  server_*) BODY="$(printf '{"action":"%s"}' "${1#server_}")"; EP=controls ;;
  *) BODY="$(printf '{"action":"%s","parameter":"%s"}' "$1" "${2:-}")"; EP=commands ;;
esac
send() {
  curl -s -w '\n%{http_code}' -b "$JAR" -H 'Content-Type: application/json' -H "x-txadmin-csrftoken: $(cat "$TOK")" \
    --data-binary "$BODY" "$URL/fxserver/$EP"
}
[ -s "$TOK" ] && [ -s "$JAR" ] || login
OUT="$(send)"
if [ "${OUT##*$'\n'}" != 200 ] || printf '%s' "${OUT%$'\n'*}" | grep -qiE '"logout"|csrf|unauthori[sz]ed|not logged'; then
  login
  OUT="$(send)"
fi
printf '%s\n' "${OUT%$'\n'*}"
