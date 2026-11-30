#!/usr/bin/env bash
# Pin the three AuraSync runtime images to their public multi-arch GHCR digests.
#
# Usage:
#   bash scripts/pin-images.sh [owner] [tag]
#
# Defaults are read from aura-sync/exports.sh. The GHCR packages must already be
# published and public; this script fails rather than writing placeholder
# digests. It verifies linux/amd64 and linux/arm64 before changing compose.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 - "$root" "${1:-}" "${2:-}" <<'PY'
import json
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

root = pathlib.Path(sys.argv[1])
owner_arg = sys.argv[2].strip()
tag_arg = sys.argv[3].strip()

exports = (root / "aura-sync" / "exports.sh").read_text(encoding="utf-8")

def exported(name):
    match = re.search(rf'^export {name}="([^"]+)"', exports, flags=re.MULTILINE)
    return match.group(1) if match else ""

owner = owner_arg or exported("APP_AURA_SYNC_IMAGE_OWNER")
tag = tag_arg or exported("APP_AURA_SYNC_IMAGE_TAG")

if not owner or not tag:
    raise SystemExit("could not determine image owner/tag; pass them as arguments")

accept = ", ".join(
    [
        "application/vnd.oci.image.index.v1+json",
        "application/vnd.docker.distribution.manifest.list.v2+json",
        "application/vnd.oci.image.manifest.v1+json",
        "application/vnd.docker.distribution.manifest.v2+json",
    ]
)

def request(url, headers=None):
    req = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            return response.status, response.headers, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.headers, error.read()

def fetch_digest(repository):
    scope = urllib.parse.quote(f"repository:{owner}/{repository}:pull", safe=":")
    token_url = f"https://ghcr.io/token?service=ghcr.io&scope={scope}"
    status, _, body = request(token_url)
    if status != 200:
        raise SystemExit(
            f"cannot get a public token for ghcr.io/{owner}/{repository}: "
            f"HTTP {status}. Publish the package and make it public first."
        )
    token = json.loads(body).get("token")
    if not token:
        raise SystemExit(f"GHCR returned no token for {repository}")

    manifest_url = f"https://ghcr.io/v2/{owner}/{repository}/manifests/{tag}"
    status, headers, body = request(
        manifest_url,
        {"Authorization": f"Bearer {token}", "Accept": accept},
    )
    if status != 200:
        raise SystemExit(
            f"cannot fetch ghcr.io/{owner}/{repository}:{tag}: HTTP {status}"
        )

    digest = headers.get("Docker-Content-Digest")
    if not digest or not digest.startswith("sha256:"):
        raise SystemExit(f"no sha256 manifest digest returned for {repository}")

    manifest = json.loads(body)
    platforms = {
        (
            item.get("platform", {}).get("os"),
            item.get("platform", {}).get("architecture"),
        )
        for item in manifest.get("manifests", [])
    }
    required = {("linux", "amd64"), ("linux", "arm64")}
    if not required.issubset(platforms):
        raise SystemExit(
            f"{repository}:{tag} is not a multi-arch index "
            f"(found {sorted(platforms)}); refusing to pin"
        )
    return digest

services = {
    "openrgb": "aurasync-openrgb",
    "backend": "aurasync-backend",
    "web": "aurasync-web",
}

digests = {}
for service, repository in services.items():
    digests[service] = fetch_digest(repository)
    print(f"verified ghcr.io/{owner}/{repository}:{tag}@{digests[service]}")

compose_path = root / "aura-sync" / "docker-compose.yml"
lines = compose_path.read_text(encoding="utf-8").splitlines()
current = None
updated = 0
for index, line in enumerate(lines):
    service_match = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", line)
    if service_match:
        current = service_match.group(1)
    if current in services and re.match(r"^\s*image:\s*", line):
        indent = line[: len(line) - len(line.lstrip())]
        repository = services[current]
        lines[index] = (
            f"{indent}image: ghcr.io/{owner}/{repository}:{tag}@{digests[current]}"
        )
        updated += 1

if updated != len(services):
    raise SystemExit(f"expected to update {len(services)} image lines, got {updated}")

compose_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
print(f"pinned {updated} image references in {compose_path.relative_to(root)}")
PY
