# 命令行参数覆盖清单（cli-coverage）— ollama-mars

> 五类覆盖之**命令行参数**类（`ollama` CLI 子命令面，`cmd/cmd.go` 17 子命令）。
> 状态四态：支持 ✅ / 不支持 ❌（原因具体）/ 初判不支持 ⏳（不计分母）/ 转支持 ⬆️。

## 覆盖率结论（2026-12-25 真机 runner + 既有真机实证）

| 状态 | 数量 | 占比 |
|---|---|---|
| 支持 ✅ | 7 | — |
| 不支持 ❌ | 6 | — |
| 初判不支持 ⏳ | 4 | — |
| **覆盖率 = 7/(7+6)** | — | **53.8%** |

## 支持（✅，7 项）

| 子命令 | 验证方式 |
|---|---|
| `serve` | runner 拉起 + /api/version 轮询（GPU1 pin 生效） |
| `create` | runner 本地 GGUF Modelfile 建库（air-gapped 供模主路径） |
| `rm` | runner 清理模型存储副本 |
| `list` | runner CLI 步（模型在表） |
| `ps` | runner CLI 步 |
| `show` | runner CLI 步 + 12-21 mmproj Projector 层实证 |
| `gpu-discover` | 12-21 真机实证（2 Mars GPU 枚举，library HPCC） |

## 不支持（❌，6 项，原因具体）

| 子命令 | 原因 |
|---|---|
| `pull` / `push` | registry 网络门控（air-gapped；离线供模 = create） |
| `login` / `logout` / `signin` / `signout` | ollama.com 账号网络门控（air-gapped 不适用） |

## 初判不支持（⏳，待深挖，不计分母）

`run` / `stop` / `cp` / `runner`——离线可达但本轮未实证（run/stop 与 serve 内
调度路径等价；runner 子命令为内部调试入口）。

## 转支持（⬆️）

本轮无。
