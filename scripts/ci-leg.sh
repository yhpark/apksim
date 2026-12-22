#!/bin/bash
# One of ci.yml's `linux` legs: which checks share a runner. Each leg is a set of parts of scripts/ci-smoke.sh and
# scripts/ci-tests.sh, side by side where they do not compare times, and packed so that every leg takes about as long as
# the others (docs/internals/scripts-docs-ci.md "How long a pull request waits"). Every part must be in a leg:
# `scripts/ci-leg.sh --check` (a quick check) says which is not, and compares the legs with ci.yml's.
#   scripts/ci-leg.sh LEG [IMAGE]     app, serve, replay, crawl, suites or options; IMAGE defaults to apksim:ci
# The `testapp` artifact's APKs must be in place, adb on the PATH, and SHIPPED_IMAGE the image without filled caches.
set -euo pipefail
cd "$(dirname "$0")/.."
APKS=testapks/composeapp
smoke() {  # smoke PART...: ci-smoke.sh's parts, their files in smoke/ (the first PART's name)
  SMOKE_PARTS="$*" scripts/ci-smoke.sh "$IMAGE" $APKS/app/build/outputs/apk/debug/app-debug.apk "smoke/$1" \
    $APKS/uiserver/build/outputs/apk/debug/uiserver-debug.apk
}
tests() { scripts/ci-tests.sh "$IMAGE" "$@"; }  # tests PART...: ci-tests.sh's
replay() { smoke replay; }
evidence() {  # compares recorded pictures, which a full machine changes: once only the lane that ends lightest is left
  after_lanes smoke/replay replay-basic signin-scenes journey-skin bisect-snap
  smoke evidence
}
suites() { tests suites; }
device() { smoke device; }
leg() {
  case "$1" in
    app) smoke app; smoke timing ;;
    serve) smoke serve ;;
    replay) run_lanes replay::replay evidence::evidence ;;
    crawl) CRAWL_PARALLEL=4 smoke crawl ;;
    suites) tests observer; run_lanes suites::suites device::device ;;
    options) tests options ;;
    *) echo "ci-leg.sh: no leg '$1'" >&2; exit 2 ;;
  esac
}

if [[ "${1:-}" == --check ]]; then
  # What the legs reach, by running each with `smoke` and `tests` saying what they were asked for.
  legs="$(declare -f leg | sed -nE 's/^ +([a-z]+)\)$/\1/p' | sort)" missing=0
  covered="$(
    smoke() { printf '%s\n' "$@"; }
    tests() { printf '%s\n' "$@"; }
    after_lanes() { :; }
    run_lanes() { local lane; for lane in "$@"; do ${lane#*::}; done; }
    for l in $legs; do leg "$l"; done | sort -u)"
  parts="$(sed -nE 's/^if part ([a-z]+)( \|\| part ([a-z]+))?; then$/\1 \3/p' scripts/ci-smoke.sh)
    $(sed -nE 's/^    ([a-z|]+)\) "\$part".*/\1/p' scripts/ci-tests.sh | tr '|' ' ')"
  for p in $parts; do
    grep -qx "$p" <<<"$covered" || { echo "ci-leg.sh: no leg runs the part '$p' of ci-smoke.sh or ci-tests.sh" >&2; missing=1; }
  done
  matrix="$(sed -nE '/^  linux:$/,/^    steps:$/s/^ +leg: \[(.*)\]$/\1/p' .github/workflows/ci.yml | tr -d ' ' | tr ',' '\n' | sort)"
  [[ -n "$legs" && "$matrix" == "$legs" ]] \
    || { echo "ci-leg.sh: ci.yml runs the legs" $matrix "but there are" $legs >&2; missing=1; }
  # shellcheck disable=SC2086  # words
  [[ "$missing" == 0 ]] && echo "every part has a leg:" $parts
  exit "$missing"
fi
LEG="${1:?usage: scripts/ci-leg.sh LEG [IMAGE]}" IMAGE="${2:-apksim:ci}"
export SMOKE_MINIFIED=required SMOKE_WEBRTC=required GAPS_CHECK=strict
OUT=smoke; mkdir -p "$OUT"
rm -f "$OUT"/*/.lane-*-done
. scripts/ci-lanes.sh  # run_lanes
leg "$LEG"
