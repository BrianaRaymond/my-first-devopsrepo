#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
: "${NEXUS_HOST:?}"
: "${NEXUS_USER:?}"
: "${NEXUS_PASSWORD:?}"
: "${EXPECTED_VERSION:?}"
: "${NEXUS_APT_PUBLIC_KEY:?}"
if [[ "$NEXUS_USER" =~ [[:space:]] || "$NEXUS_PASSWORD" =~ [[:space:]] ]]; then
  printf 'APT auth.conf requires a username and password without whitespace.\n' >&2
  exit 2
fi
# APT credentials are kept in a root-only file in this disposable container.
install -m 0600 /dev/null /etc/apt/auth.conf.d/syspulse.conf
printf 'machine http://%s:8081/repository/syspulse/\nlogin %s\npassword %s\n' \
  "$NEXUS_HOST" "$NEXUS_USER" "$NEXUS_PASSWORD" \
  > /etc/apt/auth.conf.d/syspulse.conf
printf '%s\n' "$NEXUS_APT_PUBLIC_KEY" > /usr/share/keyrings/syspulse.asc
chmod 0644 /usr/share/keyrings/syspulse.asc
printf 'deb [arch=amd64 signed-by=/usr/share/keyrings/syspulse.asc] http://%s:8081/repository/syspulse/ stable main\n' \
  "$NEXUS_HOST" > /etc/apt/sources.list.d/syspulse.list
apt-get update \
  -o Dir::Etc::sourcelist=sources.list.d/syspulse.list \
  -o Dir::Etc::sourceparts=- \
  -o APT::Get::List-Cleanup=0 \
  -o APT::Update::Error-Mode=any
apt-cache policy syspulse
apt-get install -y --no-install-recommends "syspulse=${EXPECTED_VERSION}"
dpkg-query -W -f='Package: ${Package}\nVersion: ${Version}\nArchitecture: ${Architecture}\n' syspulse
test "$(dpkg-query -W -f='${Version}' syspulse)" = "$EXPECTED_VERSION"
test "$(syspulse --version)" = "syspulse ${EXPECTED_VERSION}"
syspulse --version
syspulse
printf '\nVERIFIED: syspulse %s installed from signed Nexus APT repository.\n' "$EXPECTED_VERSION"
