#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
if grep -rnE "google-chrome|dump-dom" src/; then
  echo "FAIL: C4 chrome symbol found in src/"
  exit 1
fi
bash tests/run_all.sh
python3 tests/scorecard.py ./bin/cluster-browser
python3 tests/parity_l1_l5.py ./bin/cluster-browser
python3 tests/render_parity.py ./bin/cluster-browser
python3 tests/content_truth.py ./bin/cluster-browser
python3 tests/speed_truth.py ./bin/cluster-browser
python3 tests/speed_truth_real.py ./bin/cluster-browser
bash tests/realweb_smoke.sh ./bin/cluster-browser
echo "CHECK-10: ALL GATES GREEN (10/10)"
