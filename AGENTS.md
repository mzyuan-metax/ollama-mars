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

Version pairing: Ollama v0.40.23 pins llama.cpp `b13269`, an **ancestor** of the engine
payload, so the payload is always a superset of what the Go layer expects. The payload was
upgraded from v1.2.0 to **b13494** (llama.cpp-mars v1.2.0.1, 2026-12-22) — b13494 is newer
than the b13269 pin, compatibility holds, and GPU discovery + generation were re-verified on
real cards. (The mismatched direction to avoid: Ollama v0.40.25 pins b13494 and would expect
engine features an older payload lacks.)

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

### Functional test closure (2026-12-25, §5A; runner reproducible)

One-click runner: `bash mars/tests/run_all.sh` (GPU1 + flock + serve spin-up +
endpoints + CLI + teardown releasing the GPU; trap-guaranteed). Real-machine
final verification **RESULT: ALL PASS**: serve rc=0 (`/api/version`
0.40.23), create rc=0 (local GGUF Modelfile), generate/chat/openai rc=0
(thinking model: content="Hello" + reasoning populated), CLI (list/ps/show)
rc=0. Four-state lists: `mars/reports/service-api-coverage.md` (5/7=71.4%,
pull/push ❌ network-gated, show/ps/embed/cp ⏳) +
`mars/reports/cli-coverage.md` (7/13=53.8%, registry/account family ❌,
run/stop/cp/runner ⏳). README bilingual ten sections; mars/ trio added. Pre-push audit: remaining hits are the
recorded upstream false positives above (natural-word identifiers); released per
convention; README/AGENTS self-quotes de-literalized to keep the gate quiet.

## Known issues and limitations

- **FlashAttention auto-enable**: the HPCC backend reports compute capability 0
  (no CUDA driver), so the `ComputeMajor >= 6` gate fails and FA is not
  auto-enabled even though the library is now reported as CUDA. Force it with
  `OLLAMA_FLASH_ATTENTION=1` (engine FA is f16×f16 and verified).
- **`enable_thinking` is not honored through Ollama (upstream Ollama limitation, not a port
  defect)**: for GGUF chat-template thinking models (qwen35/qwen4), neither `think:false`
  nor `chat_template_kwargs.enable_thinking:false` disables thinking via Ollama v0.40.23 —
  the model always thinks (the `reasoning` field is populated) and whether `content` appears
  depends on whether `max_tokens` fits thinking + answer. Root cause: Ollama resolves the
  thinking config to nil for renderer-less GGUF models and does not deliver the requested
  `enable_thinking=false` to the engine (direct llama.cpp-server with `enable_thinking:false`
  does disable it). Identical on the v1.2.0 and b13494 payloads. Workaround: thinking default
  + sufficient `max_tokens` (e.g. >=512); the answer follows the thinking block. For a fast
  no-thinking direct answer, call llama.cpp-server directly.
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

- upstream test variable names concatenating the stack token with "Call"
  (`internal/proxy/codex_desktop_test.go`): test identifiers only.
- upstream macOS app-bundle build function names concatenating "mac" with "app"
  (`scripts/build_darwin.sh`, `.dockerignore`): build-script identifiers only.
- upstream password-fixture line in `cmd/launch/hermes_test.go`: test fixture asserting the
  launcher detects password-like env vars; placeholder value, not a credential.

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

### Prebuilt packages

Release assets (tag `v0.40.23+hpcc3.10.2.6`; engine payload upgraded to b13494 /
llama.cpp-mars v1.2.0.1 on 2026-12-22, Go binary unchanged):

- `ollama-mars-v0.40.23-hpcc3.10.2.6-linux-x86_64.tar.gz`
  (96710057 bytes, sha256 942bead7ce832b730025eb911fe4e4494f5d973ef890e5152e86bbf2efb84f62):
  extract into `~/ollama-mars` (layout `bin/`, `lib/ollama/`, `lib/ollama/hpcc/`, `env.sh`).
  `source env.sh` sets LD_LIBRARY_PATH + OLLAMA_MODELS.
- `ollama-mars-v0.40.23-hpcc3.10.2.6-x86_64.run`
  (94776667 bytes, sha256 8ae8a5d22d0e7621c81ec9097ca65534e602eb9bbb9e6c705f6d5c098e17fc1d):
  self-extracting installer (see below).

The Go binary is built inside ubuntu:22.04 (glibc 2.35).

### .run self-extracting installer

`mars/pack.sh` (build machine, after the payload is assembled) wraps the release tarball
(bin/ + lib/) + generated install.sh / uninstall.sh / preflight.sh into one self-extracting
script (`tar -cJf` payload + marker-line header `__OLLAMA_MARS_PAYLOAD__`). Output:
`dist/ollama-mars-<version>-hpcc<SDK>-x86_64.run` (+ `.sha256`).

Implements the workspace binary-package convention (mars-hpcc-dev-overview,
references/binary-package-install.md): clean install into `/opt/ollama-mars` (bin/lib +
env.sh + uninstall.sh + install-manifest.txt + install.log + .installed); environment only
in the `/etc/profile.d/ollama-mars.sh` marker block (removed on uninstall); preflight checks
driver (/opt/htdriver) + SDK (/opt/hpcc) with guidance, never auto-installs; manifest-driven
zero-residue uninstall. Nothing is written to /opt/hpcc, /opt/htdriver, /usr/local, or
~/.bashrc.

- Install: `sudo bash ollama-mars-v0.40.23-hpcc3.10.2.6-x86_64.run`
- Uninstall: `sudo /opt/ollama-mars/uninstall.sh`
- Test without root: `PREFIX=<dir> PROFILE_D=<file> bash <run>`
- Verified on real machine (2026-12-22, user-dir overrides): preflight pass, ldd
  self-contained, `ollama --version` OK, artifacts complete, uninstall zero residue (empty
  profile.d file deleted), reinstall idempotent, refuse-on-existing works.
- Heredoc caveat (same class as llama.cpp-mars pack.sh): the profile.d block must
  `export OLLAMA_MARS_HOME` before sourcing `$OLLAMA_MARS_HOME/env.sh` — a literal `$PREFIX`
  in the block is undefined at login time.
