# 从一个问题开始学习 Flutter

[项目首页](../README.md) · [English overview](../README.en.md) · [平台支持](module_availability/matrix.md)

先预测结果，操作一次，只改一个条件，再打开源码找出决定结果的那一行。下表按已发布的 v1.2.18 编排；在线版或开发源码可能包含更新的模块。带「运行」的入口可打开 Web 实验，带「阅读说明」的入口只提供说明，其他模块列出可用宿主。设备、权限和外部服务可能另有要求。英文导航下的实验正文仍为中文。

## 三条短路线

- **第一次写 Flutter**　先做约束与声明式布局，再看三棵树，最后试事件循环。目标是说清父组件传了什么、哪份状态保留下来、回调何时运行。
- **排查异步故障**　从 Stream 订阅到迟到事件，再看 BLE 重连。先用固定数据复现旧消息覆盖新状态，再到有设备的环境验证。
- **从像素到轨迹**　从绘制入门到 Shader，再做 G-code 解析。能用浏览器完成前三步，再到 macOS 或兼容 Android 观察二维投影与三维路径的区别。

## 基础机制

| 实验与源码 | 试着回答 | 体验入口 |
| --- | --- | --- |
| [图形绘制背景：认识 GPU、纹理与 Shader](../apps/flutter_forge/lib/modules/basic/graphics_background/) | 一张图片从纹理到屏幕要经过哪些步骤？ | [运行](https://lizy-coding.github.io/flutter_forge/#/graphics-background) |
| [绘制入门：从画形状到算颜色](../apps/flutter_forge/lib/modules/basic/pixel_shader_intro/) | 能否只用一个位置比例把画面左半边涂蓝？ | [运行](https://lizy-coding.github.io/flutter_forge/#/pixel-shader-intro) |
| [约束与声明式布局](../apps/flutter_forge/lib/modules/basic/constraint_layout/) | 子组件要 120 dp，父组件却要求 240 dp，谁决定最终尺寸？ | [运行](https://lizy-coding.github.io/flutter_forge/#/constraint-layout) |
| [三棵树与生命周期](../apps/flutter_forge/lib/modules/basic/tree_state/) | 父组件重建时，哪一份计数会保留？ | [运行](https://lizy-coding.github.io/flutter_forge/#/tree-state) |
| [事件循环与微任务](../apps/flutter_forge/lib/modules/basic/microtask/) | 先写进代码的任务一定先运行吗？ | [运行](https://lizy-coding.github.io/flutter_forge/#/microtask) |
| [防抖与节流](../apps/flutter_forge/lib/modules/basic/debounce_throttle/) | 连续输入时，防抖和节流分别放行哪几次调用？ | [运行](https://lizy-coding.github.io/flutter_forge/#/debounce-throttle) |

## 异步并发

| 实验与源码 | 试着回答 | 体验入口 |
| --- | --- | --- |
| [Stream 订阅机制](../apps/flutter_forge/lib/modules/async/stream_subscription/) | 同一条流能否容纳第二个订阅者？ | [运行](https://lizy-coding.github.io/flutter_forge/#/stream-subscription) |
| [Stream 进阶：异步状态与迟到事件](../apps/flutter_forge/lib/modules/async/stream_event_replay/) | 搜索 A 比 B 晚返回，画面该显示谁？ | [运行](https://lizy-coding.github.io/flutter_forge/#/stream-event-replay) |
| [Isolate 并发对比](../apps/flutter_forge/lib/modules/async/isolate_basic/) | 把相同计算移到 Isolate 后，动画是否更流畅？ | Android、macOS、Windows |
| [多任务 Isolate 管理器](../apps/flutter_forge/lib/modules/async/isolate_task_manager/) | 多个任务同时上报进度，怎样分清归属？ | Android、macOS、Windows |

## 架构与状态

| 实验与源码 | 试着回答 | 体验入口 |
| --- | --- | --- |
| [状态管理演进](../apps/flutter_forge/lib/modules/state/status_management/) | 切换 setState、Provider、Riverpod 和 Bloc，状态由谁持有？ | [运行](https://lizy-coding.github.io/flutter_forge/#/status-management) |
| [Flutter IoC 容器](../apps/flutter_forge/lib/modules/state/flutter_ioc/) | 两次获取服务，在什么作用域下会得到同一实例？ | [运行](https://lizy-coding.github.io/flutter_forge/#/flutter-ioc) |
| [本地持久化](../apps/flutter_forge/lib/modules/state/local_persistence/) | 重开应用前后，哪些设置能恢复？ | [运行](https://lizy-coding.github.io/flutter_forge/#/local-persistence) |

## UI 与动效

| 实验与源码 | 试着回答 | 体验入口 |
| --- | --- | --- |
| [G-code 轨迹实验专题](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/) | 沿 Z 轴移动，为什么俯视图中看不出距离？ | [运行](https://lizy-coding.github.io/flutter_forge/#/gcode-visualizer) |
| [智能吸附线画板](../apps/flutter_forge/lib/modules/ui/adsorption_line/) | 怎样判断拖动的图形该吸附到哪条线？ | [运行](https://lizy-coding.github.io/flutter_forge/#/adsorption-line) |
| [下载飞入动效](../apps/flutter_forge/lib/modules/ui/download_animation/) | 同一段飞入动画，用 Overlay 和 CustomPaint 有何差异？ | [运行](https://lizy-coding.github.io/flutter_forge/#/download-animation) |
| [字体选择器](../apps/flutter_forge/lib/modules/ui/font_picker/) | Web 和桌面为什么可能使用不同字体？在原生宿主切换字体族、字重，观察预览和换行。 | [阅读说明](https://lizy-coding.github.io/flutter_forge/#/font-picker)（Web 无预览或导入）；Android、macOS、Windows 提供预览与本地字体导入 |
| [生成式实验工作区](../apps/flutter_forge/lib/modules/ui/genui_workbench/) | 切换紧约束后，期望值和 Flutter 实测值相差多少？ | [运行](https://lizy-coding.github.io/flutter_forge/#/genui-workbench) |
| [跨项目工作流实验室](../apps/flutter_forge/lib/modules/ui/workflow_workbench/) | 工作流由谁保存，操作结果在何处呈现？ | [运行](https://lizy-coding.github.io/flutter_forge/#/workflow-workbench) |
| [Shader 像素绘制与交互动效](../apps/flutter_forge/lib/modules/ui/shader_playground/) | 把位置映射成颜色，怎样让渐变动起来？ | [运行](https://lizy-coding.github.io/flutter_forge/#/shader-playground) |
| [教学型 3D 查看器](../apps/flutter_forge/lib/modules/ui/flutter_scene_3d/) | 在桌面切换相机视角，观察选中部件和焦点如何变化。 | Android 仅查看；macOS、Windows 提供场景交互 |

## 弹窗与列表

| 实验与源码 | 试着回答 | 体验入口 |
| --- | --- | --- |
| [弹窗合集](../apps/flutter_forge/lib/modules/popup_table/popup_widgets/) | 菜单、对话框和底部抽屉分别如何关闭？ | [运行](https://lizy-coding.github.io/flutter_forge/#/popup-widgets) |
| [弹窗与列表交互](../apps/flutter_forge/lib/modules/popup_table/popup_list_interaction/) | 浮层与可滚动列表同时出现时，手势交给谁？ | [运行](https://lizy-coding.github.io/flutter_forge/#/popup-list-interaction) |
| [二维滚动表格](../apps/flutter_forge/lib/modules/popup_table/scroll_table/) | 横向和纵向滚动时，哪些表头保持不动？ | [运行](https://lizy-coding.github.io/flutter_forge/#/scroll-table) |
| [Overlay 跟随方案对照组](../apps/flutter_forge/lib/modules/popup_table/overlay_follow_compare/) | 目标滚动时，合成层跟随和手动重建有何不同？ | [运行](https://lizy-coding.github.io/flutter_forge/#/overlay-compare) |

## 网络与平台

| 实验与源码 | 试着回答 | 体验入口 |
| --- | --- | --- |
| [Dio 拦截器链路](../apps/flutter_forge/lib/modules/platform/dio_interceptor/) | 请求失败后，拦截器如何记录错误和重试？ | [运行](https://lizy-coding.github.io/flutter_forge/#/dio-interceptor) |
| [USB 网络连接基础](../apps/flutter_forge/lib/modules/platform/usb_network/) | 怎样区分网卡选择和 TCP 连接？ | macOS、Windows |
| [网络诊断：从现象到检测证据](../apps/flutter_forge/lib/modules/platform/network_diagnostics/) | DNS、TCP、HTTP 三步分别能说明什么？ | macOS、Windows |
| [USB 设备检测](../apps/flutter_forge/lib/modules/platform/usb_detector/) | 设备枚举和访问授权有何区别？当前仅供读源码。 | 暂未开放 |
| [电池状态与事件监听](../apps/flutter_forge/lib/modules/platform/battery_monitor/) | 系统事件和定时采样的电量记录有何不同？ | Android、macOS |
| [BLE 连接生命周期](../apps/flutter_forge/lib/modules/platform/bluetooth_ble/) | 扫描、连接、发现服务和订阅分别处于哪个阶段？ | Android、macOS、Windows |
| [文件选择器](../apps/flutter_forge/lib/modules/platform/file_picker/) | 取消文件选择时，上一次结果发生了什么变化？ | [运行](https://lizy-coding.github.io/flutter_forge/#/file-picker) |
| [视频播放与控制](../apps/flutter_forge/lib/modules/platform/online_video_player/) | 暂停、拖动进度和恢复播放时，播放器状态如何变化？ | [运行](https://lizy-coding.github.io/flutter_forge/#/online-video-player) |
| [生物特征与本地认证](../apps/flutter_forge/lib/modules/platform/biometric_auth/) | 设备不支持、取消认证与认证失败分别返回什么？ | Android、macOS |
| [系统通知与授权状态](../apps/flutter_forge/lib/modules/platform/system_notification/) | 发起通知请求是否意味着用户收到了通知？ | Android、macOS |
| [网页容器与跨平台导航](../apps/flutter_forge/lib/modules/platform/webview/) | 网页返回与应用返回如何协调？ | Android、macOS、Windows |

## 实验前提

- GenUI 默认采用固定消息回放。跨项目工作流需要额外服务，详见[工作流基础](WORKFLOW_ECOSYSTEM_FOUNDATION.md)。不要向模型服务提交密钥或私有业务数据。
- [G-code 专题](../apps/flutter_forge/lib/modules/ui/gcode_visualizer/README.md)在 Web 与 Windows 提供解析，macOS 另有光栅与同源对照实验。3D 查看器与 G-code 三维轨迹是两个独立入口。
- 涉及网络、设备或系统授权的实验只在自己的测试环境中操作。观察权限拒绝、断开与取消也是实验的一部分。
