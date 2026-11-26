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

# Nexus rebuilds APT metadata asynchronously after accepting the package.
# Wait for this exact archive's checksum, including when redeploying a version.
package_sha256=$(sha256sum "$deb" | awk '{print $1}')
package_index=$(mktemp)
trap 'rm -f "$package_index"' EXIT
metadata_deadline=$((SECONDS + 120))
printf 'Waiting for signed APT metadata for the uploaded package...\n'
while (( SECONDS < metadata_deadline )); do
  if curl --fail --silent --connect-timeout 5 --max-time 10 \
      --user "${NEXUS_USER}:${NEXUS_PASSWORD}" \
      "http://${NEXUS_HOST}:8081/repository/syspulse/dists/stable/InRelease" \
      --output /dev/null \
    && curl --fail --silent --connect-timeout 5 --max-time 10 \
      --user "${NEXUS_USER}:${NEXUS_PASSWORD}" \
      "http://${NEXUS_HOST}:8081/repository/syspulse/dists/stable/main/binary-amd64/Packages" \
      --output "$package_index" \
    && grep -Fqx "SHA256: ${package_sha256}" "$package_index"; then
    printf 'APT metadata is ready and contains the uploaded package checksum.\n'
    exit 0
  fi
  sleep 2
done
printf 'APT metadata did not become ready for the uploaded package within 120 seconds.\n' >&2
exit 1
