#!/usr/bin/env python3
"""WS-0.1: CLI command latency profiler (cold, html, markdown, screenshot, HN)."""
import os, statistics, subprocess, sys, tempfile, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"

def bench(cmd, runs=3):
    lats = []
    out_len = 0
    for _ in range(runs):
        t0 = time.monotonic()
        r = subprocess.run(cmd, capture_output=True)
        dt = (time.monotonic() - t0) * 1000.0
        assert r.returncode == 0, f"cmd failed: {cmd} stderr={r.stderr.decode()}"
        lats.append(dt)
        out_len = len(r.stdout)
    return min(lats), statistics.median(lats), max(lats), out_len

def main():
    with tempfile.TemporaryDirectory() as tmp:
        shot_p = os.path.join(tmp, "shot.png")
        cases = [
            ("cold_doctor", [BIN, "doctor"]),
            ("example_html", [BIN, "html", "https://example.com/"]),
            ("example_md", [BIN, "markdown", "https://example.com/"]),
            ("hn_html", [BIN, "html", "https://news.ycombinator.com/item?id=51098769"]),
            ("shot_local", [BIN, "screenshot", "--html", "<h1>Fast</h1>", "-o", shot_p]),
        ]
        for name, cmd in cases:
            mn, md, mx, ln = bench(cmd, 3)
            print(f"CLI_PROFILE {name:14s} min={mn:7.1f}ms med={md:7.1f}ms max={mx:7.1f}ms bytes={ln}")

if __name__ == "__main__":
    main()
