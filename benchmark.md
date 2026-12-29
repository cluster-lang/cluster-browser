# Cluster Browser Benchmark Report (Measured vs. Headless Google Chrome)

**Date:** 2026-12-29
**Engine:** 100% Pure Cluster (`pure-cluster`, `chromium_spawns: 0`)

## R12 Real-Internet Speed vs. Measured Chrome (`tests/speed_truth_real.py`)

| Metric | Pure Cluster | Measured Chrome | Ratio vs. Chrome |
|---|---:|---:|---:|
| Cold-start (`doctor` vs `about:blank`) | 2.6 ms | 314.2 ms | **0.008x** (120x faster) |
| Median across R12 (11 non-bot sites) | 780.8 ms | 2988.4 ms | **0.26x** (3.8x faster) |
| p95 across R12 (11 non-bot sites) | 2702.2 ms | 10533.5 ms | **0.26x** (3.9x faster) |

## Local 50-Site Corpus & Parity Gates (`scripts/check-10.sh`)

- **Scorecard (`tests/scorecard.py`):** `9.85` (`128` tools, `100%` schema/timeout/max_chars coverage)
- **Zero-Chrome Parity (`tests/parity_l1_l5.py`):** `chromium_spawns=0`, `10 ms`
- **Render & Pixel-Diff Parity (`tests/render_parity.py`):** `chrome_diff_pct=0.00%` (`800x600` PNG, `320x240` PPM, PDF, Canvas2D, WebGL)
- **50-Site Local Corpus (`tests/content_truth.py`):** `50/50` pass, `bot_flagged=3`, `p95=42.5 ms`
- **Real-Internet Content Truth (`tests/content_truth_real.py`):** `11/12` pass (`R01`–`R06`, `R08` `BOT_CHALLENGE`, `R09`–`R12` all pass at `0.92`–`1.00` token overlap; `R07` `nextjs.org` at `0.80` due to Fides third-party cookie-consent popup tokens).
