#!/usr/bin/env bash
set -euo pipefail
BIN="${1:-$HOME/.local/bin/cluster-browser}"
for u in "https://en.wikipedia.org/wiki/Web_browser" "https://news.ycombinator.com/item?id=51098769" "https://react.dev/" "https://www.reddit.com/"; do
  t0=$(date +%s%3N)
  out=$(timeout 15 "$BIN" metadata "$u" --engine auto 2>&1 || true)
  t1=$(date +%s%3N)
  echo "[$((t1-t0)) ms] $u -> ${#out} bytes"
done
