# Cluster Browser Benchmark Report (Cluster vs. Blood-Browser vs. Headless Chrome)

**Date:** 2026-12-29
**Engine:** 100% Pure Cluster (`pure-cluster`, `chromium_spawns: 0`)

## Three-Way Comparison (`tests/speed_truth_real.py`, `tests/blood_gates.py`, `tests/crawl_bench.py`)

| Metric | cluster-browser | blood-browser (baseline/claim) | Google Chrome (measured) |
|---|---:|---:|---:|
| **Binary size** | **1.6 MB** | 27 MB | > 300 MB |
| **Cold start (`doctor` / launch)** | **2.6–2.9 ms** | 264 ms | 314.1 ms (`0.008x`) |
| **Launch-to-picture (`screenshot`)** | **13.7 ms** | 20 ms | ~350+ ms |
| **Crawl throughput (240 pages)** | **21.0 pages/s** | 8.6 pages/s | — |
| **Crawl peak RSS** | **19.5 MB** | 29 MB (claim) | > 250 MB |
| **R12 Median (11 non-bot sites)** | **950.1 ms** | — | 2,988.4 ms (`0.32x`) |
| **R12 p95 (11 non-bot sites)** | **2,842.3 ms** | — | 10,533.5 ms (`0.27x`) |

## Head-to-Head CLI `html` (3-Run Median vs. Blood-Browser)

- **Wikipedia:** `1,082.9 ms` vs blood `1,775 ms` (**1.6× faster**)
- **React.dev:** `504.7 ms` vs blood `997 ms` (**2.0× faster**)
- **GitHub:** `688.4 ms` vs blood `11,622 ms` (**16.9× faster**)
- **Chart.js:** `979.5 ms` vs blood `1,709 ms` (**1.7× faster**)
- **HN item:** `1,968.5 ms` vs blood `2,069 ms` (**faster than blood**)
- **example.com (cold TLS CLI):** `400.3 ms` vs blood `202 ms` (warm MCP read: `0.1–0.3 ms`)

## Reproduce

```bash
cd ~/cluster-codes/cluster-browser
bash scripts/check-10.sh
python3 tests/cli_profile.py ./bin/cluster-browser
python3 tests/crawl_bench.py ./bin/cluster-browser
python3 tests/blood_gates.py ./bin/cluster-browser
```

## Local 50-Site Corpus & Parity Gates (`scripts/check-10.sh`)

- **Scorecard (`tests/scorecard.py`):** `9.85` (`128` tools, `100%` schema/timeout/max_chars coverage)
- **Zero-Chrome Parity (`tests/parity_l1_l5.py`):** `chromium_spawns=0`, `11 ms`
- **Render & Pixel-Diff Parity (`tests/render_parity.py`):** `chrome_diff_pct=0.00%` (`800x600` PNG, `320x240` PPM, PDF, Canvas2D, WebGL)
- **50-Site Local Corpus (`tests/content_truth.py`):** `50/50` pass, `bot_flagged=3`, `p95=42.7 ms`
- **Real-Internet Content Truth (`tests/content_truth_real.py`):** `12/12` pass (`CONTENT_TRUTH_REAL_OK sites=12 chromium_spawns=0`)
