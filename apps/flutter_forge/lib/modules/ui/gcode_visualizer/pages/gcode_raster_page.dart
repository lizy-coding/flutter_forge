import 'package:material_ui/material_ui.dart';
import 'package:gcode_core/gcode_core.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import '../domain/raster_samples.dart';

typedef RasterCanvasBuilder =
    Widget Function(ExposureBitmap image, double progress);

class GcodeRasterPage extends StatefulWidget {
  const GcodeRasterPage({super.key, this.canvasBuilder});
  final RasterCanvasBuilder? canvasBuilder;
  @override
  State<GcodeRasterPage> createState() => _GcodeRasterPageState();
}

class _GcodeRasterPageState extends State<GcodeRasterPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animation;
  RasterSampleKind _kind = RasterSampleKind.gradient;
  bool _reverse = false, _playing = false;
  ExposureBitmap _image = buildRasterSample(RasterSampleKind.gradient);
  Object? _gpuError;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _animation =
        AnimationController(vsync: this, duration: const Duration(seconds: 8))
          ..addStatusListener((status) {
            if (mounted && status == AnimationStatus.completed) {
              setState(() => _playing = false);
            }
          });
  }

  void _pause() {
    if (_playing) {
      _animation.stop();
      setState(() => _playing = false);
    }
  }

  void _toggle() {
    if (_playing) {
      _pause();
      return;
    }
    if (_animation.value >= 1) _animation.value = 0;
    setState(() => _playing = true);
    _animation.forward();
  }

  void _rebuild() {
    _animation.stop();
    _animation.value = 0;
    setState(() {
      _playing = false;
      _gpuError = null;
      _image = buildRasterSample(_kind, reverse: _reverse);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) _pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LearningScaffold(
    title: 'G-code 曝光光栅实验',
    interactiveDemo: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('合成曝光数据 → 单通道纹理 → 逐行预览'),
        const Text('本页不解析 G-code。曝光值用于观察纹理与刷新行为，不代表实际材料加工效果。'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in const [
              (RasterSampleKind.gradient, '灰度渐变'),
              (RasterSampleKind.hatch, '稀疏线条'),
              (RasterSampleKind.checker, '棋盘格'),
            ])
              ChoiceChip(
                key: ValueKey('raster-${item.$1.name}'),
                label: Text(item.$2),
                selected: _kind == item.$1,
                onSelected: (_) {
                  _kind = item.$1;
                  _rebuild();
                },
              ),
            FilterChip(
              key: const Key('raster-reverse'),
              label: const Text('首行从右向左'),
              selected: _reverse,
              onSelected: (value) {
                _reverse = value;
                _rebuild();
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        RepaintBoundary(
          key: const Key('raster-canvas-boundary'),
          child: SizedBox(
            height: 330,
            child: AnimatedBuilder(
              animation: _animation,
              builder: (context, _) =>
                  widget.canvasBuilder?.call(_image, _animation.value) ??
                  GcodeCanvas.bitmap(
                    key: ObjectKey(_image),
                    image: _image,
                    progress: _animation.value,
                    onError: (error) {
                      if (mounted) setState(() => _gpuError = error);
                    },
                  ),
            ),
          ),
        ),
        Row(
          children: [
            IconButton(
              key: const Key('raster-play'),
              tooltip: _playing ? '暂停光栅' : '播放光栅',
              onPressed: _toggle,
              icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
            ),
            IconButton(
              tooltip: '重置光栅',
              onPressed: () {
                _pause();
                _animation.value = 0;
              },
              icon: const Icon(Icons.replay),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: _animation,
                builder: (context, _) => Slider(
                  key: const Key('raster-progress'),
                  value: _animation.value,
                  onChanged: (value) {
                    _pause();
                    _animation.value = value;
                  },
                ),
              ),
            ),
          ],
        ),
        AnimatedBuilder(
          animation: _animation,
          builder: (context, _) => Text(
            '已完成行：${(_animation.value * _image.height).floor()}/${_image.height} · ${(_animation.value * 100).toStringAsFixed(0)}%',
            key: const Key('raster-position'),
          ),
        ),
        Text(
          '${_image.width} × ${_image.height} 曝光样本 · ${_image.samples.length} bytes · 0.5 mm/像素 · 范围 48 × 32 mm',
        ),
        const Text('只修改进度时保留同一份位图；切换样例才生成新数据。'),
        if (_gpuError != null)
          Text(
            'GPU 光栅不可用：$_gpuError',
            style: const TextStyle(color: Color(0xffe11d48)),
          ),
      ],
    ),
    sections: const [
      LearningObjectives(
        objectives: ['理解曝光样本与矢量线段的数据差异', '观察行级播放及蛇形扫描起点', '区分数据重建与绘制刷新'],
      ),
      CommonPitfalls(
        pitfalls: [
          '位图的像素数量不等于 G-code 指令行数',
          '曝光灰度不直接等于材料颜色或加工深度',
          '合成样例验证不能替代设备及实际文件验收',
        ],
      ),
    ],
  );
}
