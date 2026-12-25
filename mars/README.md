# mars/ 目录说明 — ollama-mars

移植新增文件总目录（上游源码树结构不动，只增不改）。维护本目录所依赖的技能：
`mars-hpcc-github`（目录/测试/发布规范）、`mars-hpcc-llamacpp`（引擎 payload 来源）、
`mars-hpcc-offline-build`（离线真机构建运行方法论）。（技能仅名字，不随仓推送。）

| 路径 | 用途 |
|---|---|
| `README.md` | 本文件（目录总说明） |
| `QUICK_START.md` | 详细构建/部署/验证/运行步骤（根 README 三节只留代码块） |
| `ENV.md` | 真机环境快照（无 IP/凭据） |
| `DEPS.md` | 依赖单一事实源 |
| `build-go.sh` / `build-payload.sh` / `pack.sh` | Go 二进制构建（ubuntu:22.04 容器）/ 引擎 payload 组装 / .run 自安装包 |
| `reports/` | 五类覆盖清单（service-api-coverage / cli-coverage，四态口径） |
| `tests/` | 功能测试代码（runner：`run_all.sh` 服务级 e2e） |

与仓库根目录的分工：根 `README.md` / `README_CN.md` = 对外门面（十节）；
根 `AGENTS.md` = 约束/踩坑/验证数据全载体（port notes 节）；
本目录 = 可复现测试 + 覆盖率清单 + 构建/打包脚本。
