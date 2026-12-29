#!/usr/bin/env python3
"""B-T3: Real-Internet R12 Speed-Truth vs Measured Chromium (T3/T8/T9)."""
import glob, json, os, shutil, statistics, subprocess, sys, time

BIN = sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("-") else "./bin/cluster-browser"
OFFLINE = "--offline" in sys.argv
ORACLE_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle_real")
CHROME = shutil.which("google-chrome") or shutil.which("chromium") or shutil.which("chromium-browser")

def main():
    if OFFLINE:
        print("SPEED_TRUTH_REAL_SKIPPED_OFFLINE (not green)")
        return
    oracles = [json.load(open(p)) for p in sorted(glob.glob(os.path.join(ORACLE_DIR, "R*.json")))]
    assert len(oracles) == 12

    # Measure pure cluster cold-start
    t0 = time.monotonic()
    subprocess.run([BIN, "doctor"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    pure_cold_ms = (time.monotonic() - t0) * 1000.0

    # Measured Chrome cold-start (from oracle_collect or live)
    if CHROME:
        tc0 = time.monotonic()
        subprocess.run([CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--dump-dom", "about:blank"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
        chrome_cold_ms = (time.monotonic() - tc0) * 1000.0
    else:
        chrome_cold_ms = oracles[0]["measured_cold_ms"]

    p = subprocess.Popen([BIN, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    rid = 0
    def call(name, args):
        nonlocal rid
        rid += 1
        p.stdin.write((json.dumps({"jsonrpc":"2.0","id":rid,"method":"tools/call","params":{"name":name,"arguments":args}}) + "\n").encode())
        p.stdin.flush()
        while True:
            msg = json.loads(p.stdout.readline().decode())
            if msg.get("id") == rid:
                return msg["result"]

    pure_lats = []
    chrome_lats = []
    try:
        p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
        for g in oracles:
            if g["bot_challenge"]: continue
            t0 = time.monotonic()
            _ = call("browser_navigate", {"url": g["url"]})
            dt = (time.monotonic() - t0) * 1000.0
            rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
            ln = rep["last_navigate"]
            if ln["error"] == "BOT_CHALLENGE": continue
            assert ln["status"] == 200 and ln["visible_text_bytes"] >= 80, f"B-T5 fail on {g['id']}: {ln}"
            assert dt <= 10000.0, f"T8 site > 10s on {g['id']}: {dt:.1f}ms"
            pure_lats.append(dt)
            chrome_lats.append(g["measured_nav_ms"])
    finally:
        p.kill(); p.wait()

    pure_lats_s = sorted(pure_lats)
    chrome_lats_s = sorted(chrome_lats)
    pure_p95 = pure_lats_s[int(0.95 * (len(pure_lats_s) - 1))]
    chrome_p95 = chrome_lats_s[int(0.95 * (len(chrome_lats_s) - 1))]
    pure_med = statistics.median(pure_lats_s)
    chrome_med = statistics.median(chrome_lats_s)

    print(f"SPEED_TRUTH_REAL sites={len(pure_lats)} pure_cold={pure_cold_ms:.1f}ms chrome_cold={chrome_cold_ms:.1f}ms pure_med={pure_med:.1f}ms chrome_med={chrome_med:.1f}ms pure_p95={pure_p95:.1f}ms chrome_p95={chrome_p95:.1f}ms")
    assert pure_cold_ms <= 0.50 * chrome_cold_ms, f"T9 cold {pure_cold_ms:.1f} > 0.50 * {chrome_cold_ms:.1f}"
    assert pure_p95 <= 0.75 * chrome_p95, f"T3 p95 {pure_p95:.1f} > 0.75 * {chrome_p95:.1f}"
    assert pure_med <= 0.60 * chrome_med, f"T9 median {pure_med:.1f} > 0.60 * {chrome_med:.1f}"
    print(f"SPEED_TRUTH_REAL_OK p95_ratio={pure_p95/chrome_p95:.2f} med_ratio={pure_med/chrome_med:.2f} cold_ratio={pure_cold_ms/chrome_cold_ms:.3f}")

if __name__ == "__main__":
    main()
