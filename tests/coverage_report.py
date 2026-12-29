#!/usr/bin/env python3
"""A5: Per-site R12 token-coverage diagnostic report against ref_oracle_real."""
import glob, json, os, re, subprocess, sys

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"
ORACLE_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle_real")

def tok_set(s):
    return set(w.lower() for w in re.findall(r"[A-Za-z][A-Za-z0-9_-]{2,}", s))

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
        for g in oracles:
            nav = call("browser_navigate", {"url": g["url"]})
            rep = json.loads(call("browser_engine_report", {})["content"][0]["text"])
            ln = rep["last_navigate"]
            txt = nav["content"][0]["text"]
            if ln["status"] == 200 and ln["content_bytes"] >= 5500:
                txt = call("browser_read", {"max_chars": 120000})["content"][0]["text"]
            got = tok_set(txt)
            exp = g["text_tokens"]
            miss = [t for t in exp if t not in got]
            ov = (len(exp) - len(miss)) / len(exp) if exp else 1.0
            print(f"{g['id']} status={ln['status']} overlap={ov:.2f} missing={miss}")
    finally:
        p.kill(); p.wait()

if __name__ == "__main__":
    main()
