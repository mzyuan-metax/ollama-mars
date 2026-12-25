# QUICK_START — ollama-mars

> 根目录 README「编译/验证/运行」三节只留可复制代码块；详细步骤与注意事项
> 统一在此。环境口径见 [ENV.md](ENV.md)；约束与踩坑见根目录 AGENTS.md
> 「Mars HTHPCC port notes」。

## 1. 构建（Go 二进制 + 引擎 payload）

```bash
# Go 二进制（ubuntu:22.04 容器内构建，glibc 2.35 匹配真卡机；需 GO_TARBALL）
bash mars/build-go.sh
# 引擎 payload：llama.cpp-mars 以 -DGGML_BACKEND_DL=ON 构建并组装布局
LLAMA_CPP_MARS=<llama.cpp-mars 检出> bash mars/build-payload.sh   # → <PREFIX>/lib/ollama{,/hpcc}
```

Go-only 快速迭代（复用已有 payload）：`go build . && go run . serve`。

## 2. 部署与运行（真机）

```bash
source <PREFIX>/env.sh        # LD_LIBRARY_PATH（payload + hpcc + SDK）+ OLLAMA_MODELS
<PREFIX>/bin/ollama serve     # GPU pin：serve 前 export CUDA_VISIBLE_DEVICES=<free>
# 离线供模（air-gapped 无 pull）：
printf 'FROM /path/to/model.gguf\n' > Modelfile
<PREFIX>/bin/ollama create mymodel -f Modelfile
```

多模态（mmproj）：Modelfile 两行 FROM（主 GGUF + mmproj GGUF）+ `CAPABILITY vision`。
MTP：请求 `options.draft_num_predict>0` 且**必须显式 `num_ctx`**（MTP 双倍 KV）。

## 3. 验证（功能测试闭环）

一键 runner（GPU1 + flock + serve 拉起 + 端点 + 生成 + CLI + teardown 释放 GPU）：

```bash
bash mars/tests/run_all.sh                  # 服务级 e2e（含 create 与端点/CLI）
bash mars/tests/run_all.sh --no-create      # 复用已注册模型
OLLAMA_GGUF=/path/to/model.gguf bash mars/tests/run_all.sh
```

- 步骤：env 探针 → serve（/api/version 轮询）→ create（本地 GGUF）→
  generate/chat/v1/chat/completions 生成连贯 → CLI（list/ps/show）→ teardown
  （精确 kill serve PID，ht-smi 复核释放；trap 保障失败也释放）。
- 判定：thinking 模型 content 可能为空（max_tokens 仅容思考）——连贯性以
  response/content/reasoning 任一非空判定（runner 已固化）。
- 详细端点/CLI 覆盖：[../reports/service-api-coverage.md](../reports/service-api-coverage.md)、
  [../reports/cli-coverage.md](../reports/cli-coverage.md)。
