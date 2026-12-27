import 'dart:async';
import 'package:file_picker_bridge/file_picker_bridge.dart';

// gcode_core v0.3.0 still uses the SDK Material widget types.
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    as sdk_material
    show Material, MaterialType;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'package:gcode_core/gcode_core.dart';

import '../widgets/current_segment_inspector.dart';
import '../widgets/gcode_document_viewport.dart';
import '../widgets/gcode_editor_panel.dart';
import '../state/gcode_player_controller.dart';

class GcodeVisualizerPage extends StatefulWidget {
  const GcodeVisualizerPage({
    super.key,
    this.initialSource,
    this.documentPickerOnly = false,
    this.filePicker,
  });
  final FilePickerService? filePicker;
  final String? initialSource;
  final bool documentPickerOnly;

  @override
  State<GcodeVisualizerPage> createState() => _GcodeVisualizerPageState();
}

class _GcodeVisualizerPageState extends State<GcodeVisualizerPage>
    with TickerProviderStateMixin {
  late final GcodePlayerController _controller;
  final _editorKey = GlobalKey<GcodeEditorPanelState>();

  @override
  void initState() {
    super.initState();
    _controller = GcodePlayerController(
      vsync: this,
      filePicker: widget.filePicker,
      projectSpatial: widget.initialSource != null,
    );
    if (widget.initialSource case final source?) {
      _controller.updateSource(source);
    }
    unawaited(_controller.parse());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onParse() {
    _controller.updateSource(_editorKey.currentState!.text);
    unawaited(_controller.parse());
  }

  void _onLoadFilePath(String path) {
    unawaited(_controller.loadFilePath(path));
  }

  Future<String?> _onPickFilePath() {
    return _controller.pickFilePathAndLoad();
  }

  void _onResetSample() {
    _controller.loadSample();
    _editorKey.currentState!.text = _controller.source;
    unawaited(_controller.parse());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return LearningScaffold(
          title: _controller.projectSpatial
              ? 'G-code · XYZ 同源投影'
              : 'G-code 解析与轨迹动画',
          interactiveDemo: _buildInteractiveDemo(context),
          sections: _buildSections(context),
        );
      },
    );
  }

  Widget _buildInteractiveDemo(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Decide by the width this demo actually receives: the desktop shell
        // can leave much less than the window width, and the side-by-side
        // panel needs enough room for its playback controls row.
        final isWide = constraints.maxWidth > 700;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.speed,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  '交互演示',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: _canvas(320)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildRightPanel(context)),
                ],
              )
            else
              Column(
                children: [
                  _canvas(280),
                  const SizedBox(height: 12),
                  _buildRightPanel(context),
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _canvas(double height) {
    Widget view(ValueChanged<Object>? onError) => ListenableBuilder(
      listenable: _controller.playback,
      builder: (context, _) => GcodeCanvas(
        segments: _controller.segments,
        bounds: _controller.bounds,
        progress: _controller.canvasProgress,
        errorCount: _controller.errorCount,
        commandCount: _controller.totalCommands,
        onError: onError,
      ),
    );
    return SizedBox(
      height: height,
      child: widget.documentPickerOnly && _controller.segments.isNotEmpty
          ? GcodeDocumentViewport(
              key: ObjectKey(_controller.segments),
              buildCanvas: view,
            )
          : view(null),
    );
  }

  Widget _buildRightPanel(BuildContext context) {
    final current = _controller.bindPlayback();
    return Column(
      children: [
        GcodeEditorPanel(
          key: _editorKey,
          initialText: _controller.source,
          importRevision: _controller.importRevision,
          streamingFile: _controller.streamingFile,
          onParse: _onParse,
          onLoadFilePath: _onLoadFilePath,
          documentPickerOnly: widget.documentPickerOnly,
          cancelRead: _controller.readingDocument
              ? _controller.cancelDocumentRead
              : null,
          onPickFilePath: _onPickFilePath,
          onResetSample: _onResetSample,
          errorCount: _controller.errorCount,
          commandCount: _controller.totalCommands,
          segmentCount: _controller.totalSegments,
          hasParsed: _controller.parseResult != null,
          linesRead: _controller.linesRead,
          loadStageLabel: _loadStageLabel(_controller.loadStage),
          loadMessage: _controller.loadMessage,
        ),
        const SizedBox(height: 8),
        ListenableBuilder(
          listenable: _controller.playback,
          builder: (context, _) => sdk_material.Material(
            type: sdk_material.MaterialType.transparency,
            child: PlaybackControls(
              isPlaying: _controller.isPlaying,
              progress: _controller.progress,
              speedMultiplier: _controller.speedMultiplier,
              onPlay: () {
                if (current()) _controller.play();
              },
              onPause: () {
                if (current()) _controller.pause();
              },
              onReset: () {
                if (current()) _controller.reset();
              },
              onSeek: (value) {
                if (current()) _controller.seek(value);
              },
              onSpeedChange: (value) {
                if (current()) _controller.setSpeed(value);
              },
            ),
          ),
        ),
        if (_controller.totalCommands > 0) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 140,
            child: ValueListenableBuilder<int>(
              valueListenable: _controller.commandSelection,
              builder: (context, index, _) => sdk_material.Material(
                type: sdk_material.MaterialType.transparency,
                child: CommandTimeline(
                  commands: _controller.parseResult?.commands ?? [],
                  errors: _controller.parseResult?.errors ?? [],
                  currentIndex: index,
                  maxHeight: 140,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: _controller.playback,
            builder: (context, _) => CurrentSegmentInspector(
              segment: _controller.currentSegment,
              projectedFeed: _controller.projectedFeed,
              progress: _controller.currentSegmentProgress,
            ),
          ),
        ],
      ],
    );
  }

  String _loadStageLabel(GcodeLoadStage stage) {
    return switch (stage) {
      GcodeLoadStage.idle => '未读取',
      GcodeLoadStage.reading => '读取中',
      GcodeLoadStage.parsing => '解析中',
      GcodeLoadStage.ready => '可播放',
      GcodeLoadStage.failed =>
        _controller.projectionInterrupted ? '解析中止' : '读取失败',
    };
  }

  List<Widget> _buildSections(BuildContext context) {
    return [
      const LearningObjectives(
        objectives: [
          '理解 G-code 文本如何转换为结构化指令',
          '理解运动指令如何生成可绘制的刀路轨迹段',
          '理解 CustomPaint 如何将机床坐标映射到屏幕坐标',
          '理解 AnimationController 如何随时间逐步揭示路径',
        ],
      ),
      const ConceptChips(
        concepts: [
          'G0 快速移动',
          'G1 线性插补',
          'G90/G91 绝对/相对',
          'Parser',
          'Toolpath',
          'CustomPaint',
          'AnimationController',
        ],
      ),
      const CodeSnippetCard(
        title: 'G-code 示例',
        code:
            '; 注释说明\n'
            'G0 X0 Y0    ; 快速移动到原点\n'
            'G1 X80 Y0 F1200  ; 以 F1200 进给率线性移动到 (80, 0)\n'
            'G1 X80 Y50       ; 继续移动到 (80, 50)\n'
            'G0 X0 Y0    ; 快速返回原点',
        explanation: 'G0 为快速定位（不切削），G1 为线性插补（切削进给）',
      ),
      const CodeSnippetCard(
        title: 'G90 绝对模式 vs G91 相对模式',
        code:
            'G90        ; 切换到绝对坐标模式\n'
            'G1 X10 Y10 ; 移动到 (10, 10)\n'
            'G1 X20 Y10 ; 移动到 (20, 10)\n'
            'G91        ; 切换到相对坐标模式\n'
            'G1 X10 Y0  ; 从当前位置向右移动 10\n'
            'G1 X10 Y0  ; 再向右移动 10（当前位置在 30,10）',
        explanation: 'G90 模式下坐标值表示绝对位置，G91 模式下坐标值表示相对于当前位置的偏移量',
      ),
      StateLogView(logs: _controller.logs, maxLines: 6),
      const CommonPitfalls(
        pitfalls: [
          '不支持的 G-code 应明显报错，而不是静默绘制错误轨迹',
          '屏幕 Y 轴向下，机床坐标映射必须显式处理方向',
          '解析逻辑必须独立于 Flutter Widget，保持纯 Dart 可测试',
          '动画进度不应修改已解析的几何数据',
          '大文件不应在每帧都重新解析',
          'G91 相对模式下坐标会累加，同一段 G-code 在不同位置执行结果不同',
        ],
      ),
      const ExerciseCard(
        task: '修改示例 G-code 绘制一个矩形，然后添加一个 G0 移动，对比快速/线性轨迹的颜色差异。',
        hint: '矩形: G1 X80 Y0 -> G1 X80 Y50 -> G1 X0 Y50 -> G1 X0 Y0',
      ),
    ];
  }
}
