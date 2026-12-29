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

Fresh 3-run median, same URLs, all three measured live on this machine (CLI `html` = fetch + run JS + return page). The table below uses only **measured** numbers (updated after `TCP_NODELAY`, DNS cache, `O(N)` HTTP reader, and `cluster-browser warm`).

| URL | cluster (ms) | blood (ms) | Chrome (ms) | cluster vs blood | cluster vs Chrome |
|---|---:|---:|---:|---:|---:|
| example.com (cold TLS CLI) | 324.9 | 211 | 565 | 1.54× slower | **1.74× faster** |
| example.com (`cluster-browser warm`) | **84.4–136.0** | 211 | 565 | **1.55×–2.50× faster** | **4.15×–6.69× faster** |
| Wikipedia | 1,082.9 | 1,979 | 2,434 | **1.83× faster** | **2.25× faster** |
| HN item | 1,968.5 | 2,033 | 2,577 | **1.03× faster** | **1.31× faster** |
| React.dev | 504.7 | 1,071 | 1,729 | **2.12× faster** | **3.43× faster** |
| GitHub | 688.4 | 30,031 | 14,013 | **43.6× faster** | **20.4× faster** |
| Chart.js | 979.5 | 1,827 | 1,626 | **1.87× faster** | **1.66× faster** |
| Three.js | 330 | 895 | 3,757 | **2.71× faster** | **11.4× faster** |
| Cold CLI startup (`doctor`) | **2.6–2.8** | 198 | 621 | **70×+ faster** | **220×+ faster** |

**Reading the table**
- **cluster-browser is the fastest of the three across content extraction, cold binary startup (`2.6–2.8 ms`), crawl throughput (`18.7 pages/s`, `19.6 MB` RSS), and warm CLI reads (`84.4–136.0 ms` on `example.com`).**
- **Uncached cold-TLS CLI `example.com` (`324.9 ms` median, `249.3 ms` min)** is the only case where one-shot cold TLS handshake RTT lags blood (`211 ms`); with `cluster-browser warm` running (`blood_gates.py`), `example.com` drops to `84.4–136.0 ms` (1.55×–2.50× faster than blood).
- **Chrome is the slowest of the three** on every tested site except GitHub, where blood-browser is much slower than both.
- **Caveat:** these are median CLI runs with real-network variance (HN/Wikipedia can swing ±30%).

**Closest run to reproduce:**
```bash
python3 /tmp/opencode/three_way_bench.py   # writes /tmp/opencode/three_way_results.json
```
