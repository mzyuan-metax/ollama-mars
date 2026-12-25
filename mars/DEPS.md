# DEPS — 依赖清单 — ollama-mars

> 依赖单一事实源（Go 服务 + 引擎 payload 集成移植；上游 go.mod 保留原位）。

## 运行依赖

| 依赖 | 版本 | 说明 |
|---|---|---|
| Mars 版 PyTorch（引擎侧） | 2.13.0+mars3.10.2.6 | 随 llama.cpp-mars payload；Go 层不直接依赖 |
| HTHPCC SDK | ≥ 3.10.2.6 | `/opt/hpcc`：htcc/cu-bridge + hc* 运行库（payload 运行时解析） |
| llama.cpp-mars 引擎 | v1.2.0.1（b13494，GGML_BACKEND_DL=ON） | 原生 payload（`lib/ollama/` + `lib/ollama/hpcc/`）；版本配对：Ollama v0.40.23 pin b13269 为祖先 |

## 构建依赖

| 依赖 | 版本 | 说明 |
|---|---|---|
| Go | 1.26.11（tarball 注入 `GO_TARBALL`） | ubuntu:22.04 容器内构建（glibc 2.35）；CGO 必需 |
| cmake / ninja | 任意 | 仓库 CMake 编排（可选路径） |
| docker | 任意 | Go 构建容器 |

安装：无独立 Python 依赖清单（Go 服务）；引擎 payload 构建见
`mars/build-payload.sh`（指向 llama.cpp-mars 检出）；环境搭建见根目录
AGENTS.md「Build / Deployment」。
