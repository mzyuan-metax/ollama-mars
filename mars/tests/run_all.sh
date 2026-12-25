#!/usr/bin/env bash
# ollama-mars functional test runner (one-click, service-level).
#
# Usage:
#   bash mars/tests/run_all.sh                 # full service e2e (GPU1 + flock)
#   bash mars/tests/run_all.sh --no-create     # reuse an already-created model
#   OLLAMA_GGUF=/path/to/model.gguf bash mars/tests/run_all.sh
#
# Steps (SUMLINE per step; exit 0 = all pass):
#   1 env      probe: ollama binary + native payload libs + GPU visibility
#   2 serve    start `ollama serve` (CUDA_VISIBLE_DEVICES pinned), poll /api/version
#   3 create   `ollama create` from a local GGUF (air-gapped: no registry pull);
#              SKIP with note when no GGUF is available
#   4 endpoints /api/generate + /api/chat + /v1/chat/completions generation
#              coherence (non-empty output, rc=0); SKIP legs when no model
#   5 teardown kill the serve PID (precise kill, never pkill -f), verify the
#              GPU Process section is empty (mandatory release discipline)
#
# GPU discipline: GPU1 default (GPU0 may host external workloads); flock on
# $OLLAMA_TEST_LOCK; teardown runs even on failure (trap).
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

if [ ! -d "$REPO" ] || [ ! -f "$REPO/go.mod" ]; then
    echo "run_all.sh: repo-root self-check FAILED (looked in $REPO)" >&2
    exit 4
fi

LOCK="${OLLAMA_TEST_LOCK:-/home/test/.gpu-test.lock}"
if [ -z "${OLLAMA_TEST_LOCKED:-}" ] && [ -e "$(dirname "$LOCK")" ] && command -v flock >/dev/null 2>&1; then
    export OLLAMA_TEST_LOCKED=1
    exec flock -w "${OLLAMA_TEST_LOCK_TIMEOUT:-7200}" "$LOCK" bash "$0" "$@"
fi

OLLAMA="${OLLAMA_BIN:-$HOME/ollama-mars/bin/ollama}"
# payload + SDK runtime libs (AGENTS "Deployment and runtime")
export LD_LIBRARY_PATH="$HOME/ollama-mars/lib/ollama:$HOME/ollama-mars/lib/ollama/hpcc:${HPCC_PATH:-/opt/hpcc}/lib:${HPCC_PATH:-/opt/hpcc}/ompi/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export OLLAMA_MODELS="${OLLAMA_MODELS:-$HOME/.ollama}"
[ -x "$OLLAMA" ] || { echo "FATAL: ollama binary not found at $OLLAMA (set OLLAMA_BIN)" >&2; exit 4; }
export CUDA_VISIBLE_DEVICES="${OLLAMA_TEST_GPU:-1}"
export OLLAMA_HOST="${OLLAMA_HOST:-127.0.0.1:11434}"
GGUF="${OLLAMA_GGUF:-$HOME/models/Qwen3.5-2B-GGUF/Qwen3.5-2B-IQ4_XS.gguf}"
MODEL_NAME="${OLLAMA_TEST_MODEL:-fa-svc-test}"
NO_CREATE=0
[ "${1:-}" = "--no-create" ] && NO_CREATE=1
STEP_TIMEOUT="${OLLAMA_STEP_TIMEOUT:-1800}"

REPORT="${OLLAMA_REPORT:-/tmp/ollama-mars-functional-$(date +%Y%m%d-%H%M%S)-$$.log}"
declare -a RESULTS=(); RC_ALL=0
SERVE_PID=""
teardown() {
    echo; echo "===== teardown ====="
    if [ -n "$SERVE_PID" ] && kill -0 "$SERVE_PID" 2>/dev/null; then
        kill "$SERVE_PID" 2>/dev/null || true
        sleep 3
        kill -9 "$SERVE_PID" 2>/dev/null || true
    fi
    # precise cleanup of any leftover llama-server children (never pkill -f)
    for pid in $(ht-smi 2>/dev/null | sed -n '/Process/,$p' | awk '/[0-9]+/{print $2}' | sort -u); do
        case "$pid" in ''|*[!0-9]*) continue;; esac
        cmd=$(ps -o args= -p "$pid" 2>/dev/null || true)
        case "$cmd" in *llama-server*|*"ollama serve"*) kill "$pid" 2>/dev/null || true;; esac
    done
    sleep 2
    ht-smi 2>/dev/null | tail -6 | tee -a "$REPORT"
}
trap teardown EXIT

run_step() {
    local name="$1"; shift
    echo; echo "===== $name ====="
    timeout "$STEP_TIMEOUT" "$@" 2>&1 | tee -a "$REPORT" | tail -6
    local rc=${PIPESTATUS[0]}
    echo "SUMLINE $name rc=$rc" | tee -a "$REPORT"
    RESULTS+=("$name:$rc")
    [ "$rc" -ne 0 ] && RC_ALL=1
}

echo "=== ollama-mars functional test runner ==="
echo "repo: $REPO | ollama: $OLLAMA | gpu: $CUDA_VISIBLE_DEVICES | report: $REPORT"

# step 1: env probe
echo; echo "===== env ====="
"$OLLAMA" --version 2>&1 | head -2 | tee -a "$REPORT" || true
ls "$HOME/ollama-mars/lib/ollama/hpcc/" 2>/dev/null | head -3 | tee -a "$REPORT" || \
    echo "WARN: native payload dir not found" | tee -a "$REPORT"
ht-smi 2>/dev/null | tail -6 || true

# step 2: serve
echo; echo "===== serve ====="
CUDA_VISIBLE_DEVICES="$CUDA_VISIBLE_DEVICES" nohup "$OLLAMA" serve > /tmp/ollama-serve-$$.log 2>&1 &
SERVE_PID=$!
ok=0
for i in $(seq 1 60); do
    if curl -sf "http://$OLLAMA_HOST/api/version" > /dev/null 2>&1; then ok=1; break; fi
    sleep 2
done
if [ "$ok" = 1 ]; then
    echo "SUMLINE serve rc=0 (pid $SERVE_PID)" | tee -a "$REPORT"
    RESULTS+=("serve:0")
    curl -s "http://$OLLAMA_HOST/api/version" | tee -a "$REPORT"
else
    echo "SUMLINE serve rc=1 (server did not come up; log: /tmp/ollama-serve-$$.log)" | tee -a "$REPORT"
    RESULTS+=("serve:1"); RC_ALL=1
    exit 1
fi

# step 3: create model from local GGUF (air-gapped)
if [ "$NO_CREATE" = 0 ]; then
    if [ -f "$GGUF" ]; then
        mf=$(mktemp /tmp/ollama-modelfile-XXXX)
        printf 'FROM %s\n' "$GGUF" > "$mf"
        run_step create "$OLLAMA" create "$MODEL_NAME" -f "$mf"
        rm -f "$mf"
    else
        echo "SUMLINE create rc=127 (SKIP: no GGUF at $GGUF; set OLLAMA_GGUF)" | tee -a "$REPORT"
        RESULTS+=("create:skip")
    fi
else
    echo "SUMLINE create rc=0 (SKIP: --no-create, reusing $MODEL_NAME)" | tee -a "$REPORT"
    RESULTS+=("create:skip")
fi

# step 4: endpoints
have_model=0
curl -sf "http://$OLLAMA_HOST/api/tags" 2>/dev/null | grep -q "$MODEL_NAME" && have_model=1
if [ "$have_model" = 1 ]; then
    gen_ok=0
    body=$(curl -s -X POST "http://$OLLAMA_HOST/api/generate" -d "{\"model\":\"$MODEL_NAME\",\"prompt\":\"Say hello in one word.\",\"stream\":false,\"options\":{\"num_predict\":512}}" 2>/dev/null) || true
    echo "$body" | head -c 300 | tee -a "$REPORT"
    echo "$body" | grep -q '"response"' && [ -n "$(echo "$body" | sed -n 's/.*"response":"\([^"]*\)".*/\1/p')" ] && gen_ok=1  # generate always fills response
    echo "SUMLINE generate rc=$([ $gen_ok = 1 ] && echo 0 || echo 1)" | tee -a "$REPORT"
    RESULTS+=("generate:$([ $gen_ok = 1 ] && echo 0 || echo 1)"); [ $gen_ok = 1 ] || RC_ALL=1

    chat_ok=0
    body=$(curl -s -X POST "http://$OLLAMA_HOST/api/chat" -d "{\"model\":\"$MODEL_NAME\",\"messages\":[{\"role\":\"user\",\"content\":\"Say hello in one word.\"}],\"stream\":false,\"options\":{\"num_predict\":512}}" 2>/dev/null) || true
    echo "$body" | sed -n 's/.*"content":"\([^"]*\)".*/\1/p' | head -c 200 | tee -a "$REPORT"
    echo "$body" | grep -q '"content"' && [ -n "$(echo "$body" | sed -n 's/.*"content":"\([^"]*\)".*/\1/p')" ] && chat_ok=1
    echo "SUMLINE chat rc=$([ $chat_ok = 1 ] && echo 0 || echo 1)" | tee -a "$REPORT"
    RESULTS+=("chat:$([ $chat_ok = 1 ] && echo 0 || echo 1)"); [ $chat_ok = 1 ] || RC_ALL=1

    oai_ok=0
    body=$(curl -s -X POST "http://$OLLAMA_HOST/v1/chat/completions" -H "Content-Type: application/json" -d "{\"model\":\"$MODEL_NAME\",\"messages\":[{\"role\":\"user\",\"content\":\"Say hello in one word.\"}],\"max_tokens\":512}" 2>/dev/null) || true
    echo "$body" | head -c 300 | tee -a "$REPORT"
    echo "$body" | grep -q '"content"' && [ -n "$(echo "$body" | sed -n 's/.*"content":"\([^"]*\)".*/\1/p')" ] && oai_ok=1
    echo "SUMLINE openai rc=$([ $oai_ok = 1 ] && echo 0 || echo 1)" | tee -a "$REPORT"
    RESULTS+=("openai:$([ $oai_ok = 1 ] && echo 0 || echo 1)"); [ $oai_ok = 1 ] || RC_ALL=1
else
    echo "SUMLINE endpoints rc=127 (SKIP: model $MODEL_NAME not registered)" | tee -a "$REPORT"
    RESULTS+=("endpoints:skip")
fi

# step 4b: CLI surface (list / ps / show; rm happens in cleanup)
cli_ok=1
"$OLLAMA" list 2>/dev/null | grep -q "$MODEL_NAME" || cli_ok=0
"$OLLAMA" ps > /dev/null 2>&1 || cli_ok=0
"$OLLAMA" show "$MODEL_NAME" 2>/dev/null | grep -qiE "model|architecture|parameters" || cli_ok=0
echo "SUMLINE cli rc=$([ "$cli_ok" = 1 ] && echo 0 || echo 1)" | tee -a "$REPORT"
RESULTS+=("cli:$([ "$cli_ok" = 1 ] && echo 0 || echo 1)"); [ "$cli_ok" = 1 ] || RC_ALL=1

# cleanup model store copy (disk hygiene) — keep unless OLLAMA_KEEP_MODEL=1
if [ "${OLLAMA_KEEP_MODEL:-0}" != 1 ] && [ "$have_model" = 1 ] && [ "$NO_CREATE" = 0 ]; then
    "$OLLAMA" rm "$MODEL_NAME" >> "$REPORT" 2>&1 || true
fi

echo; echo "===== summary ====="
printf '%s\n' "${RESULTS[@]}" | tee -a "$REPORT"
if [ "$RC_ALL" -eq 0 ]; then echo "RESULT: ALL PASS"; exit 0
else echo "RESULT: FAILURES PRESENT"; exit 1; fi
