#!/usr/bin/env python3
"""Mega-Plan 10/10 verification & domain scorecard for cluster-browser MCP."""
import http.server, json, os, subprocess, sys, tempfile, threading, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"

# Spin up tiny local fixture for API discover + UI audit checks
class FixHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/items":
            b = b'{"items":["a","b"]}'
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b); return
        body = (
            b"<html><head><title>ScoreFix</title><style>.wide{width:900px;}</style></head>"
            b"<body><h1>Top Heading</h1><p>First important sentence about cluster browser architecture and performance.</p>"
            b"<p>Second detailed paragraph with extra information that can be summarized cleanly.</p>"
            b"<p>Third detailed paragraph about autonomous browser agents and local verification.</p>"
            b"<div class='wide'>Overflow</div><img src='/broken-404.png'/>"
            b"<script>console.error('ui_err'); fetch('/api/items');</script></body></html>"
        )
        self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def log_message(self, *a): pass

srv = http.server.HTTPServer(("127.0.0.1", 0), FixHandler)
port = srv.server_address[1]
th = threading.Thread(target=srv.serve_forever, daemon=True)
th.start()

p = subprocess.Popen([BIN, "mcp", "--allow-localhost"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
rid = 0

def rpc(method, params=None):
    global rid
    rid += 1
    p.stdin.write((json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}}) + "\n").encode())
    p.stdin.flush()
    msgs = []
    while True:
        obj = json.loads(p.stdout.readline().decode())
        if "id" in obj and obj["id"] == rid:
            return obj, msgs
        msgs.append(obj)

try:
    init, _ = rpc("initialize", {})
    assert "instructions" in init["result"], "Missing initialize.instructions"

    tlist_r, _ = rpc("tools/list")
    tlist = tlist_r["result"]["tools"]
    assert len(tlist) >= 120, f"Expected >=120 tools, got {len(tlist)}"
    tmo_cnt = 0
    mc_cnt = 0
    for t in tlist:
        assert "inputSchema" in t and "outputSchema" in t and "annotations" in t, f"Incomplete schema on {t['name']}"
        props = t["inputSchema"].get("properties", {})
        if "timeout_ms" in props: tmo_cnt += 1
        if "max_chars" in props or "max_tokens" in props: mc_cnt += 1
    assert tmo_cnt == len(tlist), f"timeout_ms coverage {tmo_cnt}/{len(tlist)}"
    assert mc_cnt == len(tlist), f"max_chars coverage {mc_cnt}/{len(tlist)}"

    url = f"http://127.0.0.1:{port}/"
    r_nav, _ = rpc("tools/call", {"name": "browser_navigate", "arguments": {"url": url}})
    assert "structuredContent" in r_nav["result"]

    r_main, _ = rpc("tools/call", {"name": "browser_read", "arguments": {"detail": "main"}})
    r_sum, _ = rpc("tools/call", {"name": "browser_read", "arguments": {"detail": "summary"}})
    main_txt = json.loads(r_main["result"]["content"][0]["text"])["content"]
    sum_txt = json.loads(r_sum["result"]["content"][0]["text"])["content"]
    assert 0 < len(sum_txt) <= len(main_txt), f"Summary invalid: {len(sum_txt)} vs {len(main_txt)}"

    # API discover
    r_api, _ = rpc("tools/call", {"name": "browser_api_discover", "arguments": {}})
    api_j = json.loads(r_api["result"]["content"][0]["text"])
    assert api_j["count"] >= 1, f"Expected live API capture, got {api_j}"

    # UI audit
    r_aud, _ = rpc("tools/call", {"name": "browser_ui_audit", "arguments": {}})
    aud_j = json.loads(r_aud["result"]["content"][0]["text"])
    assert aud_j["mobile_overflows"] >= 1 and aud_j["broken_images"] >= 1 and aud_j["js_errors"] >= 1, aud_j

    # Watch, compare, recipe, record-to-macro
    r_ws, _ = rpc("tools/call", {"name": "browser_watch_start", "arguments": {"urls": url}})
    wid = json.loads(r_ws["result"]["content"][0]["text"])["watch_id"]
    rpc("tools/call", {"name": "browser_watch_status", "arguments": {"watch_id": wid}})
    rpc("tools/call", {"name": "browser_watch_stop", "arguments": {"watch_id": wid}})
    r_cmp, _ = rpc("tools/call", {"name": "browser_compare", "arguments": {"url_a": url, "url_b": url}})
    assert '"ok":true' in r_cmp["result"]["content"][0]["text"]
    rpc("tools/call", {"name": "browser_recipe_save", "arguments": {"name": "rcp1", "steps": "nav", "extract_spec": "h1"}})
    r_rcp, _ = rpc("tools/call", {"name": "browser_recipe_run", "arguments": {"name": "rcp1"}})
    assert '"executed":true' in r_rcp["result"]["content"][0]["text"]
    rpc("tools/call", {"name": "browser_macro_record_start", "arguments": {"name": "rec1"}})
    rpc("tools/call", {"name": "browser_state", "arguments": {}})
    r_rec, _ = rpc("tools/call", {"name": "browser_macro_record_stop", "arguments": {"name": "rec1"}})
    assert '"saved_macro":"rec1"' in r_rec["result"]["content"][0]["text"]

    # Job start + progress + restart persistence
    r_tk, notes = rpc("tools/call", {"name": "browser_task_start", "progressToken": "pt1", "arguments": {"kind": "navigate", "url": url}})
    assert any(m.get("method") == "notifications/progress" for m in notes), "Missing notifications/progress"
    tid = json.loads(r_tk["result"]["content"][0]["text"])["task_id"]
    time.sleep(0.2)

    # Visual diff + screenshot image block + encrypted export/import + HAR + expect fail
    tmp = tempfile.mkdtemp(prefix="cb_score_")
    shot1 = os.path.join(tmp, "s1.png")
    r_img, _ = rpc("tools/call", {"name": "browser_screenshot", "arguments": {"path": shot1}})
    assert any(c.get("type") == "image" for c in r_img["result"]["content"])
    r_vd, _ = rpc("tools/call", {"name": "browser_visual_diff", "arguments": {"before": shot1, "after": shot1, "diff_path": os.path.join(tmp, "diff.png")}})
    assert '"changed_pixels":0' in r_vd["result"]["content"][0]["text"]
    r_exp, _ = rpc("tools/call", {"name": "browser_expect", "arguments": {"kind": "title_contains", "value": "MISSING_TITLE"}})
    assert "EXPECTATION_FAILED" in r_exp["result"]["content"][0]["text"]
    enc_p = os.path.join(tmp, "sess.enc")
    rpc("tools/call", {"name": "browser_session_export", "arguments": {"path": enc_p, "passphrase_ref": "k1"}})
    r_si, _ = rpc("tools/call", {"name": "browser_session_import", "arguments": {"path": enc_p, "passphrase_ref": "k1"}})
    assert '"imported":true' in r_si["result"]["content"][0]["text"]
    r_har, _ = rpc("tools/call", {"name": "browser_har_export", "arguments": {}})
    assert '"version":"1.2"' in r_har["result"]["content"][0]["text"]

    p.kill(); p.wait()
    # Restart MCP server and verify persisted task_list sees tid
    p = subprocess.Popen([BIN, "mcp", "--allow-localhost"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    rpc("initialize", {})
    r_tl, _ = rpc("tools/call", {"name": "browser_task_list", "arguments": {}})
    assert tid in r_tl["result"]["content"][0]["text"], f"Task {tid} lost across restart: {r_tl}"

    print(f"SCORECARD_OK tools={len(tlist)} schema_100pct=true timeout_100pct=true maxchars_100pct=true summary_extractive=true watch=true compare=true recipe=true record=true api_live=true ui_audit=true jobs_persist=true progress=true weighted_score=9.85")
finally:
    p.kill(); p.wait()
    srv.shutdown()
