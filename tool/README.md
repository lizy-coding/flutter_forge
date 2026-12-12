# Flutter Forge 工具命令

以下命令均从仓库根目录执行。应用运行与应用定向测试的目录说明见 [开发指南](../docs/DEVELOPMENT.md)。先选符合任务的入口，再执行完整门禁；专项测试单独登记和报告。

## 初始化与日常验证

| 命令 | 用途 |
|---|---|
| `bash tool/check_environment.sh` | 检查工具是否存在、显示版本；可选平台 SDK 缺失仅提示 |
| `PUB_HOSTED_URL=https://pub.dev bash tool/bootstrap.sh` | 环境检查、依赖解析、启用 Git hooks 和最小静态检查 |
| `bash tool/quality_gate.sh` | 生成物无漂移、只读格式、bare analyze、workspace 与工具测试、模块测试存在性 |
| `bash tool/test_all.sh` | 运行门禁既有的 workspace 与工具测试集合 |
| `python3 tool/bootstrap_test.py` | 隔离验证开发辅助脚本的路径、环境变量及失败行为 |

自举脚本不等同于完整门禁。BoundaryLens 作为外部工具按需使用，不属于本仓库门禁。门禁及 CI 语义修改需遵循 [开发规则](../AGENTS.md)的独立授权要求。

## 契约与支持声明

| 命令或入口 | 用途 |
|---|---|
| `bash tool/generate_harness_ai_analysis.sh` | 根据注册源生成并校验机器契约 |
| `bash tool/check_generated_docs.sh` | 只读检查生成物漂移 |
| `node tool/module_availability.js list` | 只读查看模块支持声明 |
| [generate_agent_indexes.js](generate_agent_indexes.js) | 模块、路由、元数据与 Agent 文档的声明入口 |
| [agent_indexes/](agent_indexes/) | 生成、依赖与平台适配规则实现，修改前读其 [AGENTS.md](agent_indexes/AGENTS.md) |

`AI_*.md` 与 `REFACTOR_PLAN.md` 为 JSON 机器契约。`lib/...` 路径相对主 App，包路径相对 workspace；人读导航分别在根 README、docs、packages 与本索引维护。

## 自动化专项

```bash
# 查看登记项，不执行测试
python3 tool/automation.py list

# 本地基础 smoke；不会隐式追加 GPU、真实模型或外设
python3 tool/automation.py run --platform local --output /tmp/forge-smoke

# 开发辅助脚本回归，显式选择；输出目录应使用新目录
python3 tool/automation.py run --platform local --case bootstrap-tests --output /tmp/forge-bootstrap-tests
```

用例登记在 [automation_catalog.json](automation_catalog.json)，运行和交互规则见 [测试说明](../docs/TESTING.md)。设备、驱动或目标主机缺失时报告 BLOCKED；模拟平台、浏览器 Widget、真实宿主与原生观察分别解释，不把全跳过当作通过。

## 构建与发布准备

- `bash tool/build_web_release.sh`：Web Release 构建及资源检查。
- `python3 tool/privacy_policy.py`：隐私政策生成，变更步骤见 [隐私维护](../docs/privacy/README.md)。
- 渠道与分发资料见 [分发管理](../docs/distribution/README.md)；CI 只构建暂存产物，GitHub Release 通过 Agent Hub `release_hosting` 的冻结计划流程执行。

平台构建成功、当前宿主验证和正式分发是不同结果，分别记录。历史证据入口见 [文档导航](../docs/README.md)。
