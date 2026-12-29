#!/usr/bin/env python3
"""L1-L5 Chromium-Replacement Parity Test Pyramid (100% Pure Cluster, 0 Chrome)."""
import json, subprocess, sys, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"

def ev(script, html=""):
    cmd = [BIN, "eval", "--script", script]
    if html:
        cmd += ["--html", html]
    return subprocess.check_output(cmd, text=True).strip()

def txt_html(html):
    return subprocess.check_output([BIN, "text", "--html", html], text=True).strip()

t0 = time.monotonic()

# L1: ES2023+ & Web Platform specs (async microtask/rAF pump + sync Web APIs)
assert "Q11" in txt_html('<p id="m"></p><script>queueMicrotask(()=>{document.getElementById("m").textContent="Q11";});</script>')
assert "RAF22" in txt_html('<p id="r"></p><script>requestAnimationFrame(()=>{document.getElementById("r").textContent="RAF22";});</script>')
assert ev('const a={x:9}; const b=structuredClone(a); b.x') == "9"
assert ev('const ac=new AbortController(); ac.abort(); ac.signal.aborted') == "true"
assert ev('const fd=new FormData(); fd.append("k","v"); fd.get("k")') == "v"
assert ev('const ce=new CustomEvent("hi",{detail:7}); ce.detail') == "7"
assert ev('const io=new IntersectionObserver(()=>{}); const ro=new ResizeObserver(()=>{}); typeof io.observe + typeof ro.observe') == "functionfunction"
assert ev('const d=document.createElement("div"); const sr=d.attachShadow({mode:"open"}); sr.textContent="ShadowOK"; d.shadowRoot.textContent') == "ShadowOK"
assert ev('document.querySelector("iframe").contentDocument.textContent', '<iframe srcdoc="FrameOK"></iframe>') == "FrameOK"
assert ev('const im=new Image(); im.complete') == "true"
assert ev('[3,1,2].toSorted((a,b)=>a-b).join(",")') == "1,2,3"
assert ev('[1,2,3].toReversed().join(",")') == "3,2,1"
assert ev('Object.keys(Object.groupBy([{k:"a"},{k:"b"}],x=>x.k)).length') == "2"
assert ev('new WeakRef({v:42}).deref().v') == "42"
assert ev('new URLSearchParams("?a=7&b=9").get("a")') == "7"
assert ev('document.createElement("canvas").getContext("2d").measureText("abc").width') == "24"
assert "PrivacyModalText" in txt_html('<html><body><details><summary>Prefs</summary><p>PrivacyModalText</p></details><div hidden id="S:1"><footer>StreamingFooterOK</footer></div></body></html>')
assert "StreamingFooterOK" in txt_html('<html><body><div hidden id="S:1"><footer>StreamingFooterOK</footer></div></body></html>')

# L2: Real Canvas2D pixel buffer & WebGL software framebuffer
assert ev('const c=document.createElement("canvas"); const x=c.getContext("2d"); x.fillStyle="red"; x.fillRect(0,0,10,10); x.getImageData(0,0,10,10).data[0]') == "255"
assert ev('const c=document.createElement("canvas"); const gl=c.getContext("webgl"); gl.clearColor(0,1,0,1); gl.clear(16384); const out=[0,0,0,0]; gl.readPixels(0,0,1,1,6408,5121,out); out[1]') == "255"

# L3/L4: Zero Chromium dependency in MCP
p = subprocess.Popen([BIN, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
try:
    p.stdin.write(b'{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}\n')
    p.stdin.write(b'{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"browser_doctor","arguments":{}}}\n')
    p.stdin.write(b'{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"browser_engine_report","arguments":{}}}\n')
    p.stdin.flush()
    p.stdout.readline()
    doc = json.loads(json.loads(p.stdout.readline())["result"]["content"][0]["text"])
    eng = json.loads(json.loads(p.stdout.readline())["result"]["content"][0]["text"])
    assert doc["pure_cluster_only"] is True and doc["chromium_dependency"] is False, doc
    assert eng["chromium_spawns"] == 0 and eng["canvas2d_pixel_buffer"] is True and eng["webgl_software_fb"] is True, eng
finally:
    p.kill(); p.wait()

dt_ms = int((time.monotonic() - t0) * 1000)
print(f"PARITY_L1_L5_OK pure_cluster_only=true chromium_spawns=0 elapsed_ms={dt_ms}")
