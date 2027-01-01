[中文版](README_CN.md)

# ollama-mars

## 1. Overview

Ollama is a lightweight local LLM runtime. Key capabilities:

1. Unified model management (pull/create/run).
2. Native API plus an OpenAI-compatible interface.
3. Concurrent scheduling and tool calling.

This repository is its port to the Mars HTHPCC (hpcc) stack — a **zero-source-patch
pure integration port**:

1. Ollama's Go orchestration layer builds unmodified.
2. The GPU inference engine reuses the ported, real-card-verified llama.cpp-mars
   (Ollama drives llama-server as a subprocess over HTTP; the Go layer contains
   no GPU code).
3. Verified end-to-end on real Mars GPU hardware.

> Upstream source: [ollama/ollama](https://github.com/ollama/ollama) (MIT License), baseline v0.40.23.
> Version line and release identifiers (incl. SDK version) live in
> [AGENTS.md](AGENTS.md) and tags; engine-side version line in llama.cpp-mars.

### Versions

| Branch | Version | Highlights |
|---|---|---|
| `main` | 0.40.23 | Pure integration port; engine payload llama.cpp-mars v1.2.0 line (b13494); FA/MTP/mmproj follow-ups |

## 2. Features

**Supported**:
- Model management from local GGUF (`ollama create`; air-gapped, no registry)
- Native API (`/api/generate`, `/api/chat`, `/api/tags`, `/api/version`, ...)
  and OpenAI-compatible `/v1/chat/completions`
- GPU discovery via the generic GGML backend probe (Mars `libggml-cuda.so`
  discovered as a CUDA-class device through a 2-line name mapping)
- FlashAttention via `OLLAMA_FLASH_ATTENTION=1` (engine FA f16×f16 verified)
- MTP speculative decoding passthrough (`options.draft_num_predict>0`,
  explicit `num_ctx` required); multimodal (mmproj) vision via two-FROM
  Modelfile + `CAPABILITY vision`
- Prebuilt tar.gz and `.run` self-extracting installer

**Not supported / known limitations** (AGENTS.md):
- `ollama pull`/`push` and account commands: registry network gating
  (air-gapped); offline supply = `ollama create`
- `enable_thinking` not honored through Ollama for renderer-less GGUF thinking
  models (upstream Ollama limitation; workaround = thinking default +
  sufficient max_tokens, or call llama-server directly)
- FlashAttention auto-enable gated off (HPCC backend reports compute
  capability 0); force via env var

## 3. Functionality

Core capabilities: local model registry + serving (native + OpenAI-compatible
API), GPU scheduling and discovery, speculative decoding and vision passthrough.

**Test coverage** (real-machine verified; four-state lists in
[mars/reports/](mars/reports/), reproducible via
[mars/tests/run_all.sh](mars/tests/run_all.sh)):

1. Service API: **5/7 = 71.4%** gate-probed endpoints (/api/version, /api/tags,
   /api/generate, /api/chat, /v1/chat/completions); pull/push ❌ (network
   gating); show/ps/embed/cp ⏳.
2. CLI: **7/13 = 53.8%** (serve/create/rm/list/ps/show/gpu-discover verified);
   pull/push/login family ❌ (network); run/stop/cp/runner ⏳.

## 4. Prompt

```text
Port Ollama to Mars HTHPCC.
Build: mars/build-go.sh (ubuntu:22.04 container) + mars/build-payload.sh (engine).
Verify: bash mars/tests/run_all.sh  (service e2e: serve/create/endpoints/CLI)
```

Full prompt and constraints: [mars/QUICK_START.md](mars/QUICK_START.md).

## 5. Build

Most users can use the prebuilt release packages directly (see Run below);
build only when needed. Prerequisites: Linux x86_64; the Go binary build
needs docker, the engine payload build needs the Mars HTHPCC SDK
(`/opt/hpcc`, incl. cu-bridge), cmake and ninja.

```bash
bash mars/build-go.sh                                  # Go binary (container) → dist/ollama
LLAMA_CPP_MARS=<checkout> bash mars/build-payload.sh   # engine payload → lib/ollama layout
```

Details: [mars/QUICK_START.md](mars/QUICK_START.md) §1 + AGENTS.md "Build".

## 6. Verify

On a Mars GPU machine:

```bash
bash mars/tests/run_all.sh
cd ~/ollama-mars && source env.sh
bin/ollama gpu-discover --lib-dir lib/ollama --lib-dir lib/ollama/hpcc
```

The gpu-discover probe should list the Mars GPUs (with VRAM info).
Gate data: [mars/QUICK_START.md](mars/QUICK_START.md) §2 + AGENTS.md.

## 7. Run (Demo)

Two prebuilt package install methods:

**Method 1: `.run` self-extracting installer (recommended)** — single file,
installs to `/opt/ollama-mars`; env vars go into a marked block in
`/etc/profile.d/ollama-mars.sh` (open a new terminal after install; uninstall
leaves zero residue):

```bash
sudo bash ollama-mars-v0.40.23-hpcc3.10.2.6-x86_64.run   # install (root)
sudo /opt/ollama-mars/uninstall.sh                        # uninstall (manifest-driven)
```

**Method 2: tar.gz package** — extracts to `~/ollama-mars`:

```bash
tar -xzf ollama-mars-v0.40.23-hpcc3.10.2.6-linux-x86_64.tar.gz -C ~/
cd ~/ollama-mars && source env.sh   # sets LD_LIBRARY_PATH, OLLAMA_MODELS, etc.
```

Commands below use the Method-2 path `~/ollama-mars` (for Method 1 use
`/opt/ollama-mars`, or open a new terminal). One-time environment first.

**Start the service** (keep the terminal running, or background it):

```bash
~/ollama-mars/bin/ollama serve
```

**Import a model** (air-gapped: import from a local GGUF file, no network):

```bash
cat > ~/ollama-mars/Modelfile <<'EOF'
FROM /path/to/Qwen3.5-2B-Q4_K_M.gguf
EOF
~/ollama-mars/bin/ollama create mymodel -f ~/ollama-mars/Modelfile
```

**Call the service** — either API:

```bash
# Ollama native API
curl http://127.0.0.1:11434/api/generate \
  -d '{"model":"mymodel","prompt":"hi","stream":false}'

# OpenAI-compatible API (any OpenAI SDK works; base_url = http://127.0.0.1:11434/v1)
curl http://127.0.0.1:11434/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"mymodel","messages":[{"role":"user","content":"hi"}]}'
```

### Environment variables

`env.sh` sets the first three; export the rest before `serve` as needed.

| Variable | Purpose | Example |
|---|---|---|
| `LD_LIBRARY_PATH` | runtime lib path; must include payload + SDK dirs | `~/ollama-mars/lib/ollama:~/ollama-mars/lib/ollama/hpcc:/opt/hpcc/lib` |
| `OLLAMA_MODELS` | model store dir (weights/manifests) | `~/ollama-mars/models` |
| `OLLAMA_HOST` | listen address; default `127.0.0.1:11434` | `0.0.0.0:11434` (allow remote access) |
| `OLLAMA_FLASH_ATTENTION` | force FlashAttention on; not auto-enabled (backend name is HPCC) | `1` |
| `OLLAMA_CONTEXT_LENGTH` | default context length; unset = VRAM-derived (may be too large) | `8192` |
| `OLLAMA_NUM_PARALLEL` | concurrent requests | `4` |
| `OLLAMA_KEEP_ALIVE` | model keep-alive in VRAM | `10m` |
| `OLLAMA_REMOTES` | allowed remote model hosts; default `ollama.com` | keep default |
| `CUDA_VISIBLE_DEVICES` / `HPCC_VISIBLE_DEVICES` | select Mars GPUs (both honored; selected cards renumber from 0) | `0` or `1` |
| `GGML_CUDA_DISABLE_GRAPHS` | disable CUDA graphs (enabled by default) | `1` |
| `GGML_CUDA_GRAPH_DEBUG` | CUDA graphs debug log (needs `-v`) | `1` |

### Performance options

**CUDA graphs (enabled by default)**: no configuration needed. Measured
Qwen3.5-2B tg128 87.69 → 90.81 t/s (+3.6%). To disable:

```bash
GGML_CUDA_DISABLE_GRAPHS=1 ~/ollama-mars/bin/ollama serve
```

**MTP speculative decoding (self-speculative, no extra draft model)**: pass
`draft_num_predict` in the request. `num_ctx` must be limited at the same
time — otherwise the VRAM-derived context is too large and MTP's doubled KV
cache runs out of memory:

```bash
curl http://127.0.0.1:11434/api/generate -d '{
  "model": "mymodel",
  "prompt": "The capital of France is",
  "stream": false,
  "options": {"num_ctx": 8192, "draft_num_predict": 3}
}'
```

Measured Qwen4-35B-A3B Q4_K_M: tg 33.34 → 44.34 t/s (+33%). Works only for
models with MTP weights (e.g. Qwen4-35B-A3B).

### Selecting GPUs

By default all Mars GPUs are visible and the engine splits model layers
automatically. To use a single card, set the visible-device variable before
`serve`:

```bash
CUDA_VISIBLE_DEVICES=1 ~/ollama-mars/bin/ollama serve   # use physical card 1 only
# or HPCC_VISIBLE_DEVICES=0 ... (both equivalent, both honored)
```

Note: selected cards are renumbered from 0 (standard visible-device
semantics); this is expected.

### Multimodal (vision) inference

Vision models need the **main GGUF and the mmproj GGUF imported together**
(two `FROM` lines) plus `CAPABILITY vision`:

```dockerfile
FROM /path/to/Qwen3.5-2B-Q4_K_M.gguf
FROM /path/to/mmproj-F16.gguf
CAPABILITY vision
```

```bash
~/ollama-mars/bin/ollama create qwen35-mm -f Modelfile
```

After import, `ollama show qwen35-mm` lists the Projector layers. Image
requests then work (image as base64):

```bash
curl http://127.0.0.1:11434/api/generate -d '{
  "model": "qwen35-mm",
  "prompt": "What is in this image?",
  "images": ["<base64 image>"],
  "stream": false
}'
```

The OpenAI-compatible `messages` with `image_url` (base64 data URL) works the
same. Note: declaring `CAPABILITY vision` without the mmproj layers fails
with "model does not support multimodal requests".

### About `ollama pull`

`ollama pull` downloads from `registry.ollama.ai`. In **air-gapped or
domain-blocked** environments it fails with:

```
Error: pull model manifest: Get "https://registry.ollama.ai/v2/...": dial tcp ...: i/o timeout
```

This is network unreachability, not a port defect. Use `ollama create` from a
local GGUF offline. In connected environments `pull` works normally; for a
private registry use a fully-qualified model name
(`<host>/<namespace>/<model>:<tag>`).

### Model requirements and acquisition

Like llama.cpp, models must be **GGUF format**. Two acquisition routes:

1. **Ready-made GGUF**: official `-GGUF` repos on HF, or quantization repos
   (unsloth/bartowski etc.) — download the desired `.gguf`, **no conversion
   needed**, import with `ollama create`.
2. **Convert yourself**: with safetensors weights only, run
   `convert_hf_to_gguf.py` to f16 GGUF first, then `llama-quantize`
   (route documented in MODEL-GUIDE.md of the llama.cpp-mars repo).

> Note: models pulled from the ollama.com registry carry private metadata and
> are not the standard route for this repo (and unreachable offline). This
> repo follows the HF GGUF ecosystem.

Quantization quick reference (sizes approximate relative to f16):

| Level | Size | Quality | Use |
|---|---|---|---|
| F16/BF16 | 100% | lossless | dev/debug, precision comparison |
| Q8_0 | ~53% | ≈lossless | ample VRAM |
| Q6_K | ~41% | near-lossless | high quality |
| **Q4_K_M** | **~30%** | **good (balance)** | **recommended default** |
| IQ4_XS | ~27% | ≈Q4_K_M | tight VRAM (needs imatrix) |
| Q3_K_M | ~24% | usable (lossy) | very tight VRAM |
| Q2_K / IQ2_XXS | ~22% / ~16% | visibly worse | extreme compression fallback |

- **Default Q4_K_M**: the end-to-end verification level (Qwen3.5-2B and
  Qwen4-35B-A3B both verified at this level).
- Import: `printf 'FROM /path/to/model-Q4_K_M.gguf\n' > Modelfile` then
  `ollama create <name> -f Modelfile`.
- Engine-side boundaries: KV cache fixed f16 (FA f16×f16 only); MoE models
  can stack MTP; architecture support matrix (194 archs) and VRAM estimation
  in MODEL-GUIDE.md of the llama.cpp-mars repo.

## 8. Requirements

- Hardware: Mars GPU (GPU1 pinned for this activity)
- Software floor: HTHPCC SDK ≥ 3.10.2.6; engine payload with
  `-DGGML_BACKEND_DL=ON`
- Key dependencies:

| Dependency | Version | Notes |
|---|---|---|
| llama.cpp-mars engine | v1.2.0 line (b13494) | native payload; Ollama v0.40.23 pin b13269 is an ancestor |
| Go | 1.26.11 | container build (glibc 2.35) |

Dependency file: [mars/DEPS.md](mars/DEPS.md).

## 9. Release

- Source release per tag (release identifier carries the stack suffix — see the Releases page and AGENTS.md); assets: tar.gz + .run; Releases page:
  https://github.com/mzyuan-metax/ollama-mars/releases
- License: MIT (upstream Ollama).

## Disclaimer

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
