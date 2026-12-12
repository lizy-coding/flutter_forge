# G-code 四项 P2 问题闭环

范围为当前未提交的G-code专题与通用场景组件，基线HEAD为fff8e40。既有导航、Stream等无关改动保留；本轮未提交、推送或改变平台声明、依赖锁定及门禁语义。

## 闭环结果

|问题|修复|回归与证据|状态|
|---|---|---|---|
|GPU初始化中途失败保留部分场景|失败/销毁共用幂等_releaseModel；错误返回前移除场景、节点、批次和标记引用；失败实例终态，不再绘制，以新实例恢复|真实macOS Profile中，2次线几何构建后触发确定性错误，保留节点/批次均为0、失败实例绘制次数0；重复initialize不再分配；新有效实例绘制成功；初始化期间dispose后构建数0|已关闭|
|有限端点归一化发生溢出|验证跨度、center、正scale及归一化结果，拒绝非有限或超出GPU Float32范围的输出|拒绝±1e308溢出跨度；0到1e308可表示跨度正常归一化；超范围外部点明确抛错，不静默坍缩|已关闭|
|累计距离吞掉末段、100%位置错误|稳定缩放计算段长；累计边界必须有限且严格递增；不可表示段停止并给源行诊断；100%显式返回最后可信终点，插值使用记录区间|4000段大跨度后追加1e-6的审计样例变为4000段可信前缀+第4001行诊断；构造器拒绝无效累计边界；仍可表示但累计舍入的末段100%精确返回end；微小可表示运动不因平方下溢被丢弃|已关闭|
|文件1MiB限制只检查读前元数据|改为openRead上界和实际字节计数；额外1字节用于识别溢出；超限取消流，不返回部分文本；保留mounted/generation|真实文件在旧长度检查后增长仍拒绝；默认1MiB、精确边界、UTF-8跨块、非法编码、读取失败及订阅取消通过；旧文件选择结果及离页后的完成被忽略|已关闭|

## 验证

- 完整 `bash tool/quality_gate.sh` 全部通过：生成契约、格式、bare analyze、workspace/工具测试、36模块测试存在性。
- 应用635个测试通过，8个按既有配置跳过；forge_scene_viewer包29个测试通过，其中数据/投影/数值边界7个。
- G-code模块定向测试67个通过，包含新增数值、读取与失败重建/过期结果回归。
- `gcode-p2-regression` macOS Profile专项通过，已登记automation_catalog。它在真实GPU线缓冲构建后，通过不可表示的辅助原点产生确定性失败，验证通用回滚路径；未人为制造GPU OOM。
- `gcode-topic` macOS Profile四入口和同步XY/XYZ回归通过，视角/播放继续复用几何，退出清理正常。

对应源码/测试SHA256与原始指标在 `docs/evidence/gcode_p2_20261209/`。质量门禁结果对应含既有用户改动的整个当前工作区，不作为发布构件或其他平台验收。

## 失败与数据契约

初始化状态idle→initializing→ready或failed，dispose可从任意状态进入disposed。失败对象保留失败Future，不进行隐式重试；用户重新解析创建新对象。retainedModel仅为CPU所有权诊断，不代表原生显存立即回收。

文件流只在实际字节未超限且UTF-8完整时返回文本；即使文件在增长/被替换，也不能突破读取预算，但不承诺并发文件的原子快照。源文本解析仍保留独立字符/行/段数上限。

## 复现

```sh
cd apps/flutter_forge
flutter test --no-pub test/modules/ui/gcode_visualizer
flutter drive --no-pub -d macos --profile --target integration_test/gcode_p2_regression_test.dart --driver test_driver/scene_diagnostics.dart
flutter drive --no-pub -d macos --profile --target integration_test/gcode_topic_test.dart --driver test_driver/scene_diagnostics.dart
```

完整检查从仓库根执行 `bash tool/quality_gate.sh`。没有通过修改门禁、伪造平台PASS或修改历史报告来关闭问题。

最终Debug宿主热重载成功，DTD运行时错误查询为空；验证启动的宿主关闭。本轮四项审计条件均以新增回归及完整门禁关闭，未据此扩展设备、平台或长期内存承诺。
