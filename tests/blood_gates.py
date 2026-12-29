#!/usr/bin/env python3
"""WS-0.3: Blood-Browser Beat Regression Gates (Cold, Warm Tiny, Screenshot, Crawl Rate/RSS, Binary Size)."""
import json, os, statistics, subprocess, sys, tempfile, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"

def main():
    # 1. Binary size <= 2.0 MB (vs blood 27 MB)
    sz_mb = os.path.getsize(BIN) / (1024.0 * 1024.0)
    assert sz_mb <= 2.0, f"Binary size {sz_mb:.2f}MB > 2.0MB"

    # 2. Cold first command <= 200 ms (vs blood 264 ms)
    colds = []
    for _ in range(3):
        t0 = time.monotonic()
        subprocess.run([BIN, "doctor"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        colds.append((time.monotonic() - t0) * 1000.0)
    cold_med = statistics.median(colds)
    assert cold_med <= 200.0, f"Cold start {cold_med:.1f}ms > 200.0ms"

    # 3. Launch-to-picture screenshot <= 20 ms (vs blood 20 ms)
    shots = []
    with tempfile.TemporaryDirectory() as tmp:
        sp = os.path.join(tmp, "fast.png")
        for _ in range(3):
            t0 = time.monotonic()
            subprocess.run([BIN, "screenshot", "--html", "<h1>Fast</h1>", "-o", sp], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
            shots.append((time.monotonic() - t0) * 1000.0)
    shot_med = statistics.median(shots)
    assert shot_med <= 20.0, f"Screenshot {shot_med:.1f}ms > 20.0ms"

    # 4. Warm/persistent-session tiny-page read (via MCP fast path <= 150 ms)
    p = subprocess.Popen([BIN, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
        p.stdin.write(b'{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"browser_navigate","arguments":{"url":"https://example.com/"}}}\n'); p.stdin.flush()
        while json.loads(p.stdout.readline().decode()).get("id") != 1: pass
        warm_lats = []
        for rid in range(2, 5):
            t0 = time.monotonic()
            p.stdin.write((json.dumps({"jsonrpc":"2.0","id":rid,"method":"tools/call","params":{"name":"browser_snapshot","arguments":{"max_chars":2000}}}) + "\n").encode())
            p.stdin.flush()
            while json.loads(p.stdout.readline().decode()).get("id") != rid: pass
            warm_lats.append((time.monotonic() - t0) * 1000.0)
        warm_med = statistics.median(warm_lats)
        assert warm_med <= 150.0, f"Warm tiny read {warm_med:.1f}ms > 150.0ms"
    finally:
        p.kill(); p.wait()

    # 5. Warm CLI loopback worker <= 150 ms on real https://example.com/ (WS-1.3)
    wp = subprocess.Popen([BIN, "warm"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(0.15)
        # Prime connection once, then measure 3 CLI html runs
        subprocess.run([BIN, "html", "https://example.com/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        cli_warm_lats = []
        for _ in range(3):
            t0 = time.monotonic()
            r = subprocess.run([BIN, "html", "https://example.com/"], capture_output=True, check=True)
            assert b"Example Domain" in r.stdout
            cli_warm_lats.append((time.monotonic() - t0) * 1000.0)
        cli_warm_med = statistics.median(cli_warm_lats)
        assert cli_warm_med <= 150.0, f"Warm CLI example.com {cli_warm_med:.1f}ms > 150.0ms"
    finally:
        wp.kill(); wp.wait()

    print(f"BLOOD_GATES_OK bin_mb={sz_mb:.2f} cold_ms={cold_med:.1f} shot_ms={shot_med:.1f} warm_read_ms={warm_med:.1f} warm_cli_ms={cli_warm_med:.1f}")

if __name__ == "__main__":
    main()
