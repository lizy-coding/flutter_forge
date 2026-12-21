# 参与 Flutter Forge

欢迎[报告问题](https://github.com/lizy-coding/flutter_forge/issues)、改进讲解或补充能稳定复现边界条件的小实验。提交第三方代码或素材前，请先阅读[授权说明](LICENSING.md)。

## 第一次参与

1. 从[学习地图](docs/LEARNING.md)选一个实验。记录版本、宿主、窗口宽度或设备型号、输入步骤、预期和实际结果。截图需去掉账号、密钥、设备标识和私人文件路径。
2. 如果你只想反馈体验，到这里就可以提交 Issue。修改代码时，从最新的 `dev` 建立工作分支，向 `dev` 提交 PR。稳定分支 `master` 只接受来自 `dev` 的发布 PR。
3. 阅读[开发指南](docs/DEVELOPMENT.md)、[工作区边界](docs/ARCHITECTURE.md)和目标目录的说明。使用 Agent 时先阅读 [AGENTS.md](AGENTS.md)。不要手改生成契约和索引。

## 从一个定向测试开始

使用 [.fvmrc](.fvmrc) 指定的 Flutter 和 [.nvmrc](.nvmrc) 指定的 Node.js。在仓库根目录使用 Bash 运行以下命令。

```bash
export PUB_HOSTED_URL=https://pub.dev
flutter pub get --enforce-lockfile
(cd apps/flutter_forge && flutter test test/modules/async/stream_event_replay)
```

例如，修改「搜索乱序」时，让测试覆盖 A 比 B 晚返回的情况，同时断言时间线保留 A、最终结果仍为 B。修改交互或布局时附上操作说明或截图。明确记录只在模拟环境验证过的部分。

## 新增实验前的检查

- 用一个可操作的问题作为起点，说明用户改变什么、应该观察什么。提供导出 `*Entry` Widget 的 `module_entry.dart`，复用至少一个共享教学组件，并补充模块测试。
- 在[注册源](tool/generate_agent_indexes.js)维护稳定路径与元数据，按[生成器指南](tool/agent_indexes/AGENTS.md)声明平台能力。模块间不直接依赖。状态、异步与原生调用需覆盖失败和资源释放。
- 涉及模块、路由、依赖、层级或平台声明时，更新生成源并从根目录运行 `bash tool/generate_harness_ai_analysis.sh`。检查相邻模块的声明没有意外漂移。
- 宿主集成或专项用例按[测试说明](docs/TESTING.md)接入自动化目录。新增普通单元和 Widget 测试无需单独登记。

## 提交前

```bash
git diff --check
PUB_HOSTED_URL=https://pub.dev bash tool/quality_gate.sh
```

在 PR 中写明动机、操作前后差异、验证命令、已测平台和未覆盖项。不要提交私钥、本机签名配置或安装包。发布与商店操作由维护者按[分发流程](docs/distribution/README.md)处理。

## English quick start

Pick a reproducible experiment from the [learning map](docs/LEARNING.md). Report the input, expected result, app version and host, and remove sensitive information from screenshots. Branch from and target `dev`. Run the focused test above, then the full quality gate. Describe what you actually tested. Check the [licensing notes](LICENSING.md) before contributing third-party material.
