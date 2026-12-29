#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
bash tests/run_all.sh
bash tests/realweb_smoke.sh ./bin/cluster-browser
echo "CHECK-10: ALL GATES GREEN (10/10)"
