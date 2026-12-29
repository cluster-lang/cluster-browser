#!/usr/bin/env bash
set -euo pipefail

# One-command MCP installer for cluster-browser (OpenCode, Antigravity/AGY, Claude Code)
ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="${CLUSTER_BROWSER_BIN:-$(command -v cluster-browser || true)}"
if [ -z "$BIN" ] && [ -x "$HOME/.local/bin/cluster-browser" ]; then
  BIN="$HOME/.local/bin/cluster-browser"
elif [ -z "$BIN" ] && [ -x "$ROOT/bin/cluster-browser" ]; then
  BIN="$ROOT/bin/cluster-browser"
fi

if [ -z "$BIN" ] || [ ! -x "$BIN" ]; then
  echo "Error: cluster-browser binary not found. Run 'bash tests/run_all.sh' first." >&2
  exit 1
fi

DO_CLAUDE=0
DO_OPENCODE=0
DO_AGY=0
if [ $# -eq 0 ]; then
  DO_CLAUDE=1; DO_OPENCODE=1; DO_AGY=1
else
  for arg in "$@"; do
    case "$arg" in
      --all) DO_CLAUDE=1; DO_OPENCODE=1; DO_AGY=1 ;;
      --claude|--claude-code) DO_CLAUDE=1 ;;
      --opencode) DO_OPENCODE=1 ;;
      --agy|--antigravity) DO_AGY=1 ;;
      *) echo "Usage: $0 [--all | --claude-code | --opencode | --agy]" >&2; exit 1 ;;
    esac
  done
fi

echo "Using cluster-browser binary: $BIN"

if [ "$DO_CLAUDE" -eq 1 ]; then
  if command -v claude >/dev/null 2>&1; then
    claude mcp add cluster-browser -- "$BIN" mcp || true
    echo "[Claude Code] Registered cluster-browser via 'claude mcp add'"
  else
    python3 - "$BIN" "$HOME/.claude.json" << 'PY'
import json, os, sys
bin_p, cfg_p = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(cfg_p):
    with open(cfg_p) as f: data = json.load(f)
data.setdefault("mcpServers", {})["cluster-browser"] = {"command": bin_p, "args": ["mcp"]}
with open(cfg_p, "w") as f: json.dump(data, f, indent=2)
print(f"[Claude Code] Updated {cfg_p}")
PY
  fi
fi

if [ "$DO_OPENCODE" -eq 1 ]; then
  mkdir -p "$HOME/.config/opencode"
  python3 - "$BIN" "$HOME/.config/opencode/opencode.json" << 'PY'
import json, os, sys
bin_p, cfg_p = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(cfg_p):
    with open(cfg_p) as f: data = json.load(f)
data.setdefault("mcp", {})["cluster-browser"] = {
    "type": "local",
    "command": [bin_p, "mcp"],
    "enabled": True
}
with open(cfg_p, "w") as f: json.dump(data, f, indent=2)
print(f"[OpenCode] Updated {cfg_p}")
PY
fi

if [ "$DO_AGY" -eq 1 ]; then
  mkdir -p "$HOME/.gemini/antigravity"
  python3 - "$BIN" "$HOME/.gemini/antigravity/mcp_config.json" << 'PY'
import json, os, sys
bin_p, cfg_p = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(cfg_p):
    with open(cfg_p) as f: data = json.load(f)
data.setdefault("mcpServers", {})["cluster-browser"] = {
    "command": bin_p,
    "args": ["mcp"]
}
with open(cfg_p, "w") as f: json.dump(data, f, indent=2)
print(f"[AGY / Antigravity] Updated {cfg_p}")
PY
fi

echo "Done! cluster-browser MCP is ready."
