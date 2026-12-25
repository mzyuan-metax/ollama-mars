# ENV — 真机环境快照 — ollama-mars

> 真卡机环境事实口径（无 IP/凭据）。复现对照此文件；约束与过程见根目录
> AGENTS.md「Mars HTHPCC port notes」。

| 项 | 值 |
|---|---|
| GPU | Mars GPU ×2（本活动 GPU1；serve 前 CUDA_VISIBLE_DEVICES pin） |
| SDK | HTHPCC SDK 3.10.2.6（`/opt/hpcc`） |
| 引擎 payload | llama.cpp-mars v1.2.0.1（b13494，GGML_BACKEND_DL=ON）；`lib/ollama/` + `lib/ollama/hpcc/` |
| Go 二进制构建环境 | ubuntu:22.04 容器（glibc 2.35）+ Go 1.26.11 tarball；CGO 必需 |
| Python | 不适用（Go 服务；引擎侧随 payload） |
| 模型供给 | 本地 GGUF（`ollama create`）；air-gapped 无 pull/push |
| 安装形态 | `~/ollama-mars`（tar.gz）或 `/opt/ollama-mars`（.run）；env.sh 设 LD_LIBRARY_PATH + OLLAMA_MODELS |
| GPU 锁 | `flock -w 7200 ~/.gpu-test.lock`（runner 内置） |
| 资源纪律 | 测毕精确 kill serve/llama-server（禁 pkill -f），ht-smi 复核释放 |

## 关键环境变量（env.sh 内容口径）

```bash
export LD_LIBRARY_PATH=<PREFIX>/lib/ollama:<PREFIX>/lib/ollama/hpcc:/opt/hpcc/lib:/opt/hpcc/ompi/lib
export OLLAMA_MODELS=<models-dir>
# serve 前：export CUDA_VISIBLE_DEVICES=<free>
```
