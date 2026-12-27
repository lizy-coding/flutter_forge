# Flutter Forge

[简体中文](README.md) · **English**

![Flutter Forge — an interactive lab for Flutter developers](artwork/showcase/banner-en.png)

**[Open the dev preview](https://lizy-coding.github.io/flutter_forge/) · [Download a release](https://github.com/lizy-coding/flutter_forge/releases/latest) · [Learning map](docs/LEARNING.md) · [Source](apps/flutter_forge/lib/modules/) · [Contribute](CONTRIBUTING.md)**

Change a layout constraint, replay an asynchronous race, or trace a toolpath from three lines of G-code. Flutter Forge brings these experiments together in one app, with the Dart implementation alongside each lesson.

Navigation and search support English and Chinese. The experiments are in Chinese. The walkthroughs below include the labels you need.

## Why did an old search replace the latest result?

[Open Stream replay](https://lizy-coding.github.io/flutter_forge/#/stream-event-replay). Keep **搜索乱序** selected and click **下一事件** (next event) four times. Request A starts first, then B. B finishes first. Which result survives when A finally arrives?

[![From search to a four-step replay of out-of-order responses](artwork/showcase/stream.gif)](https://lizy-coding.github.io/flutter_forge/#/stream-event-replay)

Updating on every arrival leaves A on screen. Checking the request revision keeps B. Switch to **断线重连** (reconnect) to see what happens when an old connection delivers a late message.

[Final state](artwork/showcase/stream-result.png) · [Event fixtures](apps/flutter_forge/lib/modules/async/stream_event_replay/replay_scenario.dart) · [Implementation](apps/flutter_forge/lib/modules/async/stream_event_replay/)

## Pick another question

| [What survives a parent rebuild?](https://lizy-coding.github.io/flutter_forge/#/tree-state) | [Why did Flutter ignore my width?](https://lizy-coding.github.io/flutter_forge/#/genui-workbench) |
| --- | --- |
| ![Parent rebuilds with two counters](artwork/showcase/rebuild.gif) | ![A replayed GenUI experiment under loose and tight constraints](artwork/showcase/genui.gif) |
| Open **基础 Widget 重建** and press **触发重建**. Compare the count passed by the parent with the state held by the child. [Result](artwork/showcase/rebuild-result.png) · [Code](apps/flutter_forge/lib/modules/basic/tree_state/) | Select the first suggested question, then **紧约束** (tight constraints). A child requesting 120 dp now measures 240 dp. [Result](artwork/showcase/genui-result.png) · [Code](apps/flutter_forge/lib/modules/ui/genui_workbench/) |
| **[Who picks the final size?](https://lizy-coding.github.io/flutter_forge/#/constraint-layout)** | **[How long is this path?](https://lizy-coding.github.io/flutter_forge/#/gcode-visualizer)** |
| ![A blue child fills its red parent as constraints tighten](artwork/showcase/layout.gif) | ![The parser reports two segments and flags an unsupported arc](artwork/showcase/parser.gif) |
| Drag the third slider. Toggle **松约束** (loose) and **紧约束** (tight) and compare the blue child with the red outline. [Result](artwork/showcase/layout-result.png) · [Code](apps/flutter_forge/lib/modules/basic/constraint_layout/) | Paste the example below and press **解析** (parse). Append <code>G2 X4</code> and parse again to find where interpretation stops. [Result](artwork/showcase/parser-result.png) · [Code](apps/flutter_forge/lib/modules/ui/gcode_visualizer/) |

The GenUI workbench currently focuses on layout constraints. The demo replays fixed messages and measures a real Flutter layout. It works without a model key. Connecting a model service is optional.

## Three instructions, two segments, seven millimetres

```gcode
G1 X3 Y4
G91
G1 Z2
```

Starting at the origin, the first move travels 5 mm in the XY plane. The second line switches to relative coordinates. The third adds 2 mm along Z. Where does that last move appear in an XY projection?

![Different samples in the macOS comparison, Web parser and Android viewer](artwork/showcase/platforms.png)

The [Web parser](https://lizy-coding.github.io/flutter_forge/#/gcode-visualizer) accepts pasted text or UTF-8 files up to 1 MiB. On macOS and compatible Android devices you can also play back XY and XYZ paths. The spatial experiment interprets a subset of linear moves and stops at unsupported instructions. It cannot establish whether a job is safe to run on a machine.

[See the camera views](artwork/showcase/spatial.gif) · [Scope and implementation](apps/flutter_forge/lib/modules/ui/gcode_visualizer/README.md)

## Downloads

[v1.2.18](https://github.com/lizy-coding/flutter_forge/releases/tag/v1.2.18) includes **36 modules in six categories**. The table and downloadable packages correspond to that fixed release. Entry counts reflect its [declared entry support](https://github.com/lizy-coding/flutter_forge/blob/v1.2.18/docs/module_availability/matrix.md); individual features depend on hardware and permissions. The hosted lab is a development preview updated from `dev` and may include new experiments ahead of the next release.

| Platform | Release entries | Get it | Notes |
| --- | ---: | --- | --- |
| Web | 25 | [Online dev preview](https://lizy-coding.github.io/flutter_forge/) · [v1.2.18 ZIP](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-web.zip) | G-code parsing only. Serve the extracted files over HTTP. |
| macOS | 35 | [Apple silicon DMG](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-macos-arm64.dmg) | Unsigned and unnotarized. Includes raster and side-by-side path experiments. |
| Windows | 32 | [x64 EXE](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-windows-x64.exe) | Unsigned. G-code parsing only. |
| Android | 33 | [ARM64 test APK](https://github.com/lizy-coding/flutter_forge/releases/download/v1.2.18/FlutterForge-1.2.18-android-arm64-v8a-debug.apk) | Debug build signed with a debug certificate. Cannot replace a store-signed installation in place. |

Android path rendering requires Android 10 or later, ARM64, Impeller and working Flutter GPU support. There is no iOS app target yet.

## Run locally

Use Flutter 3.50.0 with Dart 3.14.0 and Node.js 24. From the repository root in a POSIX shell, run the following commands.

```bash
PUB_HOSTED_URL=https://pub.dev flutter pub get --enforce-lockfile
cd apps/flutter_forge
flutter run -d chrome
```

[Follow a module through the app](docs/ARCHITECTURE.md) · [Workspace packages](packages/README.md) · [Setup](docs/DEVELOPMENT.md) · [Testing](docs/TESTING.md) · [Architecture decisions](docs/adr/README.md)

[Documentation](docs/README.md) · [Roadmap](ROADMAP.md) · [Changelog](CHANGELOG.md) · [Licensing](LICENSING.md)

Maintained by [Lizy](https://github.com/lizy-coding) · [Juejin](https://juejin.cn/user/2085122730895063/posts) · [Yuque](https://www.yuque.com/diligent_coding/flutter)
