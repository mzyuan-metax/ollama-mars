#!/bin/bash
# Build the Ollama native payload (llama-server + ggml/llama runtime libs) from
# the llama.cpp-mars tree and assemble the Ollama runtime layout:
#
#   <PREFIX>/bin/ollama                  (copy dist/ollama here if present)
#   <PREFIX>/lib/ollama/                 llama-server + base/ggml/cpu/llama libs
#   <PREFIX>/lib/ollama/hpcc/            libggml-cuda.so (GPU backend module)
#
# Why GGML_BACKEND_DL=ON: Ollama's GPU discovery loads backend modules via
# ggml_backend_load(), which requires the ggml_backend_init entry point that
# this flag generates. The llama.cpp-mars default build (without it) has no
# such entry, so discovery would find zero devices.
#
# Prereqs: /opt/hpcc SDK + cu-bridge; cmake/ninja on PATH (pip venv ok);
#          a llama.cpp-mars checkout (LLAMA_CPP_MARS env, default: repo sibling).
# Usage:   bash mars/build-payload.sh [PREFIX]     (default: ./dist/payload)
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
PREFIX=${1:-"$REPO/dist/payload"}
LLAMA_SRC=${LLAMA_CPP_MARS:-"$REPO/../llama.cpp-mars"}
HP=/opt/hpcc
JOBS=${JOBS:-16}

test -f "$LLAMA_SRC/mars/build_cmake.sh" || {
  echo "llama.cpp-mars tree not found at: $LLAMA_SRC"
  echo "clone it (sibling dir) or set LLAMA_CPP_MARS=/path/to/llama.cpp-mars"
  exit 1
}
test -d "$HP/tools/cu-bridge" || { echo "HPCC SDK/cu-bridge not found at $HP"; exit 1; }

# ---- 1. build engine (graphs ON is the llama.cpp-mars default; add BACKEND_DL) ----
BUILD="$LLAMA_SRC/build-ollama"
( cd "$LLAMA_SRC" && BUILD="$BUILD" JOBS="$JOBS" bash mars/build_cmake.sh -DGGML_BACKEND_DL=ON )

# ---- 2. assemble Ollama layout ----
BIN="$BUILD/bin"
test -f "$BIN/llama-server" || { echo "engine build produced no llama-server"; exit 1; }
rm -rf "$PREFIX/lib/ollama"
mkdir -p "$PREFIX/lib/ollama/hpcc" "$PREFIX/bin"
( cd "$BIN" && cp -a llama-server libggml-base* libggml.so* libggml-cpu* libllama* libmtmd* "$PREFIX/lib/ollama/" )
( cd "$BIN" && cp -a libggml-cuda* "$PREFIX/lib/ollama/hpcc/" )
[ -f "$REPO/dist/ollama" ] && cp -a "$REPO/dist/ollama" "$PREFIX/bin/ollama"

echo "--- payload assembled ---"
ls "$PREFIX/lib/ollama/" | head -8
echo "hpcc/: $(ls "$PREFIX/lib/ollama/hpcc/" | tr '\n' ' ')"
echo "PREFIX=$PREFIX"