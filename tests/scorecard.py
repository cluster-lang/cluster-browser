#!/usr/bin/env python3
"""Mega-Plan 10/10 verification & domain scorecard for cluster-browser MCP."""
import json, os, subprocess, sys, tempfile

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"
p = subprocess.Popen([BIN, "mcp", "--allow-localhost"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
rid = 0

def rpc(method, params=None):
    global rid
    rid += 1
    p.stdin.write((json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}}) + "\n").encode())
    p.stdin.flush()
    return json.loads(p.stdout.readline().decode())

try:
    init = rpc("initialize", {})["result"]
    assert "instructions" in init, "Missing initialize.instructions"

    tlist = rpc("tools/list")["result"]["tools"]
    assert len(tlist) >= 85, f"Expected >=85 tools, got {len(tlist)}"
    for t in tlist:
        assert "inputSchema" in t and "outputSchema" in t and "annotations" in t, f"Incomplete schema on {t['name']}"

    # Test structuredContent, screenshot MCP image block, visual_diff, HAR, encrypted export/import, expect fail
    tmp = tempfile.mkdtemp(prefix="cb_score_")
    r_nav = rpc("tools/call", {"name": "browser_navigate", "arguments": {"url": "about:blank"}})["result"]
    assert "structuredContent" in r_nav, "Missing structuredContent"

    shot1 = os.path.join(tmp, "s1.png")
    r_img = rpc("tools/call", {"name": "browser_screenshot", "arguments": {"path": shot1}})["result"]
    assert any(c.get("type") == "image" for c in r_img["content"]), f"Missing MCP image block: {r_img}"

    r_vd = rpc("tools/call", {"name": "browser_visual_diff", "arguments": {"before": shot1, "after": shot1, "diff_path": os.path.join(tmp, "diff.png")}})["result"]
    assert '"changed_pixels":0' in r_vd["content"][0]["text"], r_vd

    r_exp = rpc("tools/call", {"name": "browser_expect", "arguments": {"kind": "title_contains", "value": "MISSING_TITLE"}})["result"]
    assert "EXPECTATION_FAILED" in r_exp["content"][0]["text"], r_exp

    enc_p = os.path.join(tmp, "sess.enc")
    r_se = rpc("tools/call", {"name": "browser_session_export", "arguments": {"path": enc_p, "passphrase_ref": "k1"}})["result"]
    assert '"encrypted":true' in r_se["content"][0]["text"], r_se
    r_si = rpc("tools/call", {"name": "browser_session_import", "arguments": {"path": enc_p, "passphrase_ref": "k1"}})["result"]
    assert '"imported":true' in r_si["content"][0]["text"], r_si

    r_har = rpc("tools/call", {"name": "browser_har_export", "arguments": {}})["result"]
    assert '"version":"1.2"' in r_har["content"][0]["text"], r_har

    r_st = rpc("tools/call", {"name": "browser_state", "arguments": {}})["result"]
    assert "content_hash" in r_st["content"][0]["text"], r_st

    print(f"SCORECARD_OK tools={len(tlist)} schema_100pct=true structuredContent=true image_block=true visual_diff=true har=true encrypted_session=true")
finally:
    p.kill()
    p.wait()
