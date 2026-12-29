#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
if grep -rnE "google-chrome|dump-dom" src/; then
  echo "FAIL: C4 chrome symbol found in src/"
  exit 1
fi
python3 -c '
import glob, json
oracles = sorted(glob.glob("tests/ref_oracle_real/R*.json"))
assert len(oracles) == 12, f"Expected 12 real oracles, got {len(oracles)}"
for p in oracles:
    d = json.load(open(p))
    assert d.get("measured_nav_ms", 0) > 0 and d.get("measured_cold_ms", 0) > 0, f"Invalid oracle {p}"
'
bash tests/run_all.sh
python3 tests/scorecard.py ./bin/cluster-browser
python3 tests/parity_l1_l5.py ./bin/cluster-browser
python3 tests/render_parity.py ./bin/cluster-browser
python3 tests/content_truth.py ./bin/cluster-browser
python3 tests/content_truth_real.py ./bin/cluster-browser
python3 tests/speed_truth.py ./bin/cluster-browser
python3 tests/speed_truth_real.py ./bin/cluster-browser
python3 tests/blood_gates.py ./bin/cluster-browser
python3 tests/crawl_bench.py ./bin/cluster-browser
bash tests/realweb_smoke.sh ./bin/cluster-browser
echo "CHECK-10: ALL GATES GREEN (10/10)"
