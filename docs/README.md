# Flutter Forge 文档导航

从这里选择阅读入口。日常开发使用指南和生成索引，架构原因查 ADR；计划与专项记录分别说明目标和已有证据。

## 从任务出发

| 任务 | 阅读顺序 |
|---|---|
| 按问题找实验 | [学习地图](LEARNING.md) → [从一次点击读懂架构](ARCHITECTURE.md) |
| 了解版本和参与方式 | [更新记录](../CHANGELOG.md) → [路线图](../ROADMAP.md) → [贡献指南](../CONTRIBUTING.md) → [授权说明](../LICENSING.md) |
| 第一次运行 | [项目介绍](../README.md) → [开发指南](DEVELOPMENT.md) → [工具命令](../tool/README.md) |
| 找模块或修改教学内容 | [模块索引](../apps/flutter_forge/lib/AI_MODULE_INDEX.md) → 目标模块最近的 `AI_ANALYSIS.md` → 源码与测试 |
| 修改应用壳或平台能力 | [架构上下文](../CONTEXT.md) → [ADR 索引](adr/README.md) → [包职责](../packages/README.md) |
| 选择回归与宿主验证 | [测试说明](TESTING.md) → [自动化目录](../tool/automation_catalog.json) → [验收规则](QUALITY_ACCEPTANCE.md) |
| 隐私与分发维护 | [隐私维护](privacy/README.md) → [分发管理](distribution/README.md) → [生成总览](distribution/OVERVIEW.md) |
| Agent 接手 | [开发规则](../AGENTS.md) → [项目契约](../AI_PROJECT_CONTEXT.md) → [生成计划](../REFACTOR_PLAN.md) → 目标目录契约 |

## 当前声明与架构决策

- [模块支持矩阵](module_availability/matrix.md)：由注册源生成入口支持、功能差异与限制依据；不聚合测试或发布验收状态。
- [架构决策索引](adr/README.md)：查决策原因、替代关系和迁移目标。`accepted` 表示决策生效，实施及宿主验收仍看具体记录。
- [内部包索引](../packages/README.md)：查可复用能力、公开入口及职责边界。
- [生成器规则](../tool/agent_indexes/AGENTS.md)：查生成源与机器契约的维护方式。JSON 形式的 `AI_*.md` 和 `REFACTOR_PLAN.md` 不手改。

## 专题与演进计划

| 专题 | 入口 |
|---|---|
| G-code 2D、3D 与方案对照 | [模块维护说明](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/README.md)、[历史演进计划](GCODE_VISUALIZER_EVOLUTION_PLAN.md) |
| 3D 场景与渲染包 | [forge_scene_viewer](../packages/forge_scene_viewer/README.md)、[阶段计划](scene_viewer_p0_20261017.md) |
| GenUI 学习与工作台 | [工程学习计划](GENUI_ENGINEERING_LEARNING_PLAN.md)、[工作台计划](GENUI_WORKBENCH_PLAN.md) |
| 工作流与网络诊断 | [工作流基础](WORKFLOW_ECOSYSTEM_FOUNDATION.md)、[网络诊断设计](NETWORK_DIAGNOSTICS_DESIGN.md) |
| 本地化与平台演进 | [本地化计划](LOCALIZATION_PLAN.md)、[平台差异计划](PLATFORM_DIFFERENCES_PHASE1.md)、[自动化计划](PLATFORM_AUTOMATION_TEST_PLAN.md) |
| NFC 学习 | [发现与唤起计划](NFC_LEARNING_PLAN.md)、[ADR 0020](adr/0020-nfc-learning-discovery-and-launch.md) |

这些专题文档保留设计与阶段范围；目标或待办不能当作已经实现或通过验收。

## 证据与历史资料

| 位置 | 如何使用 |
|---|---|
| [reports/](reports/) | 专项结论与问题闭环，按报告中的源码、日期、主机与执行范围解释 |
| [evidence/](evidence/) | 原始日志、截图、数据等，与对应报告一起阅读 |
| [screenshots/](screenshots/) | 截图资料，画面只说明对应页面与环境 |
| [releases/](releases/) | 按版本查发布相关资料 |
| [macos_acceptance/](../macos_acceptance/)、[windows_acceptance/](../windows_acceptance/) | 保留原路径的历史验收材料，不代表当前工作树或其他主机通过 |

[验收规则](QUALITY_ACCEPTANCE.md)中带日期的发布基线同样按当时范围解释。运行结果不写回日常模块支持矩阵；当前源码、构建产物、真实宿主和发布版本分别核对。
