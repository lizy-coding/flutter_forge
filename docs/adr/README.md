# Architecture Decision Records

记录不可从代码直接推导的架构决策原因。

## ADR 列表

| 编号 | 标题 | 状态 |
|------|------|------|
| 0001 | [单仓布局 (Pub Workspace)](0001-repository-layout.md) | accepted |
| 0002 | [Agent 契约生成源](0002-agent-contract-source-of-truth.md) | accepted |
| 0003 | [平台模块可用性](0003-platform-module-availability.md) | accepted；平台声明与路由注册部分被 0011 取代 |
| 0004 | 质量门禁策略 | proposed |
| 0005 | [移动端单窗口与桌面响应式导航](0005-responsive-navigation-topology.md) | accepted |
| 0006 | [PC 可维护性封板与 Android 兼容轨道](0006-pc-maintainability-baseline.md) | accepted |
| 0007 | [Web 运行能力与启动体验基线](0007-web-runtime-capability-and-startup-baseline.md) | accepted |
| 0008 | [Flutter Scene 依赖与平台证据边界](0008-flutter-scene-platform-evidence-boundary.md) | accepted；Windows 部分被 0009 取代 |
| 0009 | [Flutter Scene Windows 逻辑准入](0009-flutter-scene-windows-logical-admission.md) | accepted |
| 0010 | [Flutter Scene Android 只读准入](0010-flutter-scene-android-view-only-admission.md) | accepted |
| 0011 | [平台快照与守卫路由](0011-platform-snapshot-and-guarded-routes.md) | accepted |
| 0012 | [自适应导航外壳与分类专注窗口](0012-adaptive-navigation-shell.md) | accepted；桌面部分由 0016、Web／移动首页与搜索部分由 0018 取代 |
| 0013 | [能力推导可用性与独立验证记录](0013-capability-derived-availability-and-evidence.md) | accepted；验证维护部分被 0014 取代 |
| 0014 | [最简支持声明维护](0014-minimal-support-maintenance.md) | accepted |
| 0015 | [macOS 基础桌面外壳](0015-macos-desktop-shell.md) | superseded by 0016 |
| 0016 | [通用桌面工作台与沉浸式标题栏](0016-shared-desktop-workbench.md) | accepted；材质范围与默认外观由 0018 取代 |
| 0017 | [内部 3D 查看包与可观测绘制](0017-scene-viewer-package-and-render-observability.md) | accepted |
| 0018 | [四端交互分工与原生窗口背景材质](0018-platform-interaction-and-native-materials.md) | accepted；实施范围见生成计划，验收见专项报告 |
| 0019 | [平台能力桥接包规范](0019-platform-capability-bridge-packages.md) | accepted |
| 0020 | [NFC 学习以卡片发现与碰卡唤起为边界](0020-nfc-learning-discovery-and-launch.md) | accepted；实现与真机验收待执行 |
| 0021 | [Windows 系统标准边框与内容区工具栏](0021-windows-standard-system-frame.md) | accepted；Windows 构建与真机验收待执行 |
| 0022 | [官方本地化基础与框架目录双语](0022-module-interface-localization.md) | accepted；范围为框架／目录双语，收尾与验收进行中 |
| 0023 | [以模块为桌面专注窗口的导航根](0023-module-focus-windows.md) | accepted；模块窗口已接入工作树，宿主验收待执行 |

## 状态定义

- `proposed` — 提议阶段，待讨论
- `accepted` — 已接受，当前生效
- `superseded` — 被后续 ADR 取代
- `deprecated` — 已废弃
