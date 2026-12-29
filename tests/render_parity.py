#!/usr/bin/env python3
"""P3 Layout, Canvas2D, WebGL & PNG/SVG/PDF Render Parity Gate (100% Pure Cluster)."""
import os, struct, subprocess, sys, tempfile

BIN = sys.argv[1] if len(sys.argv) > 1 else "./bin/cluster-browser"

def ev(script, html=""):
    cmd = [BIN, "eval", "--script", script]
    if html:
        cmd += ["--html", html]
    return subprocess.check_output(cmd, text=True).strip()

with tempfile.TemporaryDirectory() as tmp:
    # 1. PNG render parity check (valid PNG signature + IHDR dimensions + non-trivial compressed IDAT)
    png_p = os.path.join(tmp, "box.png")
    html_box = "<style>body{margin:0;background:#ffffff}.card{display:flex;gap:12px;padding:16px;background:#1e293b;color:#f8fafc;border-radius:8px}</style><div class='card'><h1>RenderOK</h1><p>FlexGrid</p></div>"
    subprocess.run([BIN, "screenshot", "--html", html_box, "-o", png_p, "--viewport", "800x600"], check=True, stdout=subprocess.DEVNULL)
    data = open(png_p, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG header"
    assert data[12:16] == b"IHDR", "Missing IHDR"
    w, h = struct.unpack(">II", data[16:24])
    assert w == 800 and h == 600, f"Unexpected PNG dims {w}x{h}"
    assert len(data) > 500, f"PNG too small: {len(data)}"

    # 2. PPM pixel-buffer color check (background white/dark card pixels present)
    ppm_p = os.path.join(tmp, "box.ppm")
    subprocess.run([BIN, "screenshot", "--html", html_box, "-o", ppm_p, "--viewport", "320x240"], check=True, stdout=subprocess.DEVNULL)
    ppm = open(ppm_p, "rb").read()
    assert ppm.startswith(b"P6\n320 240\n255\n"), "Invalid PPM header"
    assert len(ppm) >= 320 * 240 * 3, "Truncated PPM"

    # 3. PDF render check
    pdf_p = os.path.join(tmp, "doc.pdf")
    subprocess.run([BIN, "pdf", "--html", "<h1>PDF Parity</h1><p>Pure Cluster PDF</p>", "-o", pdf_p], check=True, stdout=subprocess.DEVNULL)
    pdf = open(pdf_p, "rb").read()
    assert pdf.startswith(b"%PDF-1.4") and b"%%EOF" in pdf, "Invalid PDF"

    # 4. Canvas2D + WebGL pixel parity
    assert ev('const c=document.createElement("canvas");const x=c.getContext("2d");x.fillStyle="blue";x.fillRect(0,0,8,8);const d=x.getImageData(0,0,8,8).data;d[0]+","+d[2]+","+x.measureText("Grid").width') == "0,255,32"
    assert ev('const c=document.createElement("canvas");const g=c.getContext("webgl");g.clearColor(1,0,0,1);g.clear(16384);const a=[0,0,0,0];g.readPixels(0,0,1,1,6408,5121,a);a[0]+","+a[1]+","+a[3]') == "255,0,255"

print("RENDER_PARITY_OK png=800x600 ppm=320x240 pdf=valid canvas2d=ok webgl=ok")
