#!/usr/bin/env bash
# OpenRGB container bootstrap.
#
# The hardware container receives only the device classes it needs through a
# /dev bind mount and device-cgroup rules, so this script never changes host
# kernel modules. It only reports which device nodes are visible before handing
# control to OpenRGB.

set -uo pipefail

log() {
    printf '[aurasync-openrgb] %s\n' "$*"
}

warn() {
    printf '[aurasync-openrgb] WARN: %s\n' "$*" >&2
}

log "starting OpenRGB SDK server on port ${OPENRGB_SERVER_PORT:-6742}"

shopt -s nullglob
i2c_devices=(/dev/i2c-*)
hid_devices=(/dev/hidraw*)
usb_buses=(/dev/bus/usb/*)

if (( ${#i2c_devices[@]} == 0 )); then
    warn "no /dev/i2c-* nodes are visible; RAM and motherboard RGB will stay undiscovered if the host does not expose SMBus."
else
    log "visible I2C nodes: ${i2c_devices[*]}"
fi

if (( ${#hid_devices[@]} == 0 )); then
    warn "no /dev/hidraw* nodes are visible; USB fans, AIOs, and GPU lighting may stay undiscovered."
else
    log "visible HID nodes: ${hid_devices[*]}"
fi

log "visible USB buses: ${#usb_buses[@]}"

mkdir -p "${OPENRGB_CONFIG_DIR:-/config}"

exec /usr/local/bin/openrgb \
    --server \
    --server-host 0.0.0.0 \
    --server-port "${OPENRGB_SERVER_PORT:-6742}" \
    --config "${OPENRGB_CONFIG_DIR:-/config}" \
    --noautoconnect \
    --loglevel info \
    -v
