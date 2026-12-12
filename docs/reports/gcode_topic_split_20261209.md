# G-code 独立专题与横向对比

## 结构

保留模块ID和稳定路由 `/gcode-visualizer`，将原入口升级为「G-code 轨迹实验专题」首页。目录标题/简介更新中英ARB并重新生成本地化、注册和Agent契约；没有新增顶层分类或扩大平台支持。

四个独立实验入口：

1. 二维刀路：沿用发布版 gcode_core v0.3.0 的原解析/指令/播放页面。
2. 曝光光栅：使用96×64合成曝光数据，三种样例和蛇形首行起点，观察灰度纹理及行级进度；不是G-code位图解码器。
3. 三维空间：沿用XYZ直线实验，复用抽取后的 SpatialSceneView。
4. 同源横向对比：统一XYZ解析结果驱动XY投影和XYZ场景，另行展示旧二维解析器的实际结果。

专题维护规则位于模块AGENTS.md，人用入口及命令在模块README.md。三维视口生命周期只有一份实现，独立三维页和对比页共用。旧二维页不再承担三维入口，四条路径均从专题首页进入。

## 对比不变量

- 只对XYZ解释一次，播放以三维路程推进；XY适配器保留纯Z退化段，映射共同位置到二维渲染器所需的段进度。
- 进度变化不创建新投影列表，不重建三维几何；光栅进度变化保持同一ExposureBitmap。
- 旧二维解析器的独立计数不成为渲染区的数据源。它接收并忽略Z时界面提示“无错误不代表支持三维”。错误列表限前4条，输入超限显示未执行。
- 三组共享样例覆盖XY兼容、XYZ升降与斜线、多模态继承。窄窗口上下排列，宽窗口同屏并排；能力表可横向滚动。
- 轨迹预览、合成曝光和实际设备/材料结果保持区分；共同渲染帧采样不用于声称哪个渲染器性能更好。

## 验证

- 模块定向单元/Widget测试55个通过：包括投影头部与XYZ头部一致、纯Z播放时间、解析差异、四入口往返、360/1280布局、模型替换和退出清理。
- 完整 `bash tool/quality_gate.sh` 通过：生成物无漂移、格式、bare analyze、workspace及工具测试、36模块测试存在性；应用623通过，8按既有配置跳过。工作区包含原有导航、Stream等其他未提交改动，结果对应整个工作区，不作为发布构件验收。
- macOS Profile的 gcode-topic 专项通过：实际打开二维、光栅、三维、对比四入口；灰度曝光与两幅进给路径像素非空；共同进度改变两视图，三维线批几何计数不变，离开后场景控制器均disposed。
- 本专项显式设置1280×1000逻辑测试视口，真实宿主DPR=2；它验证GPU渲染和布局，不代表原生窗口缩放/DPI验收。
- 重跑现有 gcode-spatial Profile专项通过，确认视口抽取未破坏三视图、播放、暂停空闲及销毁。
- Web发布构建通过，保留Web不可用条件入口；不能据此标记专题Web预览支持。

原始指标和截图在 `docs/evidence/gcode_topic_20261209/`。灰度曝光以暗灰像素核验，矢量进给以绿色像素核验，避免把两种显示格式混淆。短样例帧耗时只作回归记录，没有GPU完成时间、长期显存或大文件性能结论。

## 复现

```sh
cd apps/flutter_forge
flutter test --no-pub test/modules/ui/gcode_visualizer
flutter drive --no-pub -d macos --profile --target integration_test/gcode_topic_test.dart --driver test_driver/scene_diagnostics.dart
flutter drive --no-pub -d macos --profile --target integration_test/gcode_spatial_test.dart --driver test_driver/scene_diagnostics.dart
```

新增专项登记为 automation_catalog 的 `gcode-topic`。本轮没有改变门禁或CI脚本语义，没有引入外部path依赖、改动核心包发布状态，也未提交或推送。既有无关改动保留。

主应用Debug热重载成功，DTD运行时错误查询为空，验证启动的宿主随后关闭。早期演进计划保留历史内容并添加指向当前专题维护指南的说明。
