#!/usr/bin/env python3
"""Generate tests/ref_oracle/*.json golden snapshots for the 50-site corpus."""
import hashlib, json, os, re
from corpus_50 import CORPUS

OUT_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle")
os.makedirs(OUT_DIR, exist_ok=True)

def tokenize(s):
    return [w.lower() for w in re.findall(r"[A-Za-z0-9_]+", s) if len(w) >= 2]

for cat, path, label, html, tokens, is_bot in CORPUS:
    slug = path.lstrip("/")
    title_m = re.search(r"<title>(.*?)</title>", html, re.I | re.S)
    title = title_m.group(1).strip() if title_m else label
    # Oracle reference tokens combine expected rendered tokens + visible static words
    text_no_script = re.sub(r"<script.*?</script>", " ", html, flags=re.I | re.S)
    plain = re.sub(r"<[^>]+>", " ", text_no_script)
    toks = []
    for t in tokens:
        toks.extend(tokenize(t))
    if not toks:
        toks = tokenize(plain)[:20]
    # Deduplicate preserving order
    seen = set()
    uniq = []
    for t in toks:
        if t not in seen:
            seen.add(t)
            uniq.append(t)
    golden = {
        "category": cat,
        "path": path,
        "label": label,
        "title": title,
        "bot_challenge": is_bot,
        "tokens_top_k": uniq[:25],
        "text_sha256": hashlib.sha256((" ".join(uniq)).encode()).hexdigest(),
    }
    with open(os.path.join(OUT_DIR, f"{slug}.json"), "w") as f:
        json.dump(golden, f, indent=2)

print(f"GENERATED_ORACLES count={len(CORPUS)} dir={OUT_DIR}")
