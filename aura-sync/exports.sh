# Sourced by umbrelOS before every app lifecycle operation.
# Change the owner here after forking if the GitHub Actions workflow publishes
# images under your own GitHub Container Registry namespace.
export APP_AURA_SYNC_IMAGE_OWNER="khaledprofessional"
export APP_AURA_SYNC_IMAGE_TAG="1.0.5"

# Stable per-install secret used to authenticate webhook calls. External
# services authenticate with: Authorization: Bearer <token>
export APP_AURA_SYNC_WEBHOOK_TOKEN="$(derive_entropy "${app_entropy_identifier}-webhook-token")"

# hidraw uses a dynamic major assigned when the module loads. Read it from the
# host so the OpenRGB container can receive a narrow device-cgroup rule instead
# of privileged mode. If hidraw is not loaded, fall back to a harmless rule for
# major 1 (/dev/null and friends) so compose always gets a valid value.
_find_aurasync_hidraw_major() {
    awk '$2 == "hidraw" { print $1; exit }' /proc/devices 2>/dev/null || true
}
_aura_hidraw_major="$(_find_aurasync_hidraw_major)"
if [ -z "$_aura_hidraw_major" ]; then
    _aura_hidraw_major="1"
fi
export APP_AURA_SYNC_HIDRAW_CGROUP_RULE="c ${_aura_hidraw_major}:* rmw"
unset _aura_hidraw_major
