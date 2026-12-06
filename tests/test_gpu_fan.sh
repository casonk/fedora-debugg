#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
. "${SCRIPT_DIR}/assert.sh"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT
HELPER="${ROOT_DIR}/scripts/fedora-debugg-gpu-fan"
OUT="${TMP_DIR}/out.txt"
export FEDORA_DEBUGG_FAN_FAKE="${TMP_DIR}/card.json"
NOCONF=(--config /dev/null)

card() { printf '{"temp": %s, "fans": [{"speed": 0, "responsive": false}, {"speed": 66}]}' "$1" >"${FEDORA_DEBUGG_FAN_FAKE}"; }

# The curve: flat below the first point, linear between, full by the last.
[ "$("${HELPER}" "${NOCONF[@]}" curve --temp 30)" = 40 ]
[ "$("${HELPER}" "${NOCONF[@]}" curve --temp 55)" = 58 ]
[ "$("${HELPER}" "${NOCONF[@]}" curve --temp 90)" = 100 ]

# Curves that could let the card cook are refused.
printf 'GPU_FAN_CURVE="40:40,70:80"\n' >"${TMP_DIR}/slow.conf"
if "${HELPER}" --config "${TMP_DIR}/slow.conf" curve >"${OUT}" 2>&1; then
  echo "expected a curve that never reaches 100% to be rejected" >&2; exit 1
fi
assert_contains "${OUT}" "must reach 100 % by 80 C"
printf 'GPU_FAN_CURVE="40:20,75:100"\n' >"${TMP_DIR}/low.conf"
if "${HELPER}" --config "${TMP_DIR}/low.conf" curve >"${OUT}" 2>&1; then
  echo "expected a speed below the card's minimum to be rejected" >&2; exit 1
fi

# status says which fan does not turn.
card 70
"${HELPER}" status >"${OUT}"
assert_contains "${OUT}" "GPU 70 C"
assert_contains "${OUT}" "fan 0: 0% (target 30%), 0 RPM, driver control  <- reports no rotation"
assert_contains "${OUT}" "fan 1: 66%"

# run --once holds every fan at the curve's speed for that temperature.
"${HELPER}" "${NOCONF[@]}" run --once >"${OUT}"
assert_contains "${OUT}" "70 C: fans driver -> 85%"
python3 - "${FEDORA_DEBUGG_FAN_FAKE}" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert [f["speed"] for f in data["fans"]] == [85, 85], data
assert all(f["policy"] == 1 for f in data["fans"])
PY

# restore hands them back; test finds the fan that does not turn, and leaves none held.
"${HELPER}" restore >"${OUT}"
assert_contains "${OUT}" "the driver controls the fans again"
card 50
if "${HELPER}" test --seconds 0 >"${OUT}" 2>&1; then
  echo "expected the test to fail for a fan that does not turn" >&2; exit 1
fi
assert_contains "${OUT}" "fan 0: 0 RPM before, 0 RPM at 100% -> DOES NOT TURN"
assert_contains "${OUT}" "fan 1: 1650 RPM before, 2500 RPM at 100% -> turns"
python3 - "${FEDORA_DEBUGG_FAN_FAKE}" <<'PY'
import json, sys
assert all(f["policy"] == 0 for f in json.load(open(sys.argv[1]))["fans"])
PY
