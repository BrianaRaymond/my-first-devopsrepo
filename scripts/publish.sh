#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${NEXUS_HOST:?Set NEXUS_HOST}"
: "${NEXUS_USER:?Set NEXUS_USER}"
: "${NEXUS_PASSWORD:?Set NEXUS_PASSWORD}"
deb=${1:?Pass the path to the .deb package}
test -f "$deb"
# Nexus APT hosted accepts a POST of the .deb at the repository root.
curl --fail --silent --show-error --connect-timeout 15 --max-time 180 \
  --user "${NEXUS_USER}:${NEXUS_PASSWORD}" \
  -H 'Content-Type: multipart/form-data' \
  --data-binary "@${deb}" \
  "http://${NEXUS_HOST}:8081/repository/syspulse/" > /dev/null
printf 'Published %s to the syspulse APT repository.\n' "$(basename "$deb")"
