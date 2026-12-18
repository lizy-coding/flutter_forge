# G-code 轨迹实验专题

专题稳定路由为 `/gcode-visualizer`，入口 Widget 为 `GcodeVisualizerEntry`。目录与框架标题支持双语，内部实验按 ADR 0022 使用中文。当前支持范围由 module_registry 和生成契约决定，页面不自行扩大平台支持。

## 平台与实验入口

Web 和 Windows 直接进入解析实验。Android 10+ ARM64 可进入二维刀路和三维空间，设备信息不足或版本过低时仍可解析。macOS 开放全部实验。绘制还依赖 Impeller 和 Flutter GPU 实际初始化。iOS 未开放。

手动验收时，在浏览器和 Windows 读取 UTF-8 样例，粘贴 G1 X3 Y4、G91、G1 Z2 三行，核对两段共 7 mm。追加 G2 时应指向第 4 行。Android 竖屏分别进入二维和三维，检查播放、拖动进度、切换视角、返回与再次进入。

|入口|学习与比较对象|实现|
|---|---|---|
|解析实验|有界导入、XYZ 直线、源行终点与错误诊断|pages/gcode_parser_page.dart|
|二维刀路|既有二维核心的解析、XY轨迹、指令列表与播放|pages/gcode_visualizer_page.dart|
|曝光光栅|合成曝光字节、纹理、逐行进度与扫描起点|pages/gcode_raster_page.dart|
|三维空间|XYZ直线子集、纯Z、三视图、相机及源行定位|pages/gcode_spatial_page.dart|
|同源横向对比|共同XYZ模型的XY投影与空间显示，以及独立的解析差异|pages/gcode_comparison_page.dart|

首页只负责实验选择，不承载播放任务。返回专题首页会清理对应页面的控制器和场景。

## 横向对比的两个维度

1. **渲染对比**：一次XYZ解析，SpatialProjection把同一模型映射为XY。两个视图共享空间路程进度，纯Z段保持在序列中，因此XY刀头在升降期间停留原位。视图变化不触发重新解析，播放不更换投影列表。
2. **解析对比**：相同输入另交旧二维解析器，展示实际指令/错误/XY段数；XYZ解析展示完整或可信前缀状态。这组结果不作为渲染区的数据源。旧解析器即使无错误，也可能接收并忽略Z参数，界面会明确提示。

选择器提供XY兼容、XYZ升降斜线、多模态继承三组样例，维护在 domain/gcode_comparison.dart。用户修改文本后点击“解析并对比”应用输入。对比沿XYZ实验的输入上限，不把超限未执行显示为成功。

## 数据与渲染边界

- 旧二维链路继续调用 gcode_core v0.4.0 的正式Git依赖。
- XYZ实验语义由 gcode_core/gcode_spatial.dart 提供，domain/spatial_program.dart 保留教学样例，输入单位归一化为毫米，F仅记录元数据，不提供设备加工估时。
- 曝光入口通过 gcode_core 的 ExposureBitmap/GcodeCanvas.bitmap 展示合成96×64样本；它不是厂商位图G-code解析器，也不是材料去除仿真。
- widgets/spatial_scene_view.dart 由独立三维页和对比页共用，处理视口初始化、模型替换、进度监听与销毁。
- packages/forge_scene_viewer只处理通用几何、相机和GPU场景，不解释G-code。厂商计时语义不隐式决定通用实验行为。

## 验证与维护

从 apps/flutter_forge 目录执行：

```sh
flutter test --no-pub test/modules/ui/gcode_visualizer
flutter test --no-pub --platform chrome test/modules/ui/gcode_visualizer/gcode_parser_test.dart test/shared/web_compatibility_test.dart
flutter drive --no-pub --no-dds -d <android-id> --target integration_test/gcode_refresh_test.dart --driver test_driver/scene_diagnostics.dart
flutter drive --no-pub --no-dds -d <android-id> --target integration_test/gcode_spatial_test.dart --driver test_driver/scene_diagnostics.dart
flutter drive --no-pub -d macos --profile --target integration_test/gcode_topic_test.dart --driver test_driver/scene_diagnostics.dart
flutter drive --no-pub -d macos --profile --target integration_test/gcode_spatial_test.dart --driver test_driver/scene_diagnostics.dart
flutter drive --no-pub -d macos --profile --target integration_test/gcode_p2_regression_test.dart --driver test_driver/scene_diagnostics.dart
```

宿主专项登记在 automation_catalog 的 gcode-topic/gcode-spatial/gcode-refresh。普通单元和Widget测试仍随原workspace门禁收集，不逐条登记。完整检查执行根 tool/quality_gate.sh，不修改其语义。

维护优先保持以下不变量：同源头部XY坐标一致、纯Z播放不丢段、投影对象在进度变化时复用、光栅进度不生成新样本、样例替换及退出清理旧场景。性能报告应注明宿主、模式、输入与视口；同屏两个不同渲染器的帧采样不是等负载性能竞赛。

## 数值与失败契约

累计距离区间必须有限且严格递增，不可表示的段会停止解释并给出源行诊断；末端进度显式返回最后可信端点。场景数据验证跨度、正缩放比例和GPU Float32输出，拒绝不可表示值。

文件由有界流读取，最多探测1 MiB加一个溢出检测字节，仅在未超限且UTF-8完整时返回文本。生成/替换中的文件也按实际读取字节处理，不承诺原子文件快照；取消/超限/读取失败不返回部分源文本。

LinePathSceneRuntime初始化状态为idle/initializing/ready/failed/disposed。失败返回前清除已建场景、节点与批次；失败实例缓存失败结果并禁止继续绘制，用户重新解析会创建新实例。retainedModel只是CPU所有权诊断，不是显存回收测量。

`gcode-p2-regression`在真实宿主中构造模型点可归一化、但辅助原点不可表示的确定性故障，验证实际GPU线批分配后的回滚；没有主动制造GPU OOM。闭环证据见根docs/reports/gcode_p2_closure_20261209.md。
