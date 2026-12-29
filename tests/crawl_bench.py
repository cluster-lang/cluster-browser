#!/usr/bin/env python3
"""WS-0.2: 240-page Crawl Throughput & Peak RSS Benchmark (Pure Cluster)."""
import http.server, re, subprocess, sys, threading, time

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"
N_PAGES = 240

class CrawlH(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def do_GET(self):
        if self.path == "/" or self.path == "/index.html":
            links = "".join(f"<a href='/p/{i}'>Page {i}</a>\n" for i in range(N_PAGES))
            b = f"<html><head><title>Seed</title></head><body><h1>Crawl Seed</h1>{links}</body></html>".encode()
        else:
            b = f"<html><head><title>Page {self.path}</title></head><body><h1>Item {self.path}</h1><p>Fast pure cluster crawl node.</p></body></html>".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Connection", "keep-alive")
        self.end_headers()
        self.wfile.write(b)
    def log_message(self, *a): pass

def read_vmhwm_mb(pid):
    try:
        with open(f"/proc/{pid}/status") as f:
            for ln in f:
                if ln.startswith("VmHWM:"):
                    kb = int(re.findall(r"\d+", ln)[0])
                    return kb / 1024.0
    except Exception:
        pass
    return 0.0

def main():
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), CrawlH)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        t0 = time.monotonic()
        p = subprocess.Popen([BIN, "crawl", f"http://127.0.0.1:{port}/", str(N_PAGES), "--allow-localhost"],
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        peak_mb = 0.0
        while p.poll() is None:
            m = read_vmhwm_mb(p.pid)
            if m > peak_mb: peak_mb = m
            time.sleep(0.02)
        out, err = p.communicate()
        dt = time.monotonic() - t0
        assert p.returncode == 0, f"crawl failed: {err}"
        m_cnt = re.search(r"Indexed\s+(\d+)\s+page", out)
        cnt = int(m_cnt.group(1)) if m_cnt else 0
        pps = cnt / dt if dt > 0 else 0.0
        print(f"CRAWL_BENCH pages={cnt} elapsed={dt:.3f}s rate={pps:.1f}pages/s peak_rss={peak_mb:.1f}MB")
        assert cnt >= 200, f"Too few crawled pages: {cnt}"
        assert pps >= 10.0, f"Crawl rate {pps:.1f} pages/s < 10.0"
        assert peak_mb <= 60.0, f"Peak RSS {peak_mb:.1f}MB > 60.0MB"
    finally:
        srv.shutdown()

if __name__ == "__main__":
    main()
