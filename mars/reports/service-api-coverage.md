# 服务 API 接口覆盖清单（service-api-coverage）— ollama-mars

> 五类覆盖之**服务 API 接口**类（ollama serve HTTP 面：原生 API + OpenAI 兼容）。
> 状态四态：支持 ✅ / 不支持 ❌（原因具体）/ 初判不支持 ⏳（不计分母）/ 转支持 ⬆️。
> 覆盖率 =（支持 + 转支持）/（支持 + 转支持 + 不支持）。

## 分母口径（头部声明）

分母 = 离线可达且本轮门禁实证/既有真机实证触及的端点（5 支持 + 2 网络门控
不支持）；离线可达但本轮未实证的端点（/api/show、/api/ps、/api/embed、/api/cp
等）列 ⏳ 不计分母。

## 覆盖率结论（2026-12-25 真机 runner 复跑）

| 状态 | 数量 | 占比 |
|---|---|---|
| 支持 ✅ | 5 | — |
| 不支持 ❌ | 2 | — |
| 初判不支持 ⏳ | 4 | — |
| **覆盖率 = 5/(5+2)** | — | **71.4%** |

## 支持（✅，5 项，runner 实证）

| 端点 | 验证结果 |
|---|---|
| `GET /api/version` | `{"version":"0.40.23"}` |
| `GET /api/tags` | 模型注册表回读（create 后含 fa-svc-test） |
| `POST /api/generate` | 生成连贯（thinking 模型 response 字段非空，num_predict=512） |
| `POST /api/chat` | 生成连贯（content="Hello" + reasoning 字段） |
| `POST /v1/chat/completions` | OpenAI 兼容（chatcmpl id + content + reasoning） |

## 不支持（❌，2 项，原因具体）

| 端点 | 原因 |
|---|---|
| `POST /api/pull` | registry 网络门控：air-gapped 主机 `registry.ollama.ai:443 i/o timeout`（网络限制非移植缺陷）；离线供模 = `ollama create` 本地 GGUF |
| `POST /api/push` | 同上（registry 网络门控） |

## 初判不支持（⏳，待深挖，不计分母）

/api/show、/api/ps、/api/embed、/api/cp——离线可达但本轮 runner 未实证
（/api/show 经 CLI `ollama show` 间接实证见 cli-coverage；其余待下轮）。

## 转支持（⬆️）

本轮无。
