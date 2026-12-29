#!/usr/bin/env python3
"""B-T1: Real Chromium Oracle Collector for the R12 real-internet corpus."""
import hashlib, html as html_lib, json, os, re, shutil, subprocess, sys, time
from collections import Counter

CHROME = shutil.which("google-chrome") or shutil.which("chromium") or shutil.which("chromium-browser")
OUT_DIR = os.path.join(os.path.dirname(__file__), "ref_oracle_real")
os.makedirs(OUT_DIR, exist_ok=True)

R12 = [
    ("R01", "https://en.wikipedia.org/wiki/Web_browser", "static docs"),
    ("R02", "https://news.ycombinator.com/item?id=51098769", "static + comments"),
    ("R03", "https://github.com", "static + JS"),
    ("R04", "https://developer.mozilla.org/en-US/docs/Web/JavaScript", "docs"),
    ("R05", "https://react.dev/", "SPA"),
    ("R06", "https://vuejs.org/", "SPA"),
    ("R07", "https://nextjs.org/", "SSR/CSR"),
    ("R08", "https://www.reddit.com/", "anti-bot"),
    ("R09", "https://www.chartjs.org/", "canvas/chart"),
    ("R10", "https://threejs.org/", "WebGL"),
    ("R11", "https://www.w3.org/TR/html52/", "spec"),
    ("R12", "https://example.com/", "minimal"),
]

STOPWORDS = {
    "the", "and", "for", "that", "with", "this", "from", "are", "was", "were",
    "have", "has", "not", "but", "you", "your", "can", "all", "will", "more",
    "about", "into", "than", "also", "other", "use", "used", "using", "such",
}

def extract_visible_text(raw_html):
    t_m = re.search(r"<title[^>]*>(.*?)</title>", raw_html, re.I | re.S)
    title = html_lib.unescape(re.sub(r"\s+", " ", t_m.group(1))).strip() if t_m else ""
    body_m = re.search(r"<body[^>]*>(.*)</body>", raw_html, re.I | re.S)
    body = body_m.group(1) if body_m else raw_html
    body = re.sub(r"<(script|style|noscript|svg)[^>]*>.*?</\1>", " ", body, flags=re.I | re.S)
    text = html_lib.unescape(re.sub(r"<[^>]+>", " ", body))
    text = re.sub(r"\s+", " ", text).strip()
    return title, text

def top_tokens(text, k=25):
    words = [w.lower() for w in re.findall(r"[A-Za-z][A-Za-z0-9_-]{2,}", text)]
    words = [w for w in words if w not in STOPWORDS]
    counts = Counter(words)
    return [w for w, _ in counts.most_common(k)]

def measure_chrome(url):
    t0 = time.monotonic()
    cmd = [CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--dump-dom", "--virtual-time-budget=4000", url]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=25)
    dt = (time.monotonic() - t0) * 1000.0
    return res.stdout, dt

def main():
    if not CHROME:
        print("ERROR: google-chrome/chromium not found", file=sys.stderr)
        sys.exit(1)
    # Cold start measurement on about:blank
    t_c0 = time.monotonic()
    subprocess.run([CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--dump-dom", "about:blank"], capture_output=True, timeout=15)
    cold_ms = (time.monotonic() - t_c0) * 1000.0

    for rid, url, cat in R12:
        dom, dt = measure_chrome(url)
        title, vis = extract_visible_text(dom)
        toks = top_tokens(vis, 25)
        low = dom.lower()
        is_bot = (len(vis) < 80) or ("just a moment..." in low and len(vis) < 200) or ("whoa there, pardner" in low) or ("prove your humanity" in low)
        golden = {
            "id": rid,
            "url": url,
            "category": cat,
            "title": title,
            "visible_text_len": len(vis),
            "bot_challenge": is_bot,
            "text_tokens": toks,
            "visible_text_sha256": hashlib.sha256(vis.encode("utf-8", errors="ignore")).hexdigest(),
            "measured_nav_ms": round(dt, 1),
            "measured_cold_ms": round(cold_ms, 1),
        }
        out_p = os.path.join(OUT_DIR, f"{rid}.json")
        with open(out_p, "w") as f:
            json.dump(golden, f, indent=2)
        print(f"{rid} {url} -> {dt:.1f}ms title={title!r} vis={len(vis)} bot={is_bot} toks={len(toks)}")

if __name__ == "__main__":
    main()
