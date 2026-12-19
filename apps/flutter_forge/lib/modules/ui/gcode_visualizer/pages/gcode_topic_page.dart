import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'gcode_comparison_page.dart';
import 'gcode_raster_page.dart';
import 'gcode_parser_page.dart';
import 'gcode_spatial_page.dart';
import 'gcode_visualizer_page.dart';

class GcodeTopicPage extends StatelessWidget {
  const GcodeTopicPage({
    super.key,
    this.advanced = true,
    this.createScene,
    this.projectionViewBuilder,
    this.rasterCanvasBuilder,
  });
  final bool advanced;
  final SpatialSceneFactory? createScene;
  final ProjectionViewBuilder? projectionViewBuilder;
  final RasterCanvasBuilder? rasterCanvasBuilder;
  void _open(BuildContext context, Widget page) => unawaited(
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page)),
  );
  @override
  Widget build(BuildContext context) => LearningScaffold(
    title: 'G-code 轨迹实验专题',
    interactiveDemo: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('中文实验 · 按能力分入口 · 用同源样例做横向对照'),
        const SizedBox(height: 8),
        if (!advanced) const Text('本机开放解析、二维刀路和三维空间。曝光光栅与同源对比仅在 macOS 开放。'),
        if (advanced)
          const Text('从平面轨迹到曝光数据和空间运动，分别观察解析语义、渲染方式与播放策略。实验结果不等于机床执行或材料仿真。'),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 760
                ? (constraints.maxWidth - 12) / 2
                : constraints.maxWidth;
            final entries = [
              (
                '2d',
                Icons.route,
                '二维刀路',
                '沿用二维核心解析与 XY 绘制，观察指令、轨迹和播放。',
                const GcodeVisualizerPage(),
              ),
              if (advanced)
                (
                  'raster',
                  Icons.grid_on,
                  '曝光光栅',
                  '使用合成灰度与线条，观察纹理及逐行刷新，不经过 G-code 解析。',
                  GcodeRasterPage(canvasBuilder: rasterCanvasBuilder),
                ),
              (
                '3d',
                Icons.view_in_ar,
                '三维空间',
                'XYZ 直线子集、单位与坐标模式、三视图、刀头和源行定位。',
                GcodeSpatialPage(createScene: createScene),
              ),
              if (advanced)
                (
                  'compare',
                  Icons.compare_arrows,
                  '同源横向对比',
                  '一次解析同步展示 XY 与 XYZ，并列出两套解析器的实际差异。',
                  GcodeComparisonPage(
                    createScene: createScene,
                    projectionViewBuilder: projectionViewBuilder,
                  ),
                ),
              (
                'parse',
                Icons.code,
                '解析实验',
                '读取或粘贴源码，查看逐行终点、路程与诊断。',
                const GcodeParserPage(),
              ),
            ];
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final entry in entries)
                  SizedBox(
                    width: width,
                    child: Card(
                      child: InkWell(
                        key: ValueKey('gcode-topic-${entry.$1}'),
                        onTap: () => _open(context, entry.$5),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(entry.$2, size: 28),
                              const SizedBox(height: 8),
                              Text(
                                entry.$3,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(entry.$4),
                              const SizedBox(height: 12),
                              const Row(
                                children: [
                                  Text('进入实验'),
                                  SizedBox(width: 6),
                                  Icon(Icons.arrow_forward, size: 16),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        if (advanced) const Text('建议顺序：二维建立直觉 → 三维观察升降 → 同源对照 → 光栅理解另一种数据表示。'),
      ],
    ),
    sections: const [
      LearningObjectives(
        objectives: ['区分解析、轨迹模型、投影与播放策略', '比较矢量与光栅两种数据表示', '用同一位置对照平面与空间运动'],
      ),
      ConceptChips(concepts: ['G-code', 'XY / XYZ', '曝光位图', '模态状态', 'GPU 刷新']),
      CommonPitfalls(
        pitfalls: [
          '二维解析无错误不代表支持 Z',
          '横向对比须使用同源数据与共同时间线',
          '当前 XYZ 为有限实验子集，遇到未知语义会停止解释',
          '专题拆分不扩大平台支持范围；性能和设备验收单独记录',
        ],
      ),
    ],
  );
}
