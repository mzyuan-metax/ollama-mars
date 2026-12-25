[中文版](README_CN.md)

# ollama-mars

## 1. Overview

Ollama is a lightweight local LLM runtime: unified model management
(pull/create/run), a native API plus an OpenAI-compatible interface, concurrent
scheduling and tool calling. This repository is its port to the Mars HTHPCC
(hpcc) stack: a **zero-source-patch pure integration port** — Ollama's Go
orchestration layer builds unmodified, and the GPU inference engine reuses the
ported, real-card-verified llama.cpp-mars (Ollama drives llama-server as a
subprocess over HTTP; the Go layer contains no GPU code). Verified
end-to-end on real Mars GPU hardware.

> Upstream source: [ollama/ollama](https://github.com/ollama/ollama) (MIT License), baseline v0.40.23.
> Version line and release identifiers (incl. SDK version) live in
> [AGENTS.md](AGENTS.md) and tags; engine-side version line in llama.cpp-mars.

### Versions

| Branch | Version | Highlights |
|---|---|---|
| `main` | 0.40.23 | Pure integration port; engine payload llama.cpp-mars v1.2.0.1 (b13494); FA/MTP/mmproj follow-ups |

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

- Service API: **5/7 = 71.4%** gate-probed endpoints (/api/version, /api/tags,
  /api/generate, /api/chat, /v1/chat/completions); pull/push ❌ (network
  gating); show/ps/embed/cp ⏳.
- CLI: **7/13 = 53.8%** (serve/create/rm/list/ps/show/gpu-discover verified);
  pull/push/login family ❌ (network); run/stop/cp/runner ⏳.

## 4. Prompt

```text
Port Ollama to Mars HTHPCC.
Build: mars/build-go.sh (ubuntu:22.04 container) + mars/build-payload.sh (engine).
Verify: bash mars/tests/run_all.sh  (service e2e: serve/create/endpoints/CLI)
```

Full prompt and constraints: [mars/QUICK_START.md](mars/QUICK_START.md).

## 5. Build

```bash
bash mars/build-go.sh                                  # Go binary (container)
LLAMA_CPP_MARS=<checkout> bash mars/build-payload.sh   # engine payload
```

Details: [mars/QUICK_START.md](mars/QUICK_START.md) §1 + AGENTS.md "Build".

## 6. Verify

```bash
bash mars/tests/run_all.sh
```

Details: [mars/QUICK_START.md](mars/QUICK_START.md) §2.

## 7. Run (Demo)

```bash
source ~/ollama-mars/env.sh
CUDA_VISIBLE_DEVICES=<free> ~/ollama-mars/bin/ollama serve
printf 'FROM /path/to/model.gguf\n' > Modelfile
~/ollama-mars/bin/ollama create mymodel -f Modelfile
curl http://127.0.0.1:11434/api/generate -d '{"model":"mymodel","prompt":"hi","stream":false}'
```

## 8. Requirements

- Hardware: Mars GPU (GPU1 pinned for this activity)
- Software floor: HTHPCC SDK ≥ 3.10.2.6; engine payload with
  `-DGGML_BACKEND_DL=ON`
- Key dependencies:

| Dependency | Version | Notes |
|---|---|---|
| llama.cpp-mars engine | v1.2.0.1 (b13494) | native payload; Ollama v0.40.23 pin b13269 is an ancestor |
| Go | 1.26.11 | container build (glibc 2.35) |

Dependency file: [mars/DEPS.md](mars/DEPS.md).

## 9. Release

- Source release per tag (release identifier carries the stack suffix — see the Releases page and AGENTS.md); assets: tar.gz + .run; Releases page:
  https://github.com/mzyuan-metax/ollama-mars/releases
- License: MIT (upstream Ollama).

## Disclaimer

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
