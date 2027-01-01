# ollama-mars

[English](README.md)

## 1. 概述

Ollama 是一个轻量级本地大模型运行框架。核心能力：

1. 统一的模型管理（pull/create/run）。
2. 原生 API 与 OpenAI 兼容接口。
3. 并发调度与工具调用支持。

本仓库是它在 Mars HTHPCC(hpcc) 软件栈上的移植版：**零源码补丁的纯集成移植**：

1. Ollama 的 Go 编排层原样构建。
2. GPU 推理引擎复用已移植验证的 llama.cpp-mars（Ollama 以子进程 + HTTP 方式
   驱动 llama-server，Go 层不含任何 GPU 代码）。
3. 已在真实 Mars GPU 上完成端到端验证。

> 上游源：[ollama/ollama](https://github.com/ollama/ollama)（MIT License），基线 v0.40.23。
> 版本线与发布标识（含 SDK 版本）见 [AGENTS.md](AGENTS.md) 与 tags；引擎侧版本线见
> llama.cpp-mars。

### 版本

| 分支 | 版本 | 特性要点 |
|---|---|---|
| `main` | v0.40.23 | 当前基线：零补丁集成 + llama.cpp-mars v1.2.0 线引擎（b13494，GGML_BACKEND_DL=ON） |

## 2. 特性

**支持**：

1. Ollama 全功能 CLI 与服务：`ollama serve` / `run` / `create` / `cp` / `rm` / `ps` 等
2. 原生 API（`/api/*`）与 OpenAI 兼容接口（`/v1/chat/completions` 等）
3. Mars GPU 推理：GPU 自动发现（经 ggml 后端探测）、显存感知调度、全层 offload
4. 多卡设备指定：`CUDA_VISIBLE_DEVICES` / `HPCC_VISIBLE_DEVICES`（运行时均支持）
5. CUDA graphs 解码加速（引擎侧默认启用，经 Ollama 路径实测生效）
6. MTP 投机解码：引擎支持 `--spec-type draft-mtp`（Qwen4-35B-A3B 实测生成提速约
   24%；Ollama 侧透传见 AGENTS.md）
7. 多模态（图像）推理：主 GGUF + mmproj GGUF 一起 `ollama create`，图文请求实测通过
8. 离线模型供给：本地 GGUF 经 `ollama create` 导入（无需 registry 网络）
9. 真卡验证模型：Qwen3.5-2B（GGUF Q4_K_M，create → 生成 → OpenAI API → 图文多模态全链路）

**不支持 / 已知限制**：

1. macOS（Metal/MLX）与 Windows 形态不在范围（仅 Linux x86_64）
2. ollama.com registry 在线 `pull`（离线环境用本地 GGUF `create` 替代；compat
   兼容层未启用）
3. 引擎侧限制继承自 llama.cpp-mars：FlashAttention 仅 f16×f16 KV、KV cache
   固定 f16、无 VMM/NCCL
4. FlashAttention 不会自动开启（后端上报算力为 0），需
   `OLLAMA_FLASH_ATTENTION=1` 手动开启
5. MTP 需显式设 `num_ctx`（默认上下文过大，双份 KV cache 会显存不足）
6. `enable_thinking`/`think` 参数经 Ollama 对 GGUF 思考模型（qwen35/qwen4）不能
   关闭思考（上游 Ollama 限制，非移植缺陷）——模型照样思考；改用 thinking 默认 +
   充足 `max_tokens`（≥512），答案在思考块后出现（详见 AGENTS.md）

## 3. 功能

核心能力：本地模型仓库 + 服务（原生 + OpenAI 兼容 API）、GPU 调度与发现、
投机解码与多模态透传。

**测试覆盖**（真机验证；四态清单见 [mars/reports/](mars/reports/)，可经
[mars/tests/run_all.sh](mars/tests/run_all.sh) 复现）：

1. 服务 API：**5/7 = 71.4%** 门禁探测端点（/api/version、/api/tags、
   /api/generate、/api/chat、/v1/chat/completions）；pull/push ❌（网络门控）；
   show/ps/embed/cp ⏳。
2. CLI：**7/13 = 53.8%**（serve/create/rm/list/ps/show/gpu-discover 已验证）；
   pull/push/login 族 ❌（网络）；run/stop/cp/runner ⏳。

## 4. 提示词

```text
Port Ollama to Mars HTHPCC.
Build: mars/build-go.sh (ubuntu:22.04 container) + mars/build-payload.sh (engine).
Verify: bash mars/tests/run_all.sh  (service e2e: serve/create/endpoints/CLI)
```

完整提示词与约束：[mars/QUICK_START.md](mars/QUICK_START.md)。

## 5. 编译

大多数用户直接用 Release 的预编译包即可（见下方「运行」）。只有需要自行构建时
才执行本节。

前置条件：Linux x86_64；构建 Go 二进制需要 docker，构建引擎 payload 需要
Mars HTHPCC SDK（`/opt/hpcc`，含 cu-bridge）、cmake 与 ninja。

```bash
bash mars/build-go.sh        # 构建 ollama 二进制，输出 dist/ollama
bash mars/build-payload.sh   # 构建引擎并组装 lib/ollama 目录
```

完整环境说明见 [AGENTS.md](AGENTS.md)。

## 6. 验证

在 Mars GPU 机器上执行：

```bash
bash mars/tests/run_all.sh
cd ~/ollama-mars && source env.sh
bin/ollama gpu-discover --lib-dir lib/ollama --lib-dir lib/ollama/hpcc
```

正常情况下 gpu-discover 会列出 Mars GPU（含显存信息）。逐项门禁数据见
[AGENTS.md](AGENTS.md)。

## 7. 运行

预编译包有两种安装方式：

**方式一：`.run` 自安装包（推荐）**——单文件，安装到 `/opt/ollama-mars`，环境
变量只写入 `/etc/profile.d/ollama-mars.sh` 标记块（装完新开终端即可直接使用，
卸载零残留）：

```bash
sudo bash ollama-mars-v0.40.23-hpcc3.10.2.6-x86_64.run   # 安装（需 root）
sudo /opt/ollama-mars/uninstall.sh                        # 卸载（清单驱动）
```

**方式二：tar.gz 预编译包**——解压得到 `~/ollama-mars` 目录：

```bash
tar -xzf ollama-mars-v0.40.23-hpcc3.10.2.6-linux-x86_64.tar.gz -C ~/
cd ~/ollama-mars && source env.sh   # 设置 LD_LIBRARY_PATH、OLLAMA_MODELS 等；新终端都需 source 一次
```

以下命令以方式二的 `~/ollama-mars` 为例（方式一请把路径换成
`/opt/ollama-mars`，或新开终端直接用）。先做一次性环境配置：

**启动服务**（保持终端运行，或放到后台）：

```bash
~/ollama-mars/bin/ollama serve
```

**导入模型**（离线环境：从本地 GGUF 文件导入，不需要联网）：

```bash
cat > ~/ollama-mars/Modelfile <<'EOF'
FROM /path/to/Qwen3.5-2B-Q4_K_M.gguf
EOF
~/ollama-mars/bin/ollama create mymodel -f ~/ollama-mars/Modelfile
```

**调用服务**——两种方式任选：

```bash
# Ollama 原生 API
curl http://127.0.0.1:11434/api/generate \
  -d '{"model":"mymodel","prompt":"你好","stream":false}'

# OpenAI 兼容 API（可直接用 OpenAI SDK，base_url 填 http://127.0.0.1:11434/v1）
curl http://127.0.0.1:11434/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"mymodel","messages":[{"role":"user","content":"你好"}]}'
```

### 环境变量

`env.sh` 已设置前三项；其余按需在启动 `serve` 前导出。

| 变量 | 作用 | 示例 |
|---|---|---|
| `LD_LIBRARY_PATH` | 运行时库路径，必须含 payload 与 SDK 目录 | `~/ollama-mars/lib/ollama:~/ollama-mars/lib/ollama/hpcc:/opt/hpcc/lib` |
| `OLLAMA_MODELS` | 模型仓库目录（weights/manifests 存放位置） | `~/ollama-mars/models` |
| `OLLAMA_HOST` | 服务监听地址，默认 `127.0.0.1:11434` | `0.0.0.0:11434`（允许其他机器访问） |
| `OLLAMA_FLASH_ATTENTION` | 强制开启 FlashAttention；不设置时因后端名为 HPCC 不会自动开启 | `1` |
| `OLLAMA_CONTEXT_LENGTH` | 默认上下文长度，不设置时按显存自动推算（可能过大） | `8192` |
| `OLLAMA_NUM_PARALLEL` | 并发请求数 | `4` |
| `OLLAMA_KEEP_ALIVE` | 模型在显存中的保留时间 | `10m` |
| `OLLAMA_REMOTES` | 允许访问的远程模型主机，默认 `ollama.com` | 保持默认即可 |
| `CUDA_VISIBLE_DEVICES` / `HPCC_VISIBLE_DEVICES` | 指定使用哪些 Mars GPU（两者均受运行时支持，效果相同）；被选中的卡会重新编号为 0 | `0` 或 `1` |
| `GGML_CUDA_DISABLE_GRAPHS` | 关闭 CUDA graphs（默认已启用） | `1` |
| `GGML_CUDA_GRAPH_DEBUG` | 输出 CUDA graphs 调试日志（需配合 `-v`） | `1` |

### 性能选项

**CUDA graphs（默认启用）**：无需配置。实测 Qwen3.5-2B tg128 由 87.69 提升到
90.81 t/s（+3.6%）。如需关闭：

```bash
GGML_CUDA_DISABLE_GRAPHS=1 ~/ollama-mars/bin/ollama serve
```

**MTP 投机解码（自投机，无需额外 draft 模型）**：请求时带
`draft_num_predict`。注意必须同时限制 `num_ctx`——否则按显存自动推算的上下文
过大，MTP 需要双份 KV cache 会导致显存不足：

```bash
curl http://127.0.0.1:11434/api/generate -d '{
  "model": "mymodel",
  "prompt": "The capital of France is",
  "stream": false,
  "options": {"num_ctx": 8192, "draft_num_predict": 3}
}'
```

实测 Qwen4-35B-A3B Q4_K_M：tg 由 33.34 提升到 44.34 t/s（+33%）。仅对带 MTP
权重的模型有效（如 Qwen4-35B-A3B）。

### 指定使用的 GPU

默认所有 Mars GPU 都可见，由引擎自动切分模型层。如需只用某张卡，在启动
`serve` 前设置可见设备变量：

```bash
CUDA_VISIBLE_DEVICES=1 ~/ollama-mars/bin/ollama serve   # 只用物理第 1 张卡
# 或 HPCC_VISIBLE_DEVICES=0 ...（两者效果相同，运行时均支持）
```

注意：被选中的卡会重新编号为 0（标准 visible-device 语义），这是正常现象。

### 多模态（图像）推理

视觉模型需把**主 GGUF 与 mmproj GGUF 一起**导入（两条 `FROM`），并声明
`CAPABILITY vision`：

```dockerfile
FROM /path/to/Qwen3.5-2B-Q4_K_M.gguf
FROM /path/to/mmproj-F16.gguf
CAPABILITY vision
```

```bash
~/ollama-mars/bin/ollama create qwen35-mm -f Modelfile
```

导入后 `ollama show qwen35-mm` 会列出 Projector 层。之后即可发图文请求（图像
用 base64）：

```bash
curl http://127.0.0.1:11434/api/generate -d '{
  "model": "qwen35-mm",
  "prompt": "这张图里是什么？",
  "images": ["<base64 图像>"],
  "stream": false
}'
```

OpenAI 兼容接口的 `messages` 里用 `image_url`（base64 data URL）同样可用。
注意：只声明 `CAPABILITY vision` 而不带 mmproj 层会报 "model does not support
multimodal requests"。

### 关于 `ollama pull`

`ollama pull` 需要从 `registry.ollama.ai` 下载模型。在**离线或无外网访问该
域名**的环境会失败，典型报错：

```
Error: pull model manifest: Get "https://registry.ollama.ai/v2/...": dial tcp ...: i/o timeout
```

这不是移植缺陷，而是网络不可达。离线环境请用上面的 `ollama create` 从本地
GGUF 导入。如果部署在有外网的环境，`pull` 可正常使用；如需访问私有 registry，
使用全限定模型名（`<host>/<namespace>/<model>:<tag>`）。

### 模型要求与下载

和 llama.cpp 一样，模型必须是 **GGUF 格式**。两种方式获取：

1. **直接下载现成 GGUF**：HF 上模型官方 `-GGUF` 仓或 unsloth/bartowski 等量化
   仓，下载对应量化的 `.gguf` 文件，**无需转换**，用 `ollama create` 导入即可。
2. **自行转换**：只有 safetensors 权重时，需先用 `convert_hf_to_gguf.py` 转
   f16 GGUF，再用 `llama-quantize` 量化（流程见 llama.cpp-mars 仓的
   MODEL-GUIDE.md）。

> 注意：从 ollama.com registry `pull` 的模型包带私有元数据，不是本仓的标准
> 路线（且离线环境不可达）。本仓走 HF GGUF 生态。

量化档位速查（体积为相对 f16 的近似比例）：

| 档位 | 体积 | 质量 | 适用 |
|---|---|---|---|
| F16/BF16 | 100% | 无损 | 开发调试、精度对拍 |
| Q8_0 | ~53% | ≈无损 | 显存充裕 |
| Q6_K | ~41% | 近无损 | 高质量要求 |
| **Q4_K_M** | **~30%** | **好（平衡点）** | **部署推荐默认** |
| IQ4_XS | ~27% | 接近 Q4_K_M | 显存紧张（需 imatrix 版） |
| Q3_K_M | ~24% | 可用（有损） | 显存很紧 |
| Q2_K / IQ2_XXS | ~22% / ~16% | 明显下降 | 极限压缩兜底 |

- **默认选 Q4_K_M**：端到端验证档位（Qwen3.5-2B、Qwen4-35B-A3B 均以此验证）。
- 导入命令：`printf 'FROM /path/to/model-Q4_K_M.gguf\n' > Modelfile` 后
  `ollama create <名称> -f Modelfile`。
- 引擎侧边界：KV cache 固定 f16（FA 仅 f16×f16）；MoE 模型可叠加 MTP 加速；
  架构支持判断（194 种）与显存估算见 llama.cpp-mars 仓的 MODEL-GUIDE.md。

## 8. Requirements

- 硬件：Mars GPU（本活动钉 GPU1）
- 软件门槛：HTHPCC SDK ≥ 3.10.2.6；引擎 payload 需 `-DGGML_BACKEND_DL=ON`
- 关键依赖：

| 依赖 | 版本 | 说明 |
|---|---|---|
| llama.cpp-mars 引擎 | v1.2.0 线（b13494） | 原生 payload；Ollama v0.40.23 pin b13269 为其祖先 |
| Go | 1.26.11 | 容器构建（glibc 2.35） |

依赖文件：[mars/DEPS.md](mars/DEPS.md)。

## 9. Release 情况

各版本以 tag 发布，Release 提供两种预编译包：

1. `ollama-mars-v<版本>-hpcc<SDK>-linux-x86_64.tar.gz`（解压后即
   `~/ollama-mars` 目录结构）
2. `ollama-mars-v<版本>-hpcc<SDK>-x86_64.run`（自解压安装器，装到
   `/opt/ollama-mars`）

见 [Releases](../../releases) 页。许可与引用：见 [LICENSE](LICENSE)（MIT）；
Ollama 与 llama.cpp 均为 MIT 许可开源项目。

## Disclaimer / 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
