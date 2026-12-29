#!/usr/bin/env python3
"""B-T6: Per-site R12 profiler splitting network / JS / parse latencies via engine_report v4."""
import glob, json, os, subprocess, sys, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"
ORACLE_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle_real")

def main():
    oracles = [json.load(open(p)) for p in sorted(glob.glob(os.path.join(ORACLE_DIR, "R*.json")))]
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
    try:
        p.stdin.write(b'{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}\n'); p.stdin.flush(); p.stdout.readline()
        print(f"{'ID':4} {'STATUS':6} {'NET_MS':7} {'JS_MS':6} {'PARSE':6} {'TOTAL':7} {'VIS':7} {'URL'}")
        for g in oracles:
            t0 = time.monotonic()
            _ = call("browser_navigate", {"url": g["url"]})
            tot = (time.monotonic() - t0) * 1000.0
            rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
            tm = rep.get("timings", {})
            ln = rep["last_navigate"]
            print(f"{g['id']:4} {ln['status']:<6} {tm.get('net_ms',0):<7} {tm.get('js_ms',0):<6} {tm.get('parse_ms',0):<6} {tot:<7.0f} {ln['visible_text_bytes']:<7} {g['url']}")
    finally:
        p.kill(); p.wait()

if __name__ == "__main__":
    main()
