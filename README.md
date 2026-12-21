# ollama-mars

## 概述

Ollama 是一个轻量级本地大模型运行框架:统一的模型管理(pull/create/run)、原生 API 与 OpenAI 兼容接口、并发调度与工具调用支持。本仓库是它在 Mars HTHPCC(hpcc)软件栈上的移植版:**零源码补丁的纯集成移植**——Ollama 的 Go 编排层原样构建,GPU 推理引擎复用已移植验证的 llama.cpp-mars(Ollama 以子进程 + HTTP 方式驱动 llama-server,Go 层不含任何 GPU 代码),并已在真实 Mars GPU 上完成端到端验证。

> 上游源:[ollama/ollama](https://github.com/ollama/ollama)(MIT License),基线 v0.40.23。
> **Mars 版本**:`ollama0.40.23-hpcc3.10.2.6`——本仓发布版本标识;引擎侧版本线见
> llama.cpp-mars 与 tags。

## 特性

**支持**:
- Ollama 全功能 CLI 与服务:`ollama serve` / `run` / `create` / `cp` / `rm` / `ps` 等
- 原生 API(`/api/*`)与 OpenAI 兼容接口(`/v1/chat/completions` 等)
- Mars GPU 推理:GPU 自动发现(经 ggml 后端探测)、显存感知调度、全层 offload
- CUDA graphs 解码加速(引擎侧默认启用,经 Ollama 路径实测生效)
- MTP 投机解码:引擎支持 `--spec-type draft-mtp`(Qwen4-35B-A3B 实测生成提速约 24%;Ollama 侧透传见 AGENTS.md)
- 离线模型供给:本地 GGUF 经 `ollama create` 导入(无需 registry 网络)
- 真卡验证模型:Qwen3.5-2B(GGUF Q4_K_M,create → 生成 → OpenAI API 全链路)

**不支持 / 已知限制**:
- macOS(Metal/MLX)与 Windows 形态不在范围(仅 Linux x86_64)
- ollama.com registry 在线 `pull`(离线环境用本地 GGUF `create` 替代;compat 兼容层未启用)
- 引擎侧限制继承自 llama.cpp-mars:FlashAttention 仅 f16×f16 KV、KV cache 固定 f16、无 VMM/NCCL
- 多模态(mmproj)端到端未验证(引擎库已构建)

**分支与版本特性**:

| 分支 | 版本 | 特性要点 |
|---|---|---|
| `main` | v0.40.23 | 当前基线:零补丁集成 + llama.cpp-mars v1.2.0 引擎(GGML_BACKEND_DL=ON) |

## 编译

前置条件:Linux x86_64 + docker(Go 二进制构建);引擎构建另需 Mars HTHPCC SDK(`/opt/hpcc` + cu-bridge)与 cmake/ninja;完整环境与脚本说明见 [AGENTS.md](AGENTS.md)。

```bash
bash mars/build-go.sh        # Go 编排层二进制(ubuntu:22.04 容器内构建,glibc 2.35 对齐目标机)→ dist/ollama
bash mars/build-payload.sh   # 引擎 payload:构建 llama.cpp-mars(GGML_BACKEND_DL=ON)并组装 lib/ollama 布局
```

## 验证

```bash
<PREFIX>/bin/ollama gpu-discover --lib-dir <PREFIX>/lib/ollama --lib-dir <PREFIX>/lib/ollama/hpcc
```

测试条件:Mars GPU 真卡。门禁:GPU 发现(设备枚举 + 显存)、`ollama create` 本地 GGUF 导入、`/api/generate` 与 `/v1/chat/completions` 生成、性能基线;逐项数据见 [AGENTS.md](AGENTS.md)。

## 运行

```bash
# 启动服务(运行时库路径须含 payload 与 HPCC SDK)
export LD_LIBRARY_PATH=<PREFIX>/lib/ollama:<PREFIX>/lib/ollama/hpcc:/opt/hpcc/lib:/opt/hpcc/ompi/lib
export OLLAMA_MODELS=<模型仓库目录>
<PREFIX>/bin/ollama serve &

# 离线导入本地 GGUF 模型
printf 'FROM /path/to/model-Q4_K_M.gguf\n' > Modelfile
<PREFIX>/bin/ollama create mymodel -f Modelfile

# 原生 API
curl http://127.0.0.1:11434/api/generate -d '{"model":"mymodel","prompt":"The capital of France is","stream":false}'

# OpenAI 兼容接口
curl http://127.0.0.1:11434/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"model":"mymodel","messages":[{"role":"user","content":"hello"}]}'
```

- Demo 案例:Qwen3.5-2B Q4_K_M 全链路(create → 生成 → OpenAI API),thinking 模型可经 `chat_template_kwargs` 控制思考输出
- 模型:GGUF 模型(选型与量化档位见 llama.cpp-mars 仓的 MODEL-GUIDE.md)
- 性能:真卡实测生成约 90 t/s 量级(Qwen3.5-2B Q4_K_M,与 llama-server 直跑相当)

## Release 情况

各版本以 tag 发布(源码 release);见 [Releases](../../releases) 页。许可与引用:见 [LICENSE](LICENSE)(MIT);Ollama 与 llama.cpp 均为 MIT 许可开源项目。

## Disclaimer / 免责声明

本仓库代码基于上游开源项目适配修改,仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险,均由使用者自行承担,仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱:labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.