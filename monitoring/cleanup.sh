#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
if [[ -f "$monitoring_state_dir/candidate-volume" ]]; then
  candidate=$(cat "$monitoring_state_dir/candidate-volume")
  [[ "$candidate" == practice6-monitoring-candidate-* ]]
  docker volume rm "$candidate"
  rm -f "$monitoring_state_dir/candidate-volume"
fi
