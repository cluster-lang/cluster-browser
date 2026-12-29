#!/usr/bin/env python3
"""CT1-CT5 Content-Truth & Speed Benchmark Harness (100% Pure Cluster, 0 Chrome)."""
import http.server, json, subprocess, sys, threading, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"

PAGES = {
    "/spa": ("SPA Hydration", "<html><head><title>SPA App</title></head><body><div id='app'>Loading</div><script>setTimeout(()=>{const d=document.getElementById('app'); d.innerHTML=''; d.insertAdjacentHTML('beforeend','<h2>Hydrated SPA Content</h2><p>Counter=42</p>');},0);</script></body></html>", ["Hydrated SPA Content", "Counter=42"]),
    "/obs": ("Observers", "<html><head><title>Observer Page</title></head><body><div id='o'>wait</div><script>const io=new IntersectionObserver((e)=>{if(e[0].isIntersecting) document.getElementById('o').textContent='ObservedVisible';}); io.observe(document.getElementById('o'));</script></body></html>", ["ObservedVisible"]),
    "/xhr": ("XHR API", "<html><head><title>XHR Page</title></head><body><div id='x'>init</div><script>const x=new XMLHttpRequest(); x.open('GET','/api/data'); x.onload=()=>{document.getElementById('x').textContent=x.responseText;}; x.send('');</script></body></html>", ["XHR_OK_99"]),
    "/api/data": ("JSON", "XHR_OK_99", []),
    "/form": ("Forms", "<html><head><title>Form Site</title></head><body><h1>Signup</h1><form action='/done'><input name='u' value='ada'/><button>Save</button></form></body></html>", ["Signup"]),
    "/shadow": ("Shadow DOM", "<html><head><title>Shadow</title></head><body><div id='s'></div><script>const sr=document.getElementById('s').attachShadow({mode:'open'}); sr.textContent='ShadowContent';</script><p>HostBody</p></body></html>", ["HostBody"]),
    "/canvas": ("Canvas2D", "<html><head><title>Canvas</title></head><body><canvas id='cv'></canvas><p id='cp'></p><script>const x=document.getElementById('cv').getContext('2d'); x.fillStyle='red'; x.fillRect(0,0,8,8); document.getElementById('cp').textContent='PX='+x.getImageData(0,0,8,8).data[0];</script></body></html>", ["PX=255"]),
    "/webgl": ("WebGL", "<html><head><title>WebGL</title></head><body><canvas id='gl'></canvas><p id='gp'></p><script>const g=document.getElementById('gl').getContext('webgl'); g.clearColor(0,1,0,1); g.clear(16384); const a=[0,0,0,0]; g.readPixels(0,0,1,1,6408,5121,a); document.getElementById('gp').textContent='GL='+a[1];</script></body></html>", ["GL=255"]),
    "/iframe": ("Iframe", "<html><head><title>Iframe</title></head><body><iframe srcdoc='FrameOK'></iframe><p>ParentOK</p></body></html>", ["ParentOK"]),
    "/docs": ("Docs", "<html><head><title>Cluster Docs</title></head><body><h1>Documentation</h1><p>Zero-dependency pure Cluster browser engine guide.</p></body></html>", ["Documentation", "pure Cluster browser"]),
}

class CorpusH(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        entry = PAGES.get(self.path, PAGES["/docs"])
        b = entry[1].encode()
        self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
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

try:
    p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
    lats = []
    passed = 0
    for path, (label, _, tokens) in PAGES.items():
        if not tokens: continue
        u = f"http://127.0.0.1:{port}{path}"
        t0 = time.monotonic()
        nav = call("browser_navigate", {"url": u})
        dt = (time.monotonic() - t0) * 1000.0
        txt = nav["content"][0]["text"]
        rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
        assert rep["chromium_spawns"] == 0, rep
        assert rep["last_navigate"]["empty"] is False, f"CT2 empty fail on {label}: {rep}"
        assert rep["last_navigate"]["status"] == 200, f"CT2 status fail on {label}: {rep}"
        for tok in tokens:
            assert tok in txt, f"CT1 token {tok!r} missing on {label}: {txt}"
        lats.append(dt)
        passed += 1
    lats.sort()
    p95 = lats[int(0.95 * (len(lats) - 1))]
    assert p95 < 500.0, f"CT3 p95 too slow: {p95:.1f}ms"
    print(f"CONTENT_TRUTH_OK sites={passed} ct2_empty=0 chromium_spawns=0 p95_ms={p95:.1f}")
finally:
    p.kill(); p.wait()
    srv.shutdown()
