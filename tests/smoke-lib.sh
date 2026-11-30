# shellcheck shell=bash
# Shared helpers for tests/smoke.sh. Source this file; don't run it.
#
# How it works: the image under test runs as a plain container (no published
# ports). Every request is made by a throwaway curl container that joins the
# app container's network namespace (--network container:<name>), so
# 127.0.0.1 inside it is the app. That works the same on a laptop and in
# Gitea Actions, where the job talks to the host's Docker daemon over a socket
# and can't reach the app container's IP directly.

set -euo pipefail

CURL_IMAGE="${CURL_IMAGE:-curlimages/curl:8.11.1}"
NAME="smoke-$(basename "$PWD" | tr '[:upper:]' '[:lower:]')-$$"
PASSED=0

pass() { PASSED=$((PASSED + 1)); printf '  ok   %s\n' "$*"; }
fail() { printf '  FAIL %s\n' "$*" >&2; exit 1; }

_cleanup() {
  local code=$?
  if [ "$code" -ne 0 ]; then
    echo "--- last 60 lines of container logs ---" >&2
    docker logs "$NAME" 2>&1 | tail -60 >&2 || true
  fi
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  [ "$code" -eq 0 ] && echo "smoke test passed: $PASSED checks"
  exit "$code"
}
trap _cleanup EXIT

# start_app <image> [extra docker run args...]
start_app() {
  local image=$1; shift
  docker pull -q "$CURL_IMAGE" >/dev/null
  docker run -d --name "$NAME" "$@" "$image" >/dev/null
  echo "started $image as $NAME"
}

# http <curl args...>: run curl inside the app's network namespace
http() { docker run --rm --network "container:$NAME" "$CURL_IMAGE" -sS --max-time 10 "$@"; }

# status <curl args...>: print just the HTTP status code (000 = no connection)
status() { http -o /dev/null -w '%{http_code}' "$@" 2>/dev/null || true; }

# wait_ready <url> [seconds]: poll until <url> answers 200
wait_ready() {
  local url=$1 secs=${2:-45} i
  for ((i = 0; i < secs; i++)); do
    if [ "$(docker inspect -f '{{.State.Running}}' "$NAME" 2>/dev/null)" != "true" ]; then
      fail "container exited during startup"
    fi
    [ "$(status "$url")" = "200" ] && { pass "ready: $url (${i}s)"; return 0; }
    sleep 1
  done
  fail "not ready after ${secs}s: $url"
}

# expect_status <code> <curl args...>
expect_status() {
  local want=$1; shift
  local got; got=$(status "$@")
  [ "$got" = "$want" ] || fail "expected HTTP $want, got $got: $*"
  pass "HTTP $want  $*"
}

# expect_body <grep -E pattern> <curl args...>: 2xx response whose body matches
expect_body() {
  local pattern=$1; shift
  local body; body=$(http -f "$@" 2>&1) || fail "request failed: $* -> $body"
  grep -Eq -- "$pattern" <<<"$body" || fail "body of $* did not match /$pattern/: ${body:0:300}"
  pass "body ~ /$pattern/  $*"
}
