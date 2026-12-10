#!/usr/bin/env bash
set -euo pipefail

# The registered runner already supplies Node 24 for actions.
node_bin=/runner/externals/node24/bin/node
test -x "$node_bin"
"$node_bin" --version
docker version --format 'Docker client {{.Client.Version}}; server {{.Server.Version}}'

compose_version=5.1.2
compose_sha256=c372e512a36e67716b0b3a1264ccdc461dec7a7beff601b81f7c5fb008e3511e
installed_version=$(docker compose version --short 2>/dev/null || true)
if [[ "$installed_version" != "$compose_version" && "$installed_version" != "v$compose_version" ]]; then
  test "$(uname -m)" = x86_64
  plugin_dir="$HOME/.docker/cli-plugins"
  mkdir -p "$plugin_dir"
  candidate=$(mktemp)
  trap 'rm -f "$candidate"' EXIT
  curl --fail --silent --show-error --location --retry 3 \
    "https://github.com/docker/compose/releases/download/v${compose_version}/docker-compose-linux-x86_64" \
    --output "$candidate"
  printf '%s  %s\n' "$compose_sha256" "$candidate" | sha256sum --check
  install -m 0755 "$candidate" "$plugin_dir/docker-compose"
fi
docker compose version
test -r "${MONITORING_ENV_FILE:-/runner/.monitoring/monitoring.env}" || {
  echo 'Missing runner settings. Run monitoring/configure-runner.ps1 once from Windows.' >&2
  exit 1
}
