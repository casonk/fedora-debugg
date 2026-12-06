#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
. "${SCRIPT_DIR}/assert.sh"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT
ALT="${TMP_DIR}/root"
OUT="${TMP_DIR}/out.txt"
INSTALLER="${ROOT_DIR}/scripts/install_gpu_fan.sh"
UNIT="${ALT}/etc/systemd/system/fedora-debugg-gpu-fan.service"
CONF="${ALT}/etc/fedora-debugg/gpu-fan.conf"
HELPER="${ALT}/usr/local/sbin/fedora-debugg-gpu-fan"

"${INSTALLER}" --root "${ALT}" >"${OUT}"
assert_file_exists "${UNIT}"
assert_file_exists "${HELPER}"
assert_contains "${UNIT}" "ExecStopPost=/usr/local/sbin/fedora-debugg-gpu-fan restore"
assert_contains "${UNIT}" "Restart=on-failure"
assert_contains "${CONF}" 'GPU_FAN_CURVE="40:40,50:50,60:65,65:75,70:85,75:100"'
assert_contains "${OUT}" "Skipped systemctl for alternate root"

# A new curve is kept on the next run; a bad one is refused and changes nothing.
"${INSTALLER}" --root "${ALT}" --curve "35:35,60:70,72:100" >"${OUT}"
assert_contains "${CONF}" 'GPU_FAN_CURVE="35:35,60:70,72:100"'
"${INSTALLER}" --root "${ALT}" >"${OUT}"
assert_contains "${CONF}" 'GPU_FAN_CURVE="35:35,60:70,72:100"'
if "${INSTALLER}" --root "${ALT}" --curve "40:40,70:80" >"${OUT}" 2>&1; then
  echo "expected a curve that never reaches 100% to be rejected" >&2; exit 1
fi
assert_contains "${CONF}" 'GPU_FAN_CURVE="35:35,60:70,72:100"'

# --dry-run writes nothing.
DRY="${TMP_DIR}/dry"
"${INSTALLER}" --root "${DRY}" --dry-run >"${OUT}"
assert_contains "${OUT}" "[dry-run] install"
assert_file_not_exists "${DRY}/etc/fedora-debugg/gpu-fan.conf"

"${INSTALLER}" --root "${ALT}" --uninstall >"${OUT}"
assert_file_not_exists "${UNIT}"
assert_file_not_exists "${CONF}"
assert_file_not_exists "${HELPER}"
