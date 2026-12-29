# cluster-browser

> [!WARNING]
> **NOT READY FOR USE** — This project is under active development and testing. APIs, MCP tools, and browser behavior are experimental and subject to breaking changes.

Zero-dependency lightweight browser, CLI, HTTP/CDP/WebDriver server, and built-in **MCP AI agent server** written in 100% Pure Cluster (`.cl`).

## Features

- **100% Pure Cluster**: Mutable arena DOM (`src/dom_arena.cl`), ES2023+ JS VM (`src/js_lexer.cl`, `src/js_ast.cl`, `src/js_vm.cl`), Web APIs (`src/web_api.cl`), CSS cascade & selectors (`src/css_engine.cl`), Box/Flex/Grid/Table/Inline-block layout (`src/layout_engine.cl`), SFNT TrueType `.ttf` font rasterizer (`src/font_engine.cl`), PNG/SVG/PDF rendering (`src/render.cl`), and HTTP/TLS 1.3 networking (`src/net_fetch.cl`).
- **AI-Agent & Automation Interfaces**:
  - **MCP Server** (`cluster-browser mcp` / HTTP MCP): `navigate`, `click`, `type`, `fill`, `select`, `check`, `hover`, `press`, `wait`, `scroll`, `evaluate`, `extract`, `screenshot`, `pdf`, `audit`, `console`, `download`, `upload`, `search`, `crawl`, and `blood-browser` tool aliases (`--tools` filter supported).
  - **HTTP API**: `/v1/navigate`, `/v1/content`, `/v1/eval`, `/v1/screenshot`, `/v1/pdf`, `/v1/audit`, etc. (`?json=true` + `timings`).
  - **WebSocket CDP & W3C WebDriver** compatibility.
  - **Process Isolation**: `--isolate` worker `fork()` mode.

## Build & Install

Requires the [Cluster compiler (`cl`)](https://github.com/cluster-lang). Use the **LLVM IR + static `libcluster_rt.a`** pipeline (the release build path):

```bash
# Build, run the full test suite (including persistent-stdin MCP flush checks),
# build the .deb package, and install to ~/.local/bin/cluster-browser
bash tests/run_all.sh
```

Or build the `.deb` / multi-OS artifacts:

```bash
bash packaging/build_all.sh
```

> [!NOTE]
> After upgrading `~/.local/bin/cluster-browser`, restart OpenCode / Claude Code / Antigravity (or toggle `enabled` in MCP config) so the running client spawns the updated MCP binary.

## CLI & MCP Flags

- `--allow-localhost`: Allow navigating/fetching `127.0.0.1` / `localhost` (blocked by default for SSRF protection).
- `--profile <dir>`: Persist cookies and storage (`session.db`) across runs.
- `--engine pure`: Uses the 100% Pure-Cluster engine (`pure-cluster`, `chromium_spawns: 0`). Reference oracle goldens in `tests/ref_oracle/` are offline test fixtures only and are never invoked at runtime.
- `--tools <csv>`: Restrict exposed MCP tools.
- `--isolate`: Run page evaluation in a forked worker process.

## Engine Boundary

- **Runtime (100% Pure Cluster):** Networking (`src/net_fetch.cl`, `src/net_http2.cl`, `src/net_ws.cl`, `src/net_sse.cl`), JS VM & AST (`src/js_lexer.cl`, `src/js_ast.cl`, `src/js_vm.cl`), DOM/Web APIs (`src/dom.cl`, `src/dom_arena.cl`, `src/web_api.cl`), Layout/Paint (`src/css_engine.cl`, `src/layout_engine.cl`, `src/font_engine.cl`, `src/render.cl`), Watchdog (`src/watchdog.cl`), and MCP Server (`src/mcp.cl`) run natively with zero external browser spawns.
- **Test-Only Oracle:** `tests/ref_oracle/` stores frozen golden token expectations used by `tests/content_truth.py` and `tests/speed_truth.py` to validate CT1–CT5 and C1–C8 contracts.

## One-Command MCP Install

Register `cluster-browser mcp` with **OpenCode**, **Antigravity (AGY)**, and **Claude Code**:

```bash
./MCP-install.sh            # installs for OpenCode, AGY, and Claude Code
./MCP-install.sh --opencode # OpenCode only (~/.config/opencode/opencode.json)
./MCP-install.sh --agy      # Antigravity only (~/.gemini/antigravity/mcp_config.json)
./MCP-install.sh --claude-code
```

Or compile and run the pure-Cluster installer (`MCP-install.cl`):

```bash
cl compile MCP-install.cl -o bin/mcp-install && ./bin/mcp-install --opencode
```

## Quick CLI Examples

```bash
cluster-browser html https://example.com
cluster-browser markdown https://example.com
cluster-browser links https://example.com
cluster-browser eval https://example.com "document.title"
cluster-browser screenshot https://example.com out.png
cluster-browser audit https://example.com
cluster-browser serve --port 8765
cluster-browser mcp
```
