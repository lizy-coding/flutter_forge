import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'package:material_ui/material_ui.dart';

import '../data/bounded_gcode_reader.dart';
import '../domain/spatial_program.dart';

class GcodeParserPage extends StatefulWidget {
  const GcodeParserPage({super.key, this.filePicker, this.notice});
  final FilePickerService? filePicker;
  final String? notice;

  @override
  State<GcodeParserPage> createState() => _GcodeParserPageState();
}

class _GcodeParserPageState extends State<GcodeParserPage> {
  final _input = TextEditingController(text: spatialSample);
  SpatialProgram? _program = SpatialProgramParser().parse(spatialSample);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _parse([String? source]) {
    if (source != null) _input.text = source;
    setState(() {
      _error = null;
      _program = SpatialProgramParser().parse(
        _input.text.replaceAll(RegExp(r'\r\n?'), '\n'),
      );
    });
  }

  Future<void> _pick() async {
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
      final source = await readBoundedGcodeBytes(
        file.openRead(maxGcodeFileBytes + 1),
      );
      if (mounted) _parse(source);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = gcodeFileError(error);
          _program = null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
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
              onPressed: _busy ? null : _pick,
              child: Text(_busy ? '读取中' : '读取文件'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _parse(spatialSample),
              child: const Text('恢复示例'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_error case final String error) Text(error),
        if (_program case final SpatialProgram program) ...[
          if (program.diagnostic case final String diagnostic)
            Text(
              diagnostic,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Text(
            '${program.complete ? "解析完成" : "解析中止"} · ${program.segments.length} 段 · 路程 ${program.length.toStringAsFixed(2)} mm',
          ),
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
