#!/usr/bin/env bash
set -euo pipefail
cd /runner
if [[ ! -f .configured ]]; then
  printf 'Waiting for GitHub runner registration.\n'
  while [[ ! -f .configured ]]; do sleep 2; done
fi
exec ./run.sh
