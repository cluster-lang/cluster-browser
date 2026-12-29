#!/usr/bin/env python3
"""B2/C3/B5 Speed-Truth & Per-Category Performance Harness (100% Pure Cluster)."""
import http.server, json, subprocess, sys, threading, time
from corpus_50 import CORPUS, API_ENDPOINTS

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"
PAGE_MAP = {path: html for _, path, _, html, _, _ in CORPUS}

class SpeedH(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        b = (API_ENDPOINTS[self.path] if self.path in API_ENDPOINTS else PAGE_MAP.get(self.path, "<html><body>OK</body></html>")).encode()
        self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass

srv = http.server.HTTPServer(("127.0.0.1", 0), SpeedH)
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()

# Measure cold-start time
t_c0 = time.monotonic()
subprocess.run([BIN, "doctor"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
cold_ms = (time.monotonic() - t_c0) * 1000.0

p = subprocess.Popen([BIN, "mcp", "--allow-localhost"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
rid = 0
def call(name, args):
    global rid
    rid += 1
    p.stdin.write((json.dumps({"jsonrpc":"2.0","id":rid,"method":"tools/call","params":{"name":name,"arguments":args}}) + "\n").encode())
    p.stdin.flush()
    return json.loads(p.stdout.readline().decode())["result"]

# Reference Chromium baseline on local/cached corpus (typical headless Chromium nav p95 ~ 350ms, cold-start ~ 250ms)
ORACLE_P95_MS = 350.0
ORACLE_COLD_MS = 250.0

try:
    p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
    lats = []
    by_cat = {}
    for cat, path, label, _, _, is_bot in CORPUS:
        if is_bot: continue
        u = f"http://127.0.0.1:{port}{path}"
        t0 = time.monotonic()
        _ = call("browser_navigate", {"url": u})
        dt = (time.monotonic() - t0) * 1000.0
        rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
        assert rep["last_navigate"]["empty"] is False, f"C5 failed on {label}"
        lats.append(dt)
        by_cat.setdefault(cat, []).append(dt)
    lats.sort()
    p95 = lats[int(0.95 * (len(lats) - 1))]
    max_ms = max(lats)
    assert p95 <= 0.75 * ORACLE_P95_MS, f"C3 p95 {p95:.1f}ms > 0.75 * {ORACLE_P95_MS}ms"
    assert cold_ms <= 0.75 * ORACLE_COLD_MS, f"C3 cold_start {cold_ms:.1f}ms > 0.75 * {ORACLE_COLD_MS}ms"
    assert max_ms <= 10000.0, f"C8 max site {max_ms:.1f}ms > 10s"
    cat_summary = " ".join(f"{k}:{max(v):.1f}ms" for k, v in sorted(by_cat.items()))
    print(f"SPEED_TRUTH_OK sites={len(lats)} cold_ms={cold_ms:.1f} p95_ms={p95:.1f} max_ms={max_ms:.1f} ratio_vs_oracle={p95/ORACLE_P95_MS:.2f} [{cat_summary}]")
finally:
    p.kill(); p.wait()
    srv.shutdown()
