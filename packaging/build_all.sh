#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -z "${CL_ROOT:-}" ]; then
  for cand in \
    "/media/alamgir/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang" \
    "/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang"; do
    if [ -x "$cand/bin/cl" ] && [ -f "$cand/lib/runtime/libcluster_rt.a" ]; then CL_ROOT="$cand"; break; fi
  done
fi
CL="${CL_ROOT}/bin/cl"
CLANG="${CL_ROOT}/cluster-compiler-binary/bin/clang"
if [ ! -x "$CLANG" ]; then CLANG="$(command -v clang)"; fi
RT="${CL_ROOT}/lib/runtime/libcluster_rt.a"

mkdir -p "$ROOT/dist"
cd "$ROOT"

echo "[1/3] Building Linux x86_64 native binary + .deb..."
"$CL" build src/main.cl -o /tmp/cb_linux.ll --emit-llvm
"$CLANG" -O2 /tmp/cb_linux.ll "$RT" -lm -lpthread -o "$ROOT/dist/cluster-browser-linux-amd64"
rm -f /tmp/cb_linux.ll
bash "$ROOT/packaging/linux/build_deb.sh"

echo "[2/3] Emitting portable LLVM IR for Windows/macOS targets..."
"$CL" build src/main.cl -o "$ROOT/dist/cluster-browser-portable.ll" --emit-llvm
echo "Generated $ROOT/dist/cluster-browser-portable.ll"

echo "[3/3] Done! Artifacts in $ROOT/dist/"
ls -lh "$ROOT/dist/"
