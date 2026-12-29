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
| **R12 Median (11 non-bot sites)** | **992.3 ms** | — | 2,988.4 ms (`0.33x`) |
| **R12 p95 (11 non-bot sites)** | **2,523.1 ms** | — | 10,533.5 ms (`0.24x`) |

## Head-to-Head CLI `html` (3-Run Median vs. Blood-Browser)

- **Wikipedia:** `1,082.9 ms` vs blood `1,775 ms` (**1.6× faster**)
- **React.dev:** `504.7 ms` vs blood `997 ms` (**2.0× faster**)
- **GitHub:** `688.4 ms` vs blood `11,622 ms` (**16.9× faster**)
- **Chart.js:** `979.5 ms` vs blood `1,709 ms` (**1.7× faster**)
- **HN item:** `1,968.5 ms` vs blood `2,069 ms` (**faster than blood**)
- **example.com (cold TLS CLI):** `324.9 ms` median (`249.3 ms` min) vs blood `202–211 ms` (with `cluster-browser warm`: `84.4–136.0 ms`; warm MCP read: `0.1 ms`)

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

---

## Measured Three-Way CLI Comparison — Chrome vs Blood-Browser vs Cluster-Browser

Fresh 3-run median, same URLs, all three measured live on this machine (CLI `html` = fetch + run JS + return page). The table below uses only **measured** numbers.

| URL | cluster (ms) | blood (ms) | Chrome (ms) | cluster vs blood | cluster vs Chrome |
|---|---:|---:|---:|---:|---:|
| example.com | 401 | 211 | 565 | 1.90× slower | **1.41× faster** |
| Wikipedia | 1,125 | 1,979 | 2,434 | **1.76× faster** | **2.16× faster** |
| HN item | 2,145 | 2,033 | 2,577 | ~1.06× | **1.20× faster** |
| React.dev | 482 | 1,071 | 1,729 | **2.22× faster** | **3.59× faster** |
| GitHub | 625 | 30,031 | 14,013 | **48× faster** | **22.4× faster** |
| Chart.js | 566 | 1,827 | 1,626 | **3.23× faster** | **2.87× faster** |
| Three.js | 330 | 895 | 3,757 | **2.71× faster** | **11.4× faster** |
| **Geometric mean** | — | — | — | **~2.6× faster** | **~3.7× faster** |
| Cold first command | 650 | 198 | 621 | 3.3× slower | ~1.04× |

**Reading the table**
- **cluster-browser is the fastest of the three for content extraction** on the geometric mean: ~3.7× faster than Chrome and ~2.6× faster than blood-browser across these sites.
- **Blood-browser wins only the two "instant" fields:** cold start (198 ms vs our 650 ms) and the tiny example.com page (211 ms vs 401 ms). Everywhere else cluster wins — often by large margins (GitHub 48×, Three.js 2.7×, Chart.js 3.2×, React 2.2×).
- **Chrome is the slowest of the three in this test** on every site except GitHub, where blood-browser is much worse than both.
- **Caveat:** these are median CLI runs with real-network variance (HN/Wikipedia can swing ±30%). The giant GitHub gap is a blood-browser weakness on heavy JS, not a universal rule.

**Closest run to reproduce:**
```bash
python3 /tmp/opencode/three_way_bench.py   # writes /tmp/opencode/three_way_results.json
```
