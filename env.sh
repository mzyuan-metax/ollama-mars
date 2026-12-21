#!/bin/bash
# Source this file from any shell to configure the ollama-mars runtime.
# Usage:  cd ~/ollama-mars && source env.sh
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export LD_LIBRARY_PATH="$ROOT/lib/ollama:$ROOT/lib/ollama/hpcc:/opt/hpcc/lib:/opt/hpcc/ompi/lib:${LD_LIBRARY_PATH:-}"
export OLLAMA_MODELS="${OLLAMA_MODELS:-$ROOT/models}"
export PATH="$ROOT/bin:$PATH"
echo "ollama-mars env ready: ROOT=$ROOT OLLAMA_MODELS=$OLLAMA_MODELS"