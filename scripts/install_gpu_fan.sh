#!/usr/bin/env bash
set -euo pipefail
PATH=/usr/sbin:/usr/bin:/sbin:/bin

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

ROOT_PREFIX=""
CURVE=""
UNINSTALL=0
DRY_RUN=0
RUN_TEST=0
UNIT_NAME="fedora-debugg-gpu-fan.service"
CONF_PATH="/etc/fedora-debugg/gpu-fan.conf"
HELPER_PATH="/usr/local/sbin/fedora-debugg-gpu-fan"

usage() {
  cat <<'USAGE'
Usage: sudo ./scripts/install_gpu_fan.sh [--curve <T:S,...>] [--test] [--dry-run] [--root <path>] [--uninstall]

Install a service that holds the NVIDIA GPU fans to a temperature curve, so they
speed up earlier than the driver's own control does. The helper is copied
root-owned to /usr/local/sbin; the curve lives in /etc/fedora-debugg/gpu-fan.conf.
Stopping the service, or any crash, hands the fans back to the driver.

Options:
  --curve <list>  Temperature:speed points, e.g. 40:40,50:50,60:65,65:75,70:85,75:100
                  (default: keep the configured curve, else that one). It must
                  reach 100% by 80 C.
  --test          Do not install: stop the service, spin each fan up alone and
                  report whether it turns, then start the service again.
  --dry-run       Check everything and print what would change; change nothing.
  --root <path>   Install into an alternate root and skip systemctl and the card.
  --uninstall     Stop and remove the service, helper and config; the driver
                  takes the fans back.
  --help          Show this help message.
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --curve) [ $# -ge 2 ] || { echo "Missing value for --curve" >&2; exit 1; }; CURVE="$2"; shift 2 ;;
    --root) [ $# -ge 2 ] || { echo "Missing value for --root" >&2; exit 1; }; ROOT_PREFIX="${2%/}"; shift 2 ;;
    --uninstall) UNINSTALL=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --test) RUN_TEST=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

unit_target="${ROOT_PREFIX}/etc/systemd/system/${UNIT_NAME}"
conf_target="${ROOT_PREFIX}${CONF_PATH}"
helper_target="${ROOT_PREFIX}${HELPER_PATH}"
source_unit="${ROOT_DIR}/config/gpu-fan/${UNIT_NAME}"
source_helper="${ROOT_DIR}/scripts/fedora-debugg-gpu-fan"

if [ -z "${ROOT_PREFIX}" ] && [ "${EUID}" -ne 0 ] && [ "${DRY_RUN}" -eq 0 ]; then
  echo "Run this installer with sudo: it writes systemd units and controls the fans." >&2
  exit 1
fi

act() {
  if [ "${DRY_RUN}" -eq 1 ]; then echo "[dry-run] $*"; else "$@"; fi
}

live() { [ -z "${ROOT_PREFIX}" ]; }

if [ "${UNINSTALL}" -eq 1 ]; then
  if live; then
    act systemctl disable --now "${UNIT_NAME}" 2>/dev/null || true
    [ -x "${helper_target}" ] && act "${helper_target}" restore || true
  fi
  act rm -f "${unit_target}" "${conf_target}" "${helper_target}"
  live && act systemctl daemon-reload
  echo "Removed the GPU fan service; the driver controls the fans."
  exit 0
fi

# Preconditions first, so a failure changes nothing.
command -v python3 >/dev/null || { echo "python3 is required." >&2; exit 1; }
[ -f "${source_unit}" ] && [ -f "${source_helper}" ] || { echo "The checkout is missing config/gpu-fan or the helper." >&2; exit 1; }
if live; then
  command -v nvidia-smi >/dev/null || { echo "nvidia-smi was not found: no NVIDIA driver." >&2; exit 1; }
  python3 "${source_helper}" status >/dev/null || { echo "The helper cannot read the fans (see the error above)." >&2; exit 1; }
fi

if [ "${RUN_TEST}" -eq 1 ]; then
  live || { echo "--test needs the real card; do not combine it with --root." >&2; exit 1; }
  resume=0
  if systemctl is-active --quiet "${UNIT_NAME}"; then
    resume=1
    act systemctl stop "${UNIT_NAME}"
  fi
  rc=0
  if [ "${DRY_RUN}" -eq 1 ]; then
    echo "[dry-run] ${source_helper} test"
  else
    python3 "${source_helper}" test || rc=$?
  fi
  [ "${resume}" -eq 0 ] || act systemctl start "${UNIT_NAME}"
  exit "${rc}"
fi

if [ -z "${CURVE}" ] && [ -f "${conf_target}" ]; then
  CURVE="$(sed -n 's/^GPU_FAN_CURVE=//p' "${conf_target}" | tr -d '"')"
fi
if [ -n "${CURVE}" ]; then
  python3 "${source_helper}" --config /dev/null curve >/dev/null  # the default parses
  tmp="$(mktemp)"
  printf 'GPU_FAN_CURVE="%s"\n' "${CURVE}" >"${tmp}"
  python3 "${source_helper}" --config "${tmp}" curve >/dev/null || { rm -f "${tmp}"; exit 1; }
  rm -f "${tmp}"
fi
CURVE="${CURVE:-$(python3 "${source_helper}" --config /dev/null curve)}"

echo "Curve: ${CURVE}"
act install -D -m 0755 "${source_helper}" "${helper_target}"
act install -D -m 0644 "${source_unit}" "${unit_target}"
if [ "${DRY_RUN}" -eq 0 ]; then
  install -d -m 0755 "$(dirname "${conf_target}")"
  printf '# Written by fedora-debugg scripts/install_gpu_fan.sh\nGPU_FAN_CURVE="%s"\n' "${CURVE}" >"${conf_target}"
  chmod 0644 "${conf_target}"
else
  echo "[dry-run] write ${conf_target} (GPU_FAN_CURVE=\"${CURVE}\")"
fi

if ! live; then
  echo "Skipped systemctl for alternate root: ${ROOT_PREFIX}"
  exit 0
fi

act systemctl daemon-reload
act systemctl enable "${UNIT_NAME}"
act systemctl restart "${UNIT_NAME}"
if [ "${DRY_RUN}" -eq 1 ]; then
  exit 0
fi
sleep 8
if systemctl is-active --quiet "${UNIT_NAME}" && "${helper_target}" status | grep -q 'held by fedora-debugg'; then
  "${helper_target}" status
  echo "The GPU fans follow the curve now and at every boot."
else
  echo "The service did not take the fans; rolling back." >&2
  journalctl -u "${UNIT_NAME}" -n 15 --no-pager >&2 || true
  systemctl disable --now "${UNIT_NAME}" 2>/dev/null || true
  "${helper_target}" restore || true
  exit 1
fi
