#!/usr/bin/env python3
"""CT1-CT5 Content-Truth & 50-Site Corpus Benchmark Harness (100% Pure Cluster, 0 Chrome)."""
import http.server, json, os, re, subprocess, sys, threading, time
from corpus_50 import CORPUS, API_ENDPOINTS

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"
ORACLE_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle")
PAGE_MAP = {path: html for _, path, _, html, _, _ in CORPUS}

class CorpusH(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path in API_ENDPOINTS:
            b = API_ENDPOINTS[self.path].encode()
        else:
            b = PAGE_MAP.get(self.path, "<html><body>Missing</body></html>").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)
    def log_message(self, *a): pass

srv = http.server.HTTPServer(("127.0.0.1", 0), CorpusH)
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()

p = subprocess.Popen([BIN, "mcp", "--allow-localhost"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
rid = 0

def call(name, args):
    global rid
    rid += 1
    p.stdin.write((json.dumps({"jsonrpc":"2.0","id":rid,"method":"tools/call","params":{"name":name,"arguments":args}}) + "\n").encode())
    p.stdin.flush()
    return json.loads(p.stdout.readline().decode())["result"]

def tok_set(s):
    return set(w.lower() for w in re.findall(r"[A-Za-z0-9_]+", s) if len(w) >= 2)

try:
    p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
    lats = []
    passed = 0
    bot_flagged = 0
    for cat, path, label, _, tokens, is_bot in CORPUS:
        slug = path.lstrip("/")
        with open(os.path.join(ORACLE_DIR, f"{slug}.json")) as f:
            golden = json.load(f)
        u = f"http://127.0.0.1:{port}{path}"
        t0 = time.monotonic()
        nav = call("browser_navigate", {"url": u})
        dt = (time.monotonic() - t0) * 1000.0
        txt = nav["content"][0]["text"]
        rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
        assert rep["chromium_spawns"] == 0, rep
        ln = rep["last_navigate"]
        assert ln["status"] == 200, f"CT2 status fail on {label}: {rep}"
        if is_bot:
            # C5: anti-bot shell must NEVER silently report empty=false/no error
            assert ln["error"] == "BOT_CHALLENGE", f"CT5 bot challenge not flagged on {label}: {rep}"
            assert ln["empty"] is True, f"CT5 bot challenge empty!=true on {label}: {rep}"
            bot_flagged += 1
        else:
            assert ln["empty"] is False, f"CT2 empty fail on {label}: {rep}"
            assert ln["visible_text_bytes"] >= 3, f"CT5 visible_text_bytes too low on {label}: {rep}"
            for tok in tokens:
                assert tok in txt, f"CT1 token {tok!r} missing on {label}: {txt}"
            # CT1 >= 90% token overlap with golden oracle
            got_toks = tok_set(txt)
            exp_toks = golden["tokens_top_k"]
            if exp_toks:
                hits = sum(1 for t in exp_toks if t in got_toks)
                overlap = hits / len(exp_toks)
                assert overlap >= 0.90, f"CT1 oracle overlap {overlap:.2f} < 0.90 on {label}: {exp_toks} vs {got_toks}"
        assert dt <= 10000.0, f"C8 site > 10s on {label}: {dt:.1f}ms"
        lats.append(dt)
        passed += 1
    lats.sort()
    p95 = lats[int(0.95 * (len(lats) - 1))]
    assert p95 < 2000.0, f"CT3 p95 too slow: {p95:.1f}ms"
    print(f"CONTENT_TRUTH_OK sites={passed} bot_flagged={bot_flagged} ct2_empty=0 chromium_spawns=0 p95_ms={p95:.1f}")
finally:
    p.kill(); p.wait()
    srv.shutdown()
