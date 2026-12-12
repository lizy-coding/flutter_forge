# Flutter Forge 内部包索引

内部包承载可复用能力和平台边界。活动成员以根目录 [pubspec.yaml](../pubspec.yaml) 的 `workspace` 为准；目录存在本身不代表已经接入应用。

## 领域与渲染能力

| 包与公开入口 | 负责内容 |
|---|---|
| [flutter_ioc_core](flutter_ioc_core/lib/flutter_ioc_core.dart) | 纯 Dart IoC 容器、注册生命周期与作用域解析 |
| [forge_articles](forge_articles/lib/forge_articles.dart) | 文章请求接口、合成数据适配与工作流执行 |
| [forge_scene_viewer](forge_scene_viewer/lib/forge_scene_viewer.dart) | 场景运行时、相机、选择、渲染调度与诊断；详见 [维护说明](forge_scene_viewer/README.md) |

G-code 领域解析通过独立 Git 依赖 `gcode_core` 接入，具体 ref 及 resolved ref 查应用 manifest 与 workspace 锁文件；不引用仓库外相对 path。

## 平台能力桥接

| 包与公开入口 | 负责内容 |
|---|---|
| [desktop_multi_window](desktop_multi_window/lib/desktop_multi_window.dart) | 桌面多窗口宿主桥接及窗口生命周期 |
| [file_picker_bridge](file_picker_bridge/lib/file_picker_bridge.dart) | 文件选择 API、MethodChannel 与 file_selector 适配 |
| [flutter_battery](flutter_battery/lib/flutter_battery.dart) | 电池 API、原生适配与事件生命周期 |
| [flutter_biometric](flutter_biometric/lib/flutter_biometric.dart) | 生物识别能力查询、认证结果与原生生命周期 |
| [bluetooth_system_bridge](bluetooth_system_bridge/lib/bluetooth_system_bridge.dart) | 蓝牙系统设置、音频 Profile 查询及操作生命周期 |
| [usb_network_bridge](usb_network_bridge/lib/usb_network_bridge.dart) | NCM 接口枚举、绑定接口的 TCP 与原生中继生命周期 |
| [usb_detector_bridge](usb_detector_bridge/lib/usb_detector_bridge.dart) | USB 枚举、权限控制下的描述信息与类型化结果 |
| [forge_notification_bridge](forge_notification_bridge/lib/forge_notification_bridge.dart) | 通知能力、权限、发送结果与通道契约 |

包存在不等于所有平台均可用。模块准入由注册层统一判定，范围见 [支持矩阵](../docs/module_availability/matrix.md)。新增平台能力遵循 [ADR 0019](../docs/adr/0019-platform-capability-bridge-packages.md) 的接口、能力查询、类型化 Outcome 和通道测试约定，模块功能通道放在包内维护。

## 应用基础设施

| 包与公开入口 | 负责内容 |
|---|---|
| [forge_localization](forge_localization/lib/forge_localization.dart) | 语言偏好、语言解析与变更通知 |
| [forge_app_info](forge_app_info/lib/forge_app_info.dart) | 已安装应用版本查询与类型化结果 |

## 如何修改和验证

先读目标包的 `AI_ANALYSIS.md`、README 和目录内规则，再沿公开入口定位实现。通用能力不反向依赖 App，学习模块的页面组装仍留在 App 内。

从目标成员目录执行定向测试，Flutter 包使用 `flutter test`，纯 Dart 包使用 `dart test`。改动结束回到仓库根目录执行 `bash tool/quality_gate.sh`；设备、原生通道、GPU 和窗口行为需要按 [测试说明](../docs/TESTING.md)补充对应专项证据。

新增成员或依赖时同步 workspace 和注册生成源，再执行 `bash tool/generate_harness_ai_analysis.sh`。不手改生成的包契约。
