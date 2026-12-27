# Flutter Forge

**简体中文** · [English](README.en.md)

![Flutter Forge · 让技术原理看得见，让工程实践可交互](artwork/showcase/banner.png)

**[在线体验（开发预览）](https://lizy-coding.github.io/flutter_forge/)　·　[下载应用（发行版）](https://github.com/lizy-coding/flutter_forge/releases/latest)　·　[学习地图](docs/LEARNING.md)　·　[阅读源码](apps/flutter_forge/lib/modules/)　·　[参与贡献](CONTRIBUTING.md)**

Flutter Forge 是一个交互式 Flutter 工程实验室。你可以拖动布局约束、单步回放异步事件，或把几行 G-code 变成一条空间轨迹。每个实验都能找到对应的 Dart 实现。

## 为什么旧搜索结果会覆盖新结果？

[打开 Stream 事件回放](https://lizy-coding.github.io/flutter_forge/#/stream-event-replay)，保留「搜索乱序」，点四次「下一事件」。先发出 A，再发出 B，但 B 先返回。最后一步，哪一侧还显示 B？

[![从搜索 Stream 到逐步回放，最后两种策略分别显示 A 和 B](artwork/showcase/stream.gif)](https://lizy-coding.github.io/flutter_forge/#/stream-event-replay)

按到达顺序写入，迟到的 A 会覆盖 B。校验请求修订号后，界面会保留 B。切换到「断线重连」，试着用同一条规则解释旧连接传来的消息。

[查看最终状态](artwork/showcase/stream-result.png) · [查看事件序列](apps/flutter_forge/lib/modules/async/stream_event_replay/replay_scenario.dart) · [阅读实现](apps/flutter_forge/lib/modules/async/stream_event_replay/)

## 选一个问题继续

| [父组件重建，子组件的状态还在吗？](https://lizy-coding.github.io/flutter_forge/#/tree-state) | [为什么设置的宽度没有生效？](https://lizy-coding.github.io/flutter_forge/#/genui-workbench) |
| --- | --- |
| ![三棵树实验，触发父组件重建并比较计数](artwork/showcase/rebuild.gif) | ![GenUI 固定消息回放，切换松紧约束观察实际宽度](artwork/showcase/genui.gif) |
| 打开「基础 Widget 重建」，连续触发重建。比较父组件传入的计数和子组件持有的状态。[结果图](artwork/showcase/rebuild-result.png) · [源码](apps/flutter_forge/lib/modules/basic/tree_state/) | 点击预设问题，把松约束换成紧约束，看期望宽度 120 dp 如何变成实际宽度 240 dp。[结果图](artwork/showcase/genui-result.png) · [源码](apps/flutter_forge/lib/modules/ui/genui_workbench/) |
| **[尺寸由谁决定？](https://lizy-coding.github.io/flutter_forge/#/constraint-layout)** | **[如何从指令算出路径长度？](https://lizy-coding.github.io/flutter_forge/#/gcode-visualizer)** |
| ![拖动宽度并切换紧约束，蓝色子组件填满父容器](artwork/showcase/layout.gif) | ![解析三行指令后追加 G2，查看出错行](artwork/showcase/parser.gif) |
| 拖动子组件期望宽度，再切换约束。对照红色父容器、蓝色子组件和实际尺寸。[结果图](artwork/showcase/layout-result.png) · [源码](apps/flutter_forge/lib/modules/basic/constraint_layout/) | 粘贴下方三行，先预测路程，再追加一行 <code>G2 X4</code>，观察解析器停在哪里。[结果图](artwork/showcase/parser-result.png) · [源码](apps/flutter_forge/lib/modules/ui/gcode_visualizer/) |

GenUI 工作区目前聚焦布局约束。上图使用固定消息回放，尺寸来自 Flutter 的实际布局。无需模型密钥即可复现。连接模型服务是可选操作。

## 从三行 G-code 到三维轨迹

```gcode
G1 X3 Y4
G91
G1 Z2
```

从原点出发，第一段在 XY 平面走 5 mm。第二行切换到相对坐标，第三行沿 Z 轴再走 2 mm。解析器显示 **2 段，共 7 mm**。如果只看 XY 投影，最后 2 mm 会落在哪里？

![macOS 对照二维和三维，Web 解析指令，Android 查看轨迹](artwork/showcase/platforms.png)

[Web 解析实验](https://lizy-coding.github.io/flutter_forge/#/gcode-visualizer)支持粘贴或导入不超过 1 MiB 的 UTF-8 文件。macOS 和兼容的 Android 设备还能播放二维刀路及三维轨迹。空间实验只解释支持的直线指令子集，遇到不支持的指令会停止。图中各端使用不同示例，轨迹预览不能用于判断设备加工安全。

[观看三维视角切换](artwork/showcase/spatial.gif) · [实验范围与实现](apps/flutter_forge/lib/modules/ui/gcode_visualizer/README.md)

## 下载与平台差异

[v1.2.18](https://github.com/lizy-coding/flutter_forge/releases/tag/v1.2.18) 收录 **6 个方向、36 个模块**。下表与下载包均对应该固定发行版，入口数按该版本的[支持声明](https://github.com/lizy-coding/flutter_forge/blob/v1.2.18/docs/module_availability/matrix.md)统计，实际功能还取决于设备与权限。在线体验随 `dev` 分支更新，是开发预览，可能包含尚未进入下一发行版的新实验。

| 平台 | 发行版入口数 | 获取方式 | 使用前了解 |
| --- | ---: | --- | --- |
| Web | 25 | [在线开发预览](https://lizy-coding.github.io/flutter_forge/) · [v1.2.18 静态包](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-web.zip) | G-code 仅解析，静态包需用 HTTP 服务托管 |
| macOS | 35 | [Apple 芯片 DMG](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-macos-arm64.dmg) | 未签名、未公证，提供曝光光栅与同源轨迹对比 |
| Windows | 32 | [x64 EXE](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-windows-x64.exe) | 未签名，G-code 仅解析 |
| Android | 33 | [ARM64 测试 APK](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-android-arm64-v8a-debug.apk) | debug 构建与 debug 签名，无法直接覆盖正式签名的商店版 |

Android 轨迹绘制需要 Android 10 及以上、ARM64、Impeller 和可用的 Flutter GPU。iOS 暂无应用宿主。导航和目录提供中英文，实验内容以中文呈现。

## 从实验走到实现

- **学习 Flutter**　[按问题挑选实验](docs/LEARNING.md)，从约束、三棵树和事件循环开始。
- **研究工程实现**　[跟踪一个模块从路由到平台的调用链](docs/ARCHITECTURE.md)，查看[工作区包](packages/README.md)和[架构决策](docs/adr/README.md)。
- **在本地运行**　使用 Flutter 3.50.0（Dart 3.14.0）和 Node.js 24。在仓库根目录执行以下命令，原生平台配置见[开发指南](docs/DEVELOPMENT.md)。

```bash
PUB_HOSTED_URL=https://pub.dev flutter pub get --enforce-lockfile
cd apps/flutter_forge
flutter run -d chrome
```

[文档导航](docs/README.md) · [测试](docs/TESTING.md) · [路线图](ROADMAP.md) · [更新记录](CHANGELOG.md) · [授权说明](LICENSING.md)

由 [Lizy](https://github.com/lizy-coding) 维护 · [掘金](https://juejin.cn/user/2085122730895063/posts) · [语雀](https://www.yuque.com/diligent_coding/flutter)
