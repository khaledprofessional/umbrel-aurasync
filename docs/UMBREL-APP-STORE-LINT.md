# Umbrel App Store lint rules and AuraSync readiness

Fetched from `getumbrel/umbrel-apps` (`master`) on 2026-11-30. This is the lint that the official App Store runs on every pull request.

## Sources of truth

| Thing | Location |
| --- | --- |
| Linter | `.tools/lint-apps.mjs` in https://github.com/getumbrel/umbrel-apps |
| Linter tests | `.tools/lint-apps.test.mjs` |
| CI workflow | `.github/workflows/lint-apps.yml` |
| Package/submission rules | `.agents/skills/umbrel-package-app/SKILL.md` |
| Test/evidence rules | `.agents/skills/umbrel-test-app/SKILL.md` |
| App design rules | `.agents/skills/umbrel-develop-app/SKILL.md` |
| Store-wide standard | `README.md` → "App Store Standard" |

Vendored here, unmodified, for local checks:

- `.tools/lint-apps.mjs` (1784 lines)
- `.tools/lint-apps.test.mjs` (199 lines)
- `package.json` / `package-lock.json` (only dependency: `yaml`)

## Run it locally

```sh
npm ci --ignore-scripts
npm run test:lint                                 # verify the vendored linter itself
npm run lint:apps -- aura-sync --check-images     # same flags as official CI
npm run lint:apps -- aura-sync --changed <base>...HEAD --check-images  # new-app / PR-scope checks
git diff --check
```

Errors fail the check. Warnings do not fail, but reviewers expect intentional warnings to be explained in the PR description.

## What official CI does

`lint-apps.yml` uses `pull_request_target`: it checks out **trusted** lint tooling from the base branch, tests it, checks out the PR's app packages as untrusted data, then runs:

```sh
node .tools/lint-apps.mjs --root ../submission --changed "base/master...HEAD" --check-images --format github
```

Consequences:

- Only top-level directories containing `umbrel-app.yml` may be changed. Other changed top-level paths are errors.
- Deleting or renaming a released app package is an error.
- A brand-new app is checked more strictly (see "New-app-only checks").
- Every image is checked against its registry for a public multi-arch manifest.

## Rule catalog

### Manifest (`umbrel-app.yml`)

Required fields: `manifestVersion`, `id`, `category`, `name`, `version`, `tagline`, `description`, `developer`, `website`, `dependencies`, `repo`, `support`, `port`, `gallery`, `path`, `submitter`, `submission`.

| Severity | Rules |
| --- | --- |
| error | `manifest.type`, `manifest.required`, `manifest.id` (must equal directory name and be lowercase kebab-case), `manifest.version` (`1`, `1.2`, …), per-field type rules (`manifest.category`, `manifest.website`, `manifest.repo`, `manifest.submission`, `manifest.path`, `manifest.tagline`, `manifest.description`, …), `manifest.developer`, `manifest.submitter`, `manifest.port`, `manifest.port_unique`, `manifest.release_notes`, `manifest.dependencies`, `manifest.implements`, `manifest.permissions`, `manifest.backup_ignore`, `manifest.widgets` |
| warning | `manifest.gallery` (leave `[]` for new apps), `manifest.icon` (omit for official store), `manifest.release_notes` (required for version bumps of existing apps), `manifest.backup_ignore` (too broad) |

Allowed values:

- Categories: `ai`, `automation`, `bitcoin`, `crypto`, `developer`, `files`, `finance`, `media`, `networking`, `social`. **`utilities` is not a category.**
- Permissions: `STORAGE_DOWNLOADS`, `GPU`.
- Widget types: `text-with-buttons`, `text-with-progress`, `two-stats-with-guage`, `three-stats`, `four-stats`, `list`, `list-emoji`.
- Widget endpoint: `service:port/path`, no URL scheme; host must be a compose service name.
- Port: integer 1–65535, unique across the store; 80, 443, 2000 are reserved by umbrelOS; 40000–49999 are reserved for VMs.
- `path`: empty or starting with `/`.

### Compose (`docker-compose.yml`)

| Severity | Rules |
| --- | --- |
| error | `compose.missing`, `compose.type`, `compose.services`, `permissions.downloads`, `compose.build` (no `build:`), `image.type`, `image.pinned`, `service.depends_on`, `ports.type`, `ports.format`, `ports.explicit`, `ports.unique`, `ports.app_proxy`, `volumes.syntax`, `access.docker_socket`, `persistence.app_data_root`, `persistence.missing_source`, `app_proxy.host`, `app_proxy.port`, `app_proxy.host_network`, `app_proxy.auth`, `app.launch` |
| warning | `compose.networks`, `compose.volumes`, `image.latest`, `service.restart` (expects `on-failure`), `ports.unresolved`, `service.container_name`, `access.privileged`, `access.host_network`, `access.devices`, `access.cap_add`, `access.security_opt`, `access.pid` / `access.ipc` / `access.uts` / `access.cgroupns_mode` / `access.userns_mode`, `access.host_mount`, `app_proxy.auth` (broad bypass route) |

Key requirements:

- Images must be `registry/repo:tag@sha256:<64 hex digits>` — a tag **and** a multi-arch digest; publicly pullable; `linux/amd64` and `linux/arm64`.
- Data must persist under `${APP_DATA_DIR}/data/...` with short-syntax string bind mounts; every bind-mount source directory must be committed (`.gitkeep` is fine).
- No Docker socket mount, no direct `${APP_DATA_DIR}` mount, no top-level `networks:`/`volumes:`.
- `app_proxy` must set `APP_HOST` (the injected `<app-id>_<service>_1` name) and numeric `APP_PORT`; the app must be launchable through `app_proxy`, a published manifest port, or host networking.
- Auth stays on by default. `PROXY_AUTH_WHITELIST`/`BLACKLIST` must be narrow; `/`, `/*`, `/**` are flagged.
- Host privileges (`privileged`, host net, devices, cap-add, host mounts, security_opt) are allowed but must be justified in the PR.

### Image checks (`--check-images`)

| Severity | Rules |
| --- | --- |
| error | `image.tag` (tag missing/unavailable, unless the exact image is unchanged from the base), `image.pullable`, `image.architecture` (must have both amd64 and arm64) |
| warning | `image.digest` (tag moved after pinning), `image.tag` (unchanged pin still available) |

### Package files, hooks, exports, templates, PR scope

| Severity | Rules |
| --- | --- |
| error | `app.unknown`, `git.changed`, `app.top_level`, `app.deleted`, `hooks.name`, `hooks.executable`, `exports.exit`, `exports.cd`, `exports.shell_options` |
| warning | `lint.infrastructure`, `hooks.shebang`, `exports.executable`, `exports.shebang`, `exports.lifecycle`, `templates.location`, `templates.rendered_output`, `package.review_assets`, `package.runtime_artifact` |

- Valid hooks: `pre-install`, `post-install`, `pre-start`, `post-start`, `pre-stop`, `post-stop`, `pre-update`, `post-update`.
- `exports.sh` is sourced, not executed: no shebang, no exec bit, no `exit`, `cd`, or `set -`.
- Do not commit screenshots, gallery images, icon/logo assets, `.env`, DB/log/pid/key files.

### New-app-only checks (when the PR adds the app)

- `releaseNotes` must be explicitly `""` (error).
- `gallery: []` is recommended (warning).
- Omit `icon` (warning). Umbrel hosts the official icon and gallery assets.
- `submission` must be the pull request URL.

## Gates the linter does not check

From the official package/test skills:

- The app must open to a useful browser UI, setup page, or status page. No SSH/CLI/log scraping for normal use.
- Maintained public images with `linux/amd64` and `linux/arm64`.
- User data and required config persist under `${APP_DATA_DIR}`.
- Host access must be exceptional, minimal, and product-essential; the Docker socket is effectively host root and is disallowed.
- Secrets should use `derive_entropy` from `exports.sh` (AuraSync already does this for the webhook token).
- Runtime verification through umbrelOS (install, open in browser, main workflow, restart, data persistence, logs) is the standard. Lint, image pulls, or raw `docker compose up` are **not** proof.
- PR body should include app/version, upstream URL, image source, testing performed (device vs local, amd64/arm64), host access/permissions, default credentials, and screenshots + logo attached to the PR (not committed).

## Audit result for `aura-sync` after local repairs

Command: `npm run lint:apps -- aura-sync --check-images`

**0 errors, 8 warnings.** The three public GHCR images are published for `linux/amd64` and `linux/arm64` and pinned to their multi-arch digests in `aura-sync/docker-compose.yml`.

### Resolved blockers

| Rule | Location | Resolution |
| --- | --- | --- |
| `image.pinned` | `aura-sync/docker-compose.yml` | `scripts/pin-images.sh` verified each public tag and wrote the `@sha256:<multi-arch-digest>` pins. |
| `image.architecture` | GHCR packages | `.github/workflows/release.yml` now builds each architecture on a native GitHub runner and merges the two digests into one manifest. QEMU was dropped because pnpm crashed with `Illegal instruction` on emulated arm64. |
| `submission` (not an error, but not final) | `aura-sync/umbrel-app.yml` | The linter accepts the placeholder URL, but it must be replaced with the real App Store PR URL before submission. |

### Warnings (justify in the PR)

- `access.cap_add` — `SYS_RAWIO` is required for SMBus ioctls in the device-scoped OpenRGB container.
- `access.host_mount` on `/dev` and `/sys` — `/dev` exposes device nodes that are then restricted by device-cgroup rules to I2C (major 89), USB device nodes (major 189), and the host's dynamic HID raw major; `/sys:ro` is needed for USB/HID enumeration.
- `access.host_mount` on `/`, `/proc`, `/sys` for the backend — read-only host telemetry and `statvfs` for user-selected storage gauges.
- `access.security_opt` ×2 — `no-new-privileges:true` is hardening on the backend and web services.

### What was repaired

- `submission` field added (placeholder URL), `category` changed to `automation`, `releaseNotes: ""`, and `icon` removed.
- Description no longer tells users to run SSH/`modprobe` for normal setup.
- `restart: on-failure` on all three long-running services.
- Removed `privileged: true` from OpenRGB. It now uses `/dev` plus device-cgroup rules and `SYS_RAWIO` only.
- Removed the container's `modprobe` loop and the `/lib/modules` and `/proc` mounts. The entrypoint now reports device visibility only.
- `exports.sh` detects the host's dynamic HID raw major and exports a narrow cgroup rule; falls back to a harmless no-op rule when hidraw is absent.
- Dashboard, diagnostics, README, security, and architecture docs were updated to describe optional host setup and degraded behavior rather than required SSH commands.
- `scripts/pin-images.sh` validates that each GHCR tag is public and multi-arch before writing image digests.
- The release workflow builds `linux/amd64` on `ubuntu-latest` and `linux/arm64` on `ubuntu-24.04-arm`, then merges the two per-architecture manifests instead of emulating arm64 with QEMU.

### Checks that pass

`manifestVersion: 1.1`, `id` matches directory, `permissions: [GPU]` is allowed, port 4287 is structurally valid, `storage.dataRoot: data`, `app_proxy` host/port wiring, widget IDs/types/endpoints, `${APP_DATA_DIR}/data/...` bind mounts, and `exports.sh` `derive_entropy` usage. The vendored linter's own test suite passes (26/26). Python syntax compiles and `git diff --check` is clean.

## Runtime verification on umbrelOS (amd64)

AuraSync `1.0.5` was installed and updated through the community app store on an umbrelOS `2.1.0-beta.2` / Intel i5-10400F host:

- `update_app` replaced the old `ttl.sh` containers; all three services now run the pinned `ghcr.io/khaledprofessional/aurasync-*:1.0.5@sha256:...` images and report healthy (`ready`, no operation failure).
- The device-scoped OpenRGB container (no `privileged: true`) sees all six `/dev/i2c-*` buses, both `/dev/hidraw*` nodes, and USB device nodes. OpenRGB registered both Crucial DRAM controllers.
- The backend discovered 2 devices with 16 addressable LEDs, `/api/diagnostics` returned no recommendations (`i2c_dev_loaded: true`, `smbus_loaded: true`, adapters and hidraw present), and a red `/api/test` frame produced `hardware.connected: true`, `last_write_error: null`.
- USB HID control still needs a real HID device to exercise; the RGB-connected test host exposes SMBus/DRAM only.

## Bottom line

Manifest, image, and access-model blockers are fixed, and the device-scoped build has been verified end-to-end on an amd64 umbrelOS host. Remaining work is external: replace the submission placeholder when opening the official App Store PR, and repeat the install/open/restart/persistence check on `arm64` hardware.
