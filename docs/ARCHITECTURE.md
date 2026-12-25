# 从一次点击读懂 Flutter Forge

[项目首页](../README.md) · [学习地图](LEARNING.md) · [开发指南](DEVELOPMENT.md) · [架构决策](adr/README.md)

以打开 `/gcode-visualizer` 为例。先沿导航找到实验，再沿数据流找到界面更新的位置。以下描述以 v1.2.18 为基线。

```mermaid
flowchart LR
  Shell[应用壳] --> Directory[目录与搜索]
  Directory --> Router[路由表]
  Registry[注册表与平台策略] --> Directory
  Registry --> Router
  Router -->|入口可用| Lab[实验页面]
  Router -->|平台不支持| Help[不可用说明]
  Lab --> Shared[共享教学组件]
  Lab --> Bridge[平台桥接包]
  Lab --> Core[领域逻辑]
```

## 1. 同一条路径为什么会打开不同页面？

1. [启动入口](../apps/flutter_forge/lib/app/app_bootstrap.dart) 获取平台快照。[应用壳](../apps/flutter_forge/lib/app/adaptive_app_shell.dart) 组织导航。窗口变窄可能改变导航布局，但不会把浏览器变成 Android 宿主。
2. [模块清单](../apps/flutter_forge/lib/module_registry/module_manifest.dart) 提供标题、路由和构建器。[路由表](../apps/flutter_forge/lib/app/router/app_route_table.dart) 对不支持的入口展示统一说明页。
3. [专题入口](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/module_entry.dart) 通过条件导入隔离浏览器与原生实现。[原生页面](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/pages/gcode_host_page.dart) 再检查绘制能力。Android 的版本与 ABI 只说明具备基本条件，GPU 是否能正常渲染还需运行验证。

## 2. 文件如何变成轨迹？

| 从哪里开始 | 追踪什么 |
| --- | --- |
| [文件桥接](../packages/file_picker_bridge/lib/src/file_picker_service.dart) | 保留选择器返回的文件对象。读取终点不能超过实际文件长度。 |
| [解析实验](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/pages/gcode_parser_page.dart) | 观察 UTF-8 解码、大小限制、取消以及错误提示。 |
| [二维播放器](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/state/gcode_player_controller.dart) | 小文件使用同一份源码驱动编辑和解析，大文件逐行读取。检查旧任务如何让位给新请求。 |
| [三维页面](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/pages/gcode_spatial_page.dart) | 跟踪指令到 XYZ 线段、播放和场景释放。领域能力来自独立的 gcode_core，通用绘制见 [forge_scene_viewer](../packages/forge_scene_viewer/)。 |

**读代码练习**　打开[播放器生命周期测试](../apps/flutter_forge/test/modules/ui/gcode_visualizer/gcode_lifecycle_test.dart)，找出“文件还在读取时用户再次解析”的用例。再比较 [Stream 回放](../apps/flutter_forge/lib/modules/async/stream_event_replay/)如何拒绝迟到事件。

## 3. 修改应该放在哪里？

- [app](../apps/flutter_forge/lib/app/) 负责启动、导航、主题与窗口编排。[module_registry](../apps/flutter_forge/lib/module_registry/) 提供目录和路由需要的统一事实。
- [modules](../apps/flutter_forge/lib/modules/) 按六类组织，每个模块拥有自己的教学交互。跨模块复用通过[共享层](../apps/flutter_forge/lib/shared/)或[工作区包](../packages/README.md)，避免模块间直接依赖。
- 平台行为差异经[平台桥接包](adr/0019-platform-capability-bridge-packages.md)接入。模块的可选能力与入口支持分别声明，详见[能力适配规则](adr/0013-capability-derived-availability-and-evidence.md)。
- 修改注册与层级时，从[声明源](../tool/generate_agent_indexes.js)和[生成器指南](../tool/agent_indexes/AGENTS.md)开始。[支持矩阵](module_availability/matrix.md)说明可用范围，真实设备效果请查对应版本的[验收记录](reports/)。

桌面端普通点击在当前窗口导航，独立窗口由用户显式触发并受宿主能力限制。查看[桌面工作台](adr/0016-shared-desktop-workbench.md)与[专注窗口决策](adr/0023-module-focus-windows.md)时，请区分目标设计、本地改动和已发布包。
