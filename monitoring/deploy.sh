#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
candidate=$(cat "$monitoring_state_dir/candidate-volume")
[[ "$candidate" == practice6-monitoring-candidate-* ]]
docker volume inspect "$candidate" >/dev/null
helper="${candidate}-publish"
trap 'docker rm -f "$helper" >/dev/null 2>&1 || true' EXIT
docker volume create practice6_monitoring_config >/dev/null
docker create --name "$helper" --network none \
  --mount "type=volume,source=$candidate,target=/candidate,readonly" \
  --mount 'type=volume,source=practice6_monitoring_config,target=/live' \
  alpine:3.20 sh -c 'cp -R /candidate/. /live/ && chmod -R a+rX /live' >/dev/null
docker start -a "$helper"
docker compose "${compose_args[@]}" up -d --remove-orphans
docker compose "${compose_args[@]}" ps
curl --fail --silent --show-error --retry 15 --retry-connrefused --retry-delay 2 \
  --max-time 10 --request POST "${PROMETHEUS_URL:-http://localhost:9090}/-/reload"
echo 'DEPLOYED: validated config published; Prometheus reloaded; data volumes retained.'
