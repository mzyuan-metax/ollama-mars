# PERF — ollama-mars 性能台账（2026-12-26 优化轮 #24）

> 方法：ollama serve + `/api/generate`（stream=false，num_predict=64，temp=0，n=10）
> 时延中位 + 引擎上报 eval tok/s；模型 = Qwen3.5-2B IQ4_NL GGUF（Modelfile 注册）；
> GPU0 pin。真机：Mars GPU + ollama-mars 构建二进制（引擎复用 llama.cpp-mars 产物）。
> 复现：见文末（serve + create + generate 口径）。

## 基线（2026-12-26 实测，Qwen3.5-2B IQ4_NL）

| 项 | 结果 |
|---|---|
| serve 就绪 | **2 s** |
| /api/generate 中位时延（n=10） | **508.6 ms / 64 token**（p95 6156 ms = 首请求冷载离群） |
| 引擎上报 eval tok/s（首请求） | **134.3** |
| 稳态单请求吞吐推得 | ≈ 64 / 0.5086 ≈ **126 tok/s**（含 Go 服务层开销） |

## 解读与优化结论

1. **ollama 服务层开销小**：稳态 126 tok/s vs 引擎面 llama-bench 同模型 tg128
   139.6 tok/s（llama.cpp-mars PERF 台账）——Go 服务层 + HTTP 开销 ≈ 10% 量级。
2. 首请求冷载（p95 6156 ms）= 模型加载/图捕获主导——服务化预热口径入档。
3. 引擎复用口径入档：ollama 二进制自身不含 GPU 内核——性能面 = llama.cpp-mars
   引擎面 + Go 服务层；引擎内核调优归 llama.cpp-mars 台账。
4. 并发面（OLLAMA_NUM_PARALLEL）待后续轮补。

## 复现命令

```bash
export HPCC_PATH=/opt/hpcc CUDA_VISIBLE_DEVICES=<gpu> OLLAMA_HOST=127.0.0.1:11434
ollama serve &                      # 后台
printf 'FROM <gguf>\n' > Modelfile && ollama create <model> -f Modelfile
# /api/generate stream=false num_predict=64 temp=0 n=10 计中位 + eval tok/s
```
