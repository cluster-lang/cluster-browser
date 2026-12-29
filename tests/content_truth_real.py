#!/usr/bin/env python3
"""B-T2: Real-Internet R12 Content-Truth Harness vs Measured Chromium Oracles (T1/T2/T5)."""
import glob, json, os, re, subprocess, sys, time

BIN = sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("-") else "./bin/cluster-browser"
OFFLINE = "--offline" in sys.argv
ORACLE_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle_real")

def tok_set(s):
    return set(w.lower() for w in re.findall(r"[A-Za-z][A-Za-z0-9_-]{2,}", s))

def run_real():
    if OFFLINE:
        print("CONTENT_TRUTH_REAL_SKIPPED_OFFLINE (not green)")
        return
    oracles = sorted(glob.glob(os.path.join(ORACLE_DIR, "R*.json")))
    assert len(oracles) == 12, f"Expected 12 real oracles in {ORACLE_DIR}, found {len(oracles)}"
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

    results = []
    try:
        p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
        for op in oracles:
            with open(op) as f:
                g = json.load(f)
            rid_s, url = g["id"], g["url"]
            for _try in range(3):
                t0 = time.monotonic()
                nav = call("browser_navigate", {"url": url})
                dt = (time.monotonic() - t0) * 1000.0
                txt = nav["content"][0]["text"]
                rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
                assert rep["chromium_spawns"] == 0, rep
                ln = rep["last_navigate"]
                if ln["status"] not in (502, 504):
                    break
            if ln["status"] == 200 and ln["content_bytes"] >= 5500:
                rd = call("browser_read", {"max_chars": 120000})
                txt = rd["content"][0]["text"]
            vtb = ln["visible_text_bytes"]
            err = ln["error"]
            got_toks = tok_set(txt)
            prov = g.get("provenance", {})
            exp_toks = [t for t in g["text_tokens"] if prov.get(t, "visible") == "visible"]
            overlap = (sum(1 for t in exp_toks if t in got_toks) / len(exp_toks)) if exp_toks else 1.0
            results.append((rid_s, url, ln["status"], vtb, err, overlap, dt, g["bot_challenge"]))
            print(f"{rid_s} status={ln['status']} vis={vtb} err={err!r} overlap={overlap:.2f} dt={dt:.0f}ms ({url})")
    finally:
        p.kill(); p.wait()

    failures = []
    for rid_s, url, st, vtb, err, overlap, dt, oracle_bot in results:
        if oracle_bot or err == "BOT_CHALLENGE":
            if err != "BOT_CHALLENGE":
                failures.append(f"{rid_s}: bot-challenge not flagged (vis={vtb}, err={err})")
            continue
        if st != 200:
            failures.append(f"{rid_s}: HTTP {st}")
        elif vtb < 80:
            failures.append(f"{rid_s}: B-T5 empty (visible_text_bytes={vtb} < 80)")
        elif overlap < 0.90:
            failures.append(f"{rid_s}: T1 token overlap {overlap:.2f} < 0.90")
    if failures:
        print("CONTENT_TRUTH_REAL_FAILURES:")
        for fl in failures:
            print("  -", fl)
        sys.exit(1)
    print(f"CONTENT_TRUTH_REAL_OK sites={len(results)} chromium_spawns=0")

if __name__ == "__main__":
    run_real()
