import 'package:material_ui/material_ui.dart';
import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import '../domain/spatial_program.dart';
import '../data/bounded_gcode_reader.dart';
import '../state/spatial_playback_controller.dart';
import '../widgets/spatial_scene_view.dart';
export '../widgets/spatial_scene_view.dart' show SpatialSceneFactory;

class GcodeSpatialPage extends StatefulWidget {
  const GcodeSpatialPage({
    super.key,
    this.createScene,
    this.filePicker,
    this.initialSource = spatialSample,
  });
  final String initialSource;
  final SpatialSceneFactory? createScene;
  final FilePickerService? filePicker;
  @override
  State<GcodeSpatialPage> createState() => _GcodeSpatialPageState();
}

class _GcodeSpatialPageState extends State<GcodeSpatialPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final SpatialPlaybackController _controller;
  late final _source = TextEditingController(text: widget.initialSource);
  bool _picking = false;
  GcodeDocumentRead? _reading;
  String? _fileError;
  int _pickGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = SpatialPlaybackController(
      vsync: this,
      initialSource: widget.initialSource,
    );
  }

  void _parse() {
    ++_pickGeneration;
    _reading?.cancel();
    _fileError = null;
    _controller.load(_source.text);
    setState(() {});
  }

  Future<void> _pick() async {
    if (_picking) return;
    final generation = ++_pickGeneration;
    setState(() {
      _picking = true;
      _fileError = null;
    });
    try {
      final picked = await (widget.filePicker ?? createFilePickerService())
          .pickFile(allowedExtensions: const ['gcode', 'nc', 'ngc', 'txt']);
      if (!mounted || generation != _pickGeneration || picked == null) {
        return;
      }
      final reading = GcodeDocumentRead();
      setState(() => _reading = reading);
      final text = await reading.read(picked);
      if (!mounted || generation != _pickGeneration || text == null) return;
      _source.text = text;
      _parse();
    } catch (error) {
      if (mounted && generation == _pickGeneration) {
        setState(() => _fileError = gcodeFileError(error));
      }
    } finally {
      if (mounted) {
        setState(() {
          _reading = null;
          _picking = false;
        });
      }
    }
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
    ++_pickGeneration;
    _reading?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LearningScaffold(
    title: 'G-code 三维空间实验',
    interactiveDemo: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850;
        final scene = _scenePanel(wide ? 450 : 330);
        final editor = _editor();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('XYZ 直线子集 · 初始位置 (0, 0, 0) mm · Z 向上'),
            const SizedBox(height: 8),
            const Text(
              '支持 G0/G1、G90/G91、G20/G21、F、N、M2/M30。圆弧、补偿、旋转轴及挤出不在本实验范围。',
            ),
            const SizedBox(height: 12),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: scene),
                  const SizedBox(width: 16),
                  SizedBox(width: 340, child: editor),
                ],
              )
            else ...[
              scene,
              const SizedBox(height: 16),
              editor,
            ],
          ],
        );
      },
    ),
    sections: const [
      LearningObjectives(
        objectives: [
          '观察纯 Z、斜线与相对坐标的空间运动',
          '对照 XY 投影与完整 XYZ 轨迹',
          '理解模态状态与源行的对应关系',
        ],
      ),
      CommonPitfalls(
        pitfalls: [
          '可视播放按空间路程推进，不是设备加工估时',
          '未知运动语义会停止解释，仅展示此前可信轨迹',
          '视图归一化只用于显示，读数始终是原始毫米坐标',
        ],
      ),
    ],
  );

  Widget _scenePanel(double height) => Column(
    children: [
      SpatialSceneView(
        program: _controller.program,
        progress: _controller.progress,
        createScene: widget.createScene,
        height: height,
      ),
      const SizedBox(height: 8),
      ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => Row(
          children: [
            IconButton(
              key: const Key('spatial-play'),
              tooltip: _controller.playing ? '暂停空间播放' : '播放空间轨迹',
              onPressed: !_controller.canPlay
                  ? null
                  : _controller.bindAction(
                      _controller.playing
                          ? _controller.pause
                          : _controller.play,
                    ),
              icon: Icon(_controller.playing ? Icons.pause : Icons.play_arrow),
            ),
            IconButton(
              key: const Key('spatial-reset'),
              tooltip: '重置进度',
              onPressed: _controller.bindAction(_controller.reset),
              icon: const Icon(Icons.replay),
            ),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: _controller.progress,
                builder: (context, value, _) => Slider(
                  key: const Key('spatial-progress'),
                  value: value,
                  onChanged: _controller.seekAction,
                ),
              ),
            ),
          ],
        ),
      ),
      ValueListenableBuilder<double>(
        valueListenable: _controller.progress,
        builder: (context, value, _) {
          final p = _controller.position.point;
          return Text(
            'X ${p.x.toStringAsFixed(2)}  Y ${p.y.toStringAsFixed(2)}  Z ${p.z.toStringAsFixed(2)} mm · ${(value * 100).toStringAsFixed(0)}%',
            key: const Key('spatial-position'),
          );
        },
      ),
      const Text('按空间路程可视播放 · F 仅作元数据，不作加工估时', style: TextStyle(fontSize: 11)),
    ],
  );
  Widget _editor() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        key: const Key('spatial-source'),
        controller: _source,
        onChanged: (_) {
          ++_pickGeneration;
          _reading?.cancel();
        },
        minLines: 8,
        maxLines: 12,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        decoration: const InputDecoration(
          labelText: '实验 G-code',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            key: const Key('spatial-parse'),
            onPressed: _parse,
            child: const Text('解析并重建'),
          ),
          OutlinedButton(
            onPressed: () {
              _source.text = spatialSample;
              _parse();
            },
            child: const Text('恢复立体示例'),
          ),
          OutlinedButton(
            onPressed: _reading?.cancel ?? (_picking ? null : _pick),
            child: Text(
              _reading != null
                  ? '取消读取'
                  : _picking
                  ? '读取中'
                  : '读取文件',
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        '${_controller.program.segments.length} 条空间运动 · 路程 ${_controller.program.length.toStringAsFixed(1)} mm',
      ),
      if (_fileError case final String error)
        Text(error, style: const TextStyle(color: Color(0xffe11d48))),
      if (_controller.program.diagnostic case final String message)
        Text(
          message,
          key: const Key('spatial-diagnostic'),
          style: const TextStyle(color: Color(0xffe11d48)),
        ),
      ValueListenableBuilder<int>(
        valueListenable: _controller.activeLine,
        builder: (context, line, _) =>
            Text('当前源行：$line', key: const Key('spatial-source-line')),
      ),
      SizedBox(
        height: 160,
        child: ValueListenableBuilder<int>(
          valueListenable: _controller.activeLine,
          builder: (context, line, _) => ListView.builder(
            itemCount: _controller.program.segments.length,
            itemBuilder: (context, index) {
              final segment = _controller.program.segments[index];
              return TextButton(
                onPressed: _controller.bindAction(
                  () => _controller.seek(
                    _controller.program.progressInsideSegment(index),
                  ),
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${segment.sourceLine == line ? '▶ ' : ''}第 ${segment.sourceLine} 行 · ${segment.rapid ? 'G0 快移' : 'G1 进给'} → Z ${segment.end.z.toStringAsFixed(1)}',
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ],
  );
}
