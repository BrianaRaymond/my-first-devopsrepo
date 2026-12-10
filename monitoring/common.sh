#!/usr/bin/env bash
set -euo pipefail
monitoring_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
monitoring_env_file=${MONITORING_ENV_FILE:-/runner/.monitoring/monitoring.env}
monitoring_state_dir="${RUNNER_TEMP:-/tmp}/practice6-monitoring-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
mkdir -p "$monitoring_state_dir"
compose_args=(--env-file "$monitoring_env_file" -f "$monitoring_root/docker-compose.monitoring.yml")
node_bin=/runner/externals/node24/bin/node
# Grafana 11 caches provider definitions at startup. Change its Compose label
# only when these definitions change, so repeated deploys keep it up.
GRAFANA_PROVISIONING_REVISION=$(
  cd "$monitoring_root/grafana/provisioning"
  find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d ' ' -f 1
)
export GRAFANA_PROVISIONING_REVISION
