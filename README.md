# cluster-browser

> [!IMPORTANT]
> **READY FOR USE & TESTING (Tested on Debian 13)** — `cluster-browser` is ready for production testing, AI-agent automation, and headless web extraction. All benchmarks and test gates are verified on **Debian 13 (x86_64)**; new features, protocol upgrades, and performance optimizations will continue to ship in future updates.

Zero-dependency lightweight browser, CLI, HTTP/CDP/WebDriver server, warm keep-alive worker, and built-in **MCP AI agent server** written in **100% Pure Cluster (`.cl`)** — with **0 Chromium/Chrome spawns** (`1.58 MB` native binary).

## Highlights & Measured Benchmarks

- **100% Pure Cluster Runtime:** Mutable arena DOM (`src/dom_arena.cl`), ES2023+ JS VM (`src/js_lexer.cl`, `src/js_ast.cl`, `src/js_vm.cl`), Web APIs (`src/web_api.cl`), CSS cascade & selectors (`src/css_engine.cl`), Box/Flex/Grid/Table layout (`src/layout_engine.cl`), SFNT TrueType `.ttf` font rasterizer (`src/font_engine.cl`), PNG/SVG/PDF rendering (`src/render.cl`), HTTP/1.1 keep-alive + TLS 1.3/1.2 (`src/net_fetch.cl`), HTTP/2 + WebSocket + SSE framing (`src/net_http2.cl`, `src/net_ws.cl`, `src/net_sse.cl`), and MCP Server (`src/mcp.cl`).
- **128 AI-Agent MCP Tools (`9.85` scorecard, `100%` schema coverage):** `navigate`, `read`, `query`, `click`, `type`, `fill`, `select`, `check`, `hover`, `press`, `wait`, `scroll`, `evaluate`, `extract`, `screenshot`, `pdf`, `audit`, `console`, `download`, `upload`, `search`, `crawl`, and `blood-browser` tool aliases.
- **Measured Speed & Content Truth (`scripts/check-10.sh`, 10/10 Green):**
  - **Binary size:** `1.58 MB` (vs `27 MB` Blood-Browser, `>300 MB` Chrome)
  - **Cold CLI startup (`doctor`):** `2.6–2.8 ms` (vs `198–264 ms` Blood-Browser, `314 ms` Chrome)
  - **Launch-to-picture (`screenshot`):** `13.3–13.7 ms` (`0.00%` pixel diff vs headless Chrome on viewport parity test)
  - **Warm CLI (`cluster-browser warm`):** `84.4–136.0 ms` on `https://example.com/` (`0.1 ms` warm MCP read)
  - **Parallel 4-worker crawl (`240` pages):** `18.7 pages/s` at `19.6 MB` peak RSS (vs `8.6 pages/s` Blood-Browser)
  - **Real-Internet 12-Site Corpus (R12):** `12/12` pass (`R01`–`R12` including `nextjs.org` `1.00`, `html.spec.whatwg.org` TLS 1.2 `1.00`, `reddit.com` explicit `BOT_CHALLENGE`); **`0.33×` Chrome median** (`992 ms` vs `2,988 ms`) and **`0.24×` Chrome p95** (`2,523 ms` vs `10,533 ms`)

## Install & Setup (OpenCode / Claude Code / Antigravity AGY)

### Debian 13 / Linux (x86_64)

Build, verify, package `.deb`, install `~/.local/bin/cluster-browser`, and register MCP for **OpenCode**, **Claude Code**, and **AGY** in one flow:

```bash
git clone https://github.com/cluster-lang/cluster-browser.git && cd cluster-browser
bash tests/run_all.sh
sudo dpkg -i dist/cluster-browser_1.0.0_amd64.deb   # optional system-wide .deb install
./MCP-install.sh                                   # registers OpenCode + Claude Code + AGY
```

Per-client flags:

```bash
./MCP-install.sh --opencode     # ~/.config/opencode/opencode.json
./MCP-install.sh --claude-code  # claude mcp add / ~/.claude.json
./MCP-install.sh --agy          # ~/.gemini/antigravity/mcp_config.json
```

### macOS (Apple Silicon / Intel)

Compile the pure-Cluster binary and register MCP (`OpenCode` / `Claude Code` / `AGY`):

```bash
git clone https://github.com/cluster-lang/cluster-browser.git && cd cluster-browser
cl build src/main.cl -o /usr/local/bin/cluster-browser
./MCP-install.sh --all
```

### Windows (PowerShell)

Compile `cluster-browser.exe` with the Cluster toolchain (or link `dist/cluster-browser-portable.ll` via `clang`) and register MCP for Claude Code / OpenCode / AGY:

```powershell
git clone https://github.com/cluster-lang/cluster-browser.git; cd cluster-browser
cl build src/main.cl -o cluster-browser.exe
claude mcp add cluster-browser -- "$PWD\cluster-browser.exe" mcp
```

For OpenCode (`%USERPROFILE%\.config\opencode\opencode.json`) or Antigravity (`%USERPROFILE%\.gemini\antigravity\mcp_config.json`), add `"cluster-browser": {"command": "C:\\path\\to\\cluster-browser.exe", "args": ["mcp"]}`.

> [!NOTE]
> After upgrading `cluster-browser`, restart OpenCode / Claude Code / Antigravity so the client spawns the updated MCP binary.

## CLI & MCP Flags

- `--allow-localhost`: Allow navigating/fetching `127.0.0.1` / `localhost` (blocked by default for SSRF protection).
- `--profile <dir>`: Persist cookies and storage (`session.db`) across runs.
- `--engine pure`: Uses the 100% Pure-Cluster engine (`pure-cluster`, `chromium_spawns: 0`).
- `--tools <csv>`: Restrict exposed MCP tools.
- `--isolate`: Run page evaluation in a forked worker process.

## Engine Boundary

- **Runtime (100% Pure Cluster):** Networking (`src/net_fetch.cl`, `src/net_http2.cl`, `src/net_ws.cl`, `src/net_sse.cl`), JS VM & AST (`src/js_lexer.cl`, `src/js_ast.cl`, `src/js_vm.cl`), DOM/Web APIs (`src/dom.cl`, `src/dom_arena.cl`, `src/web_api.cl`), Layout/Paint (`src/css_engine.cl`, `src/layout_engine.cl`, `src/font_engine.cl`, `src/render.cl`), Watchdog (`src/watchdog.cl`), and MCP Server (`src/mcp.cl`) run natively with zero external browser spawns.
- **Test-Only Oracle:** `tests/ref_oracle/` and `tests/ref_oracle_real/` store frozen golden token expectations used by `tests/content_truth.py`, `tests/content_truth_real.py`, and `tests/speed_truth_real.py` to validate CT1–CT5 and T0–T9 contracts.

## Quick CLI Examples

```bash
cluster-browser html https://example.com
cluster-browser markdown https://example.com
cluster-browser links https://example.com
cluster-browser eval https://example.com "document.title"
cluster-browser screenshot https://example.com -o out.png
cluster-browser crawl https://example.com 50
cluster-browser warm --port 18959
cluster-browser serve --port 18950
cluster-browser mcp
```
