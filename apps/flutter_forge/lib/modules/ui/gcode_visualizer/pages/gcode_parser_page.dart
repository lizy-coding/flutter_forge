import 'dart:convert';

import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'package:material_ui/material_ui.dart';

import '../data/bounded_gcode_reader.dart';
import '../domain/spatial_program.dart';

class GcodeParserPage extends StatefulWidget {
  const GcodeParserPage({
    super.key,
    this.filePicker,
    this.notice,
    this.openPlanar,
    this.openSpatial,
  });
  final FilePickerService? filePicker;
  final String? notice;
  final ValueChanged<String>? openPlanar;
  final ValueChanged<String>? openSpatial;

  @override
  State<GcodeParserPage> createState() => _GcodeParserPageState();
}

class _GcodeParserPageState extends State<GcodeParserPage> {
  final _input = TextEditingController(text: spatialSample);
  SpatialProgram? _program = SpatialProgramParser().parse(spatialSample);
  bool _busy = false;
  GcodeDocumentRead? _reading;
  String? _error;

  @override
  void dispose() {
    _reading?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _parse([String? source]) {
    if (source != null) _input.text = source;
    final text = _input.text;
    FocusScope.of(context).unfocus();
    setState(() {
      if (text.length > maxGcodeFileBytes ||
          utf8.encode(text).length > maxGcodeFileBytes) {
        _program = null;
        _error = '输入超过 1 MiB，请缩短源码后重试。';
        return;
      }
      _error = null;
      _program = SpatialProgramParser().parse(_normalizedSource);
    });
  }

  String get _normalizedSource =>
      _input.text.replaceAll(RegExp(r'\r\n?'), '\n');

  void _preview(SpatialProgram owner, ValueChanged<String> open) {
    if (!mounted || _busy || _error != null || !identical(owner, _program)) {
      return;
    }
    if (ModalRoute.isCurrentOf(context) == false) return;
    open(_normalizedSource);
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await (widget.filePicker ?? createFilePickerService())
          .pickFile(
            allowedExtensions: const ['gcode', 'gco', 'nc', 'ngc', 'txt'],
          );
      if (!mounted || file == null) return;
      final reading = GcodeDocumentRead();
      setState(() => _reading = reading);
      final source = await reading.read(file);
      if (mounted && source != null) _parse(source);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = gcodeFileError(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _reading = null;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => LearningScaffold(
    title: 'G-code 解析实验',
    interactiveDemo: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.notice case final String notice) Text(notice),
        const Text(
          '粘贴或导入 UTF-8 文件（上限 1 MiB）。解析 G0/G1 直线、G20/G21 单位、G90/G91 坐标模式与 M2/M30 结束指令。',
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('gcode-input'),
          controller: _input,
          enabled: !_busy,
          maxLines: 7,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'G-code 源码',
          ),
          onChanged: (_) => setState(() {
            _program = null;
            _error = null;
          }),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _busy ? null : () => _parse(),
              child: const Text('解析'),
            ),
            OutlinedButton(
              onPressed: _reading?.cancel ?? (_busy ? null : _pick),
              child: Text(
                _reading != null
                    ? '取消读取'
                    : _busy
                    ? '读取中'
                    : '读取文件',
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => _parse(spatialSample),
              child: const Text('恢复示例'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_error case final String error) ...[
          Text(error),
          if (_program != null) const Text('未替换源码，下方仍为上次解析结果。'),
        ],
        if (_program case final SpatialProgram program) ...[
          if (program.diagnostic case final String diagnostic)
            Text(
              diagnostic,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Text(
            '${program.complete ? "解析完成" : "解析中止"} · ${program.segments.length} 段 · 路程 ${program.length.toStringAsFixed(2)} mm',
          ),
          if (program.complete &&
              program.segments.isNotEmpty &&
              !_busy &&
              _error == null &&
              (widget.openPlanar != null || widget.openSpatial != null)) ...[
            const Text('二维预览使用 XYZ 同源投影，按空间路程播放。纯 Z 运动在平面上停留。'),
            Wrap(
              spacing: 8,
              children: [
                if (widget.openPlanar case final open?)
                  OutlinedButton(
                    onPressed: () => _preview(program, open),
                    child: const Text('预览二维刀路'),
                  ),
                if (widget.openSpatial case final open?)
                  OutlinedButton(
                    onPressed: () => _preview(program, open),
                    child: const Text('预览三维空间'),
                  ),
              ],
            ),
          ],
          if (program.segments.isNotEmpty)
            SizedBox(
              height: 220,
              child: ListView.builder(
                key: ObjectKey(program),
                primary: false,
                itemCount: program.segments.length,
                itemBuilder: (_, i) {
                  final segment = program.segments[i];
                  final p = segment.end;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      '第 ${segment.sourceLine} 行 · ${segment.rapid ? "G0" : "G1"} → X ${p.x}  Y ${p.y}  Z ${p.z} mm',
                    ),
                  );
                },
              ),
            ),
        ],
      ],
    ),
    sections: const [
      LearningObjectives(
        objectives: ['修改坐标模式，比较同一行的绝对终点与相对位移。', '观察纯 Z 运动对总路程的影响。'],
      ),
      CommonPitfalls(pitfalls: ['最多 10000 行、5000 段。遇到圆弧、宏或未知指令时停止，仅展示可信前缀。']),
    ],
  );
}
