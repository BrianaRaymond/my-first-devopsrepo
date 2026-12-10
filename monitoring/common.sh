#!/usr/bin/env bash
set -euo pipefail
monitoring_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
monitoring_env_file=${MONITORING_ENV_FILE:-/runner/.monitoring/monitoring.env}
monitoring_state_dir="${RUNNER_TEMP:-/tmp}/practice6-monitoring-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
mkdir -p "$monitoring_state_dir"
compose_args=(--env-file "$monitoring_env_file" -f "$monitoring_root/docker-compose.monitoring.yml")
node_bin=/runner/externals/node24/bin/node
