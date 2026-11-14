#!/usr/bin/env bash
# Smoke test for a built the-watcher image: UI and the read-only status API.
# Doesn't assert any site is up: CI may have no internet and no NET_RAW.
# Usage: tests/smoke.sh <image>
cd "$(dirname "$0")/.." && source tests/smoke-lib.sh
IMAGE=${1:?usage: tests/smoke.sh <image>}
B=http://127.0.0.1:3000

start_app "$IMAGE"
wait_ready "$B/api/summary"

expect_body '<html|<!DOCTYPE' "$B/"
expect_body '^\{' "$B/api/summary"
expect_body 'www\.google\.com' "$B/api/status"
expect_status 200 "$B/api/status/www.google.com"
expect_status 404 "$B/api/status/not-a-watched-host.example"
expect_status 200 "$B/api/incidents"
