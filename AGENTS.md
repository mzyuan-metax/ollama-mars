# AGENTS.md

## Building

For a full build from the repository root:

```sh
cmake -B build .
cmake --build build --parallel 8
./ollama serve
```

For quick Go-only iteration against an existing native payload:

```sh
go build .
go run . serve
```

See `docs/development.md` for prerequisites, platform notes, GPU backends, and
the full development workflow.

---

# Mars HTHPCC port notes (this fork)

Fork-specific implementation notes. The upstream instructions above still apply
to upstream-convention builds; this section documents the Mars port.

## Port approach (integration + one 2-line discovery patch)

This is a **pure integration port** — the Ollama source tree is unmodified
(baseline v0.40.23, tag `v0.40.23`; only `.github/` CI files removed and one
2-line discovery mapping added, see below), because Ollama's architecture
separates concerns:

- The Go layer (API server, model management, scheduler, GPU discovery) contains
  **no GPU code**; it drives inference by spawning `llama-server` as a subprocess
  and talking HTTP to it (`/completion`, `/v1/chat/completions`, etc.).
- The GPU engine is llama.cpp. We reuse the already-ported, real-card-verified
  llama.cpp-mars build as the native payload (`lib/ollama/` + `lib/ollama/hpcc/` layout).
- GPU discovery uses Ollama's **generic GGML backend probe**: it dlopens
  `libggml-base.so`/`libggml.so` and loads backend modules via
  `ggml_backend_load()` — backend-agnostic, so the Mars-built
  `libggml-cuda.so` is discovered as a GPU device.

### The one source patch: HPCC backend reported as CUDA

The engine shim registers the ggml backend as `HPCC`. Ollama's device handling
treats only `CUDA`/`ROCm`/`Vulkan` specially (visible-device filtering,
flash-attention gating). A 2-line change in the two library-name normalizers
maps the `HPCC` backend name to `CUDA` so Ollama handles Mars GPUs as
first-class CUDA devices:

- `discover/native_probe_platform.go` `ggmlProbeLibraryName()`: `case "cuda", "hpcc":`
- `discover/native_probe.go` `normalizeNativeProbeLibrary()`: `case "cuda", "hpcc":`

Effect: Ollama applies CUDA visible-device filtering (`CUDA_VISIBLE_DEVICES`) and
the CUDA code paths to Mars GPUs. Note flash-attention auto-enable still requires
`OLLAMA_FLASH_ATTENTION=1`, because the HPCC backend reports compute capability 0
(no CUDA driver), which fails the `ComputeMajor >= 6` gate. Generation verified
unchanged (Qwen3.5-2B Q4_K_M ~90 t/s) after the patch.

Version pairing: Ollama v0.40.23 pins llama.cpp `b13269`, which is an **ancestor**
of llama.cpp v1.2.0 (the llama.cpp-mars baseline) — the engine is a strict
superset of what the Go layer expects. (Ollama v0.40.25 pins `b13494`, 126 commits
*newer* than v1.2.0 — that direction would expect engine features v1.2.0 lacks,
so v0.40.23 is the correct pairing for the llama.cpp-mars v1.2.0 engine.)

## Engine payload: GGML_BACKEND_DL=ON is required

The llama.cpp-mars default build does **not** define `GGML_BACKEND_DL`, so its
`libggml-cuda.so` lacks the `ggml_backend_init` entry point. Ollama's discovery
loads backends exclusively through `ggml_backend_load()` (which dlsyms
`ggml_backend_init`); without the entry, discovery returns **zero devices** even
though the backend initializes fine via static linking. Fix: build the engine
with `-DGGML_BACKEND_DL=ON` (`mars/build-payload.sh` does this). The flag only
adds the entry-point macro (`GGML_BACKEND_DL_IMPL` in `ggml-backend-impl.h`) —
no behavioral change otherwise. With it, `llama-server` loads the backend at
runtime via `GGML_BACKEND_PATH` (set by Ollama) or `ggml_backend_load_all()`.

## Build

1. **Go binary** (`mars/build-go.sh`): builds inside `ubuntu:22.04` (glibc 2.35 —
   matches Mars real-card machines; a newer host glibc produces binaries that do
   not run on the target). Requires docker + a Go 1.26.11 tarball (`GO_TARBALL`).
   Stamps `version.Version` via ldflags. CGO is required (GPU discovery uses dlopen;
   sqlite3 is bundled). Output: `dist/ollama`.
2. **Engine payload** (`mars/build-payload.sh`): builds llama.cpp-mars with
   `-DGGML_BACKEND_DL=ON` (plus its default HPCC shim / graphs-ON flags) and
   assembles `<PREFIX>/lib/ollama/` (llama-server + base/ggml/cpu/llama libs) and
   `<PREFIX>/lib/ollama/hpcc/` (libggml-cuda.so). Point `LLAMA_CPP_MARS` at a
   llama.cpp-mars checkout (default: repo sibling).

## Deployment and runtime

```bash
export LD_LIBRARY_PATH=<PREFIX>/lib/ollama:<PREFIX>/lib/ollama/hpcc:/opt/hpcc/lib:/opt/hpcc/ompi/lib
export OLLAMA_MODELS=<models-dir>
<PREFIX>/bin/ollama serve
```

- `LD_LIBRARY_PATH` must include the payload dirs (the engine libs resolve their
  runtime deps from there) and the HPCC SDK lib dir.
- Ollama sets `GGML_BACKEND_PATH` for the spawned llama-server automatically from
  the discovered backend module.
- Offline model supply: `ollama create <name> -f Modelfile` with `FROM <local .gguf>`
  (no registry network needed). `ollama pull` from ollama.com requires network.
- The `llama/compat/` layer (legacy Ollama-registry blob translation) is present
  but unused in this port; models come from standard GGUF files.

## Verification (real card, 2026-12-21)

- `ollama gpu-discover`: 2 Mars GPUs enumerated (library `HPCC`, ~63.6 GiB each,
  PCI ids present); VRAM-based scheduling computed default context 262144.
- `ollama create` from local Qwen3.5-2B Q4_K_M GGUF: success (blob + manifest).
- `/api/generate` and `/v1/chat/completions`: correct generations (Qwen3.5
  thinking-model behavior intact).
- Performance: warm generation ~90 t/s (Qwen3.5-2B Q4_K_M), on par with direct
  llama-server; CUDA graphs confirmed active through Ollama (runner log
  "graphs reused"). A one-off 120 s cold model load was observed while the host
  was under heavy external I/O/CPU load (warm load is 0.0 s); environmental,
  not a port defect.
- Engine-side gates (tbo per-backend, llama-bench A/B, MTP) are tracked in
  llama.cpp-mars / ggml-mars.

## Known issues and limitations

- **FlashAttention auto-enable**: the HPCC backend reports compute capability 0
  (no CUDA driver), so the `ComputeMajor >= 6` gate fails and FA is not
  auto-enabled even though the library is now reported as CUDA. Force it with
  `OLLAMA_FLASH_ATTENTION=1` (engine FA is f16×f16 and verified).
- **MTP requires explicit `num_ctx`**: MTP doubles KV cache; the VRAM-derived
  default context (262144 on 2 GPUs) is too large and MTP load fails. Set
  `num_ctx` (e.g. 8192) in the request options. See "MTP passthrough" below.
- **Multi-GPU device pinning**: works via `CUDA_VISIBLE_DEVICES` /
  `HPCC_VISIBLE_DEVICES` set before `serve` (runtime honors both; selected cards
  renumber to 0). Ollama's internal per-device filtering for a chosen subset is
  driven by the scheduler; fine-grained pinning beyond the env vars is a
  follow-up.
- Cold model load can be slow on a busy host (page-cache/IO contention); warm
  loads are immediate.
- macOS/Windows forms and registry online `pull` are out of scope (see README).

## Related skills

- `mars-hpcc-llamacpp` (engine port: shim, build, gates, release conventions)
- `mars-hpcc-ggml` (ggml tensor library port, same shim lineage)
- `mars-hpcc-offline-build` (air-gapped real-card build/run methodology)
- `mars-hpcc-github` (publishing conventions)

## Audit false-positives (recorded per publishing convention)

The pre-publish audit (`mars-hpcc-github` audit.sh) flags upstream Ollama test/build
identifiers as substring hits; all are natural-word false positives, reviewed and
passed (not modified — the port stays zero-patch):

- `ollamaCalls` / `ollamaCalled` (`internal/proxy/codex_desktop_test.go`): "ollama"+"Call"
  contains the forbidden stack-token substring; test variable names only.
- `_build_macapp` / `macapp` (`scripts/build_darwin.sh`, `.dockerignore`): "mac"+"app"
  (macOS app bundle); build-script identifiers only.
- `MATRIX_PASSWORD=secret` (`cmd/launch/hermes_test.go`): upstream test fixture asserting
  the launcher detects password-like env vars; placeholder value, not a credential.

## Feature follow-ups (2026-12-21)

### Multimodal (mmproj) support

Vision works by creating the model with the main GGUF **and** the mmproj GGUF as
two `FROM` lines, plus a `CAPABILITY vision` declaration (Ollama classifies the
second GGUF as a projector layer by its metadata kind):

```dockerfile
FROM /path/to/Qwen3.5-2B-Q4_K_M.gguf
FROM /path/to/mmproj-F16.gguf
CAPABILITY vision
```

```bash
ollama create qwen35-mm -f Modelfile
```

`ollama show` then lists a Projector layer. An image+text request is served by
llama-server's mtmd loader (`mtmd_model_loader: has vision encoder`,
`projector: qwen3vl_merger` in the log). Verified on real card with a 1×1 PNG.
Note: declaring `CAPABILITY vision` alone is not enough — the projector layer
must be present, otherwise llama-server throws "Multimodal data provided, but
model does not support multimodal requests."

### FlashAttention via environment variable

Ollama's FA auto-enable is gated on `Library=="CUDA"` plus compute capability;
the engine shim registers the backend as `HPCC`, so the gate does not trigger.
Confirmed in source: `LlamaServerFlashAttention()` — when `OLLAMA_FLASH_ATTENTION`
is explicitly set, it overrides the device gate entirely. So users can force FA
with `OLLAMA_FLASH_ATTENTION=1` (engine FA is f16×f16 and verified). No source
patch needed.

### MTP passthrough (requires bounded context)

`hasMTPDraft()` checks `nextn_predict_layers` via `Metadata.KeyValue()`, which
auto-prefixes the key with the architecture — so `qwen4exp.nextn_predict_layers`
in the GGUF is detected correctly. MTP activates when the request sets
`options.draft_num_predict > 0`, which makes Ollama pass `--spec-type draft-mtp`
plus `--spec-draft-backend-sampling` to llama-server.

**Important**: MTP creates a second context (target + draft), doubling KV cache.
When `num_ctx` is left unset, Ollama computes a huge default from total VRAM
(262144 on 2 GPUs) and MTP load fails with negative memory accounting
(`Load failed`, GPU-discovery watchdog timeout). Always set `num_ctx` explicitly
when using MTP. Verified (Qwen4-35B-A3B Q4_K_M, num_ctx=8192):
baseline 33.34 t/s -> MTP draft_num_predict=3 44.34 t/s (+33%); server log shows
`statistics draft-mtp: #gen drafts=25, #acc drafts=16`.

### `ollama pull` on air-gapped hosts

Fails with `dial tcp registry.ollama.ai:443: i/o timeout` — DNS resolves but the
host has no outbound access. This is a network restriction, not a port defect.
Offline model supply is `ollama create` from local GGUF (documented in README).
On networked hosts `pull` works normally; private registries use fully-qualified
names (`<host>/<namespace>/<model>:<tag>`).

### Prebuilt package

Release asset `ollama-mars-v0.40.23-hpcc3.10.2.6-linux-x86_64.tar.gz`
(93260955 bytes, sha256 7b3a4e0ff631692cb6b6839bb5e871c52552cf4d01eaff3f4ac309a289c42c4a;
includes the HPCC→CUDA discovery patch):
extract into `~/ollama-mars` (layout `bin/`, `lib/ollama/`, `lib/ollama/hpcc/`,
`env.sh`). `source env.sh` sets LD_LIBRARY_PATH + OLLAMA_MODELS. The Go binary
is built inside ubuntu:22.04 (glibc 2.35).
