#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${NEXUS_HOST:?Set NEXUS_HOST}"
: "${NEXUS_USER:?Set NEXUS_USER}"
: "${NEXUS_PASSWORD:?Set NEXUS_PASSWORD}"
export EXPECTED_VERSION=${1:?Pass the expected package version}
export NEXUS_APT_PUBLIC_KEY
NEXUS_APT_PUBLIC_KEY=$(cat infra/syspulse-archive-keyring.asc)
network_args=()
if [[ -n "${VERIFY_DOCKER_NETWORK:-}" ]]; then
  network_args+=(--network "$VERIFY_DOCKER_NETWORK")
fi
# Use stdin to avoid bind mounts: the runner can itself run in Docker.
docker run --rm -i "${network_args[@]}" \
  --env NEXUS_HOST --env NEXUS_USER --env NEXUS_PASSWORD \
  --env EXPECTED_VERSION --env NEXUS_APT_PUBLIC_KEY \
  ubuntu:22.04 bash -s < scripts/verify-in-container.sh
