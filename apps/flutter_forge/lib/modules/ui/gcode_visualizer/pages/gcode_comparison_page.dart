import 'package:material_ui/material_ui.dart';
import 'package:gcode_core/gcode_core.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import '../domain/gcode_comparison.dart';
import '../domain/spatial_program.dart';
import '../state/spatial_playback_controller.dart';
import '../widgets/spatial_scene_view.dart';

typedef ProjectionViewBuilder =
    Widget Function(SpatialProjection projection, double progress);

class GcodeComparisonPage extends StatefulWidget {
  const GcodeComparisonPage({
    super.key,
    this.createScene,
    this.projectionViewBuilder,
  });
  final SpatialSceneFactory? createScene;
  final ProjectionViewBuilder? projectionViewBuilder;
  @override
  State<GcodeComparisonPage> createState() => _GcodeComparisonPageState();
}

class _GcodeComparisonPageState extends State<GcodeComparisonPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final SpatialPlaybackController _controller;
  final _source = TextEditingController(text: spatialSample);
  late GcodeComparison _comparison;
  String _sample = comparisonSamples.keys.first;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = SpatialPlaybackController(vsync: this);
    _comparison = GcodeComparison(_source.text, _controller.program);
  }

  void _parse() {
    _controller.load(_source.text);
    setState(
      () => _comparison = GcodeComparison(_source.text, _controller.program),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _controller.pause();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) _controller.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LearningScaffold(
    title: 'G-code 同源横向对比',
    interactiveDemo: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('一次 XYZ 解析 · 同一条空间时间线 · 左侧隐藏 Z，右侧保留 XYZ'),
        const Text('左侧是统一模型的 XY 投影；旧二维解析器的独立结果在下方列出。两个比较维度分开观察。'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final xy = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '二维 XY 投影',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                RepaintBoundary(
                  key: const Key('comparison-xy-boundary'),
                  child: SizedBox(
                    height: 330,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _controller.progress,
                      builder: (context, progress, _) =>
                          widget.projectionViewBuilder?.call(
                            _comparison.projection,
                            progress,
                          ) ??
                          GcodeCanvas(
                            segments: _comparison.projection.segments,
                            bounds: _comparison.projection.bounds,
                            progress: _comparison.projection.progressFor(
                              progress,
                            ),
                            showLegend: false,
                          ),
                    ),
                  ),
                ),
                const Text('纯 Z 段不产生 XY 线条，但保留对应的播放路程。'),
              ],
            );
            final xyz = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '三维 XYZ 空间',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SpatialSceneView(
                  program: _controller.program,
                  progress: _controller.progress,
                  createScene: widget.createScene,
                  controlsBelow: true,
                ),
              ],
            );
            if (constraints.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: xy),
                  const SizedBox(width: 16),
                  Expanded(child: xyz),
                ],
              );
            }
            return Column(children: [xy, const SizedBox(height: 16), xyz]);
          },
        ),
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => Row(
            children: [
              IconButton(
                key: const Key('comparison-play'),
                tooltip: _controller.playing ? '暂停对比' : '同步播放',
                onPressed: _controller.program.segments.isEmpty
                    ? null
                    : (_controller.playing
                          ? _controller.pause
                          : _controller.play),
                icon: Icon(
                  _controller.playing ? Icons.pause : Icons.play_arrow,
                ),
              ),
              IconButton(
                tooltip: '重置对比',
                onPressed: _controller.reset,
                icon: const Icon(Icons.replay),
              ),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: _controller.progress,
                  builder: (context, value, _) => Slider(
                    key: const Key('comparison-progress'),
                    value: value,
                    onChanged: _controller.program.segments.isEmpty
                        ? null
                        : _controller.seek,
                  ),
                ),
              ),
            ],
          ),
        ),
        ValueListenableBuilder<double>(
          valueListenable: _controller.progress,
          builder: (context, value, _) {
            final p = _controller.position;
            return Text(
              '共同位置：X ${p.point.x.toStringAsFixed(2)}  Y ${p.point.y.toStringAsFixed(2)}  Z ${p.point.z.toStringAsFixed(2)} mm · 第 ${p.sourceLine} 行 · ${(value * 100).toStringAsFixed(0)}%',
              key: const Key('comparison-position'),
            );
          },
        ),
        const Text('播放按空间路程推进，不是加工时间。窄窗口上下排列，能力矩阵可横向滚动。'),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<String>(
              key: const Key('comparison-sample'),
              value: _sample,
              items: comparisonSamples.keys
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (sample) {
                if (sample == null) return;
                _sample = sample;
                _source.text = comparisonSamples[sample]!;
                _parse();
              },
            ),
            FilledButton(
              key: const Key('comparison-parse'),
              onPressed: _parse,
              child: const Text('解析并对比'),
            ),
          ],
        ),
        TextField(
          key: const Key('comparison-source'),
          controller: _source,
          minLines: 5,
          maxLines: 9,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: const InputDecoration(
            labelText: '同源实验 G-code',
            border: OutlineInputBorder(),
          ),
        ),
        if (_controller.program.diagnostic case final String message)
          Text(message, style: const TextStyle(color: Color(0xffe11d48))),
        const SizedBox(height: 16),
        const Text(
          '解析能力对比（运行时结果）',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('解析链路')),
              DataColumn(label: Text('结果')),
              DataColumn(label: Text('几何')),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('旧二维解析器')),
                  DataCell(
                    Text(
                      _comparison.legacy == null
                          ? '输入超限，未执行'
                          : '${_comparison.legacy!.commands.length} 指令 / ${_comparison.legacy!.errors.length} 错误',
                    ),
                  ),
                  DataCell(
                    Text(
                      _comparison.legacy == null
                          ? '未生成'
                          : '${_comparison.legacySegmentCount} 条 XY 段',
                    ),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('XYZ 实验解析器')),
                  DataCell(
                    Text(_controller.program.complete ? '子集内完整' : '仅可信前缀'),
                  ),
                  DataCell(
                    Text('${_controller.program.segments.length} 条 XYZ 段'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_comparison.legacyZLines > 0)
          Text(
            '旧二维解析器接收了 ${_comparison.legacyZLines} 行含 Z 参数的指令，但 Z 不参与其几何；无错误不代表支持三维。',
            key: const Key('comparison-z-warning'),
          ),
        for (final error
            in _comparison.legacy?.errors.take(4) ?? <GcodeParseError>[])
          Text(
            '旧二维 · 第 ${error.lineNumber} 行：${error.message}',
            style: const TextStyle(fontSize: 12),
          ),
        const Text(
          '旧二维错误仅展示前 4 条。渲染区不使用旧解析器结果，避免把解析差异混入投影差异。',
          style: TextStyle(fontSize: 11),
        ),
      ],
    ),
    sections: const [
      LearningObjectives(
        objectives: [
          '对照同源运动在 XY 与 XYZ 中的表现',
          '区分解析支持、投影方式和播放策略',
          '观察纯 Z 段在二维视图中保持原位',
        ],
      ),
      CommonPitfalls(
        pitfalls: [
          '二维画面能显示，不代表解析器保留了 Z',
          '不同播放进度策略不能直接当作渲染性能差异',
          '位图曝光与矢量轨迹使用不同数据表示，不把像素强制展开为线段',
        ],
      ),
    ],
  );
}
