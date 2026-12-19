import 'dart:convert';

import 'package:flutter_forge_app/modules/ui/gcode_visualizer/data/bounded_gcode_reader.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_parser_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('file errors explain recovery without exposing exception details', () {
    expect(gcodeFileError(const FormatException('文件超过 1 MiB')), contains('缩小'));
    expect(
      gcodeFileError(const FormatException('Invalid UTF-8 byte')),
      contains('另存为 UTF-8'),
    );
    expect(
      gcodeFileError(StateError('/private/path')),
      isNot(contains('/private')),
    );
  });

  test('UTF-8 chunks, invalid bytes and overflow cancellation', () async {
    final data = utf8.encode('; 测试\nG0 X1');
    expect(
      await readBoundedGcodeBytes(
        Stream.fromIterable([data.sublist(0, 3), data.sublist(3)]),
      ),
      utf8.decode(data),
    );
    await expectLater(
      readBoundedGcodeBytes(Stream.value([255])),
      throwsFormatException,
    );
    var cancelled = false;
    Stream<List<int>> large() async* {
      try {
        yield List.filled(1024 * 1024, 65);
        yield [66];
        fail('overflow must cancel the stream');
      } finally {
        cancelled = true;
      }
    }

    await expectLater(readBoundedGcodeBytes(large()), throwsFormatException);
    expect(cancelled, isTrue);
  });

  testWidgets('XYZ source, relative motion, diagnostics and reset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: GcodeParserPage()));
    final field = find.byKey(const Key('gcode-input'));
    await tester.enterText(field, 'G1 X3 Y4\nG91\nG1 Z2');
    await tester.pump();
    expect(find.textContaining('解析完成'), findsNothing);
    await tester.ensureVisible(find.text('解析'));
    await tester.tap(find.text('解析'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 段 · 路程 7.00 mm'), findsOneWidget);
    expect(find.textContaining('第 3 行 · G1'), findsOneWidget);
    await tester.enterText(field, 'G1 X1\nG2 X2');
    await tester.pump();
    await tester.ensureVisible(find.text('解析'));
    await tester.tap(find.text('解析'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 2 行'), findsOneWidget);
    expect(find.textContaining('解析中止 · 1 段'), findsOneWidget);
    await tester.tap(find.text('恢复示例'));
    await tester.pumpAndSettle();
    expect(find.textContaining('解析完成'), findsOneWidget);
  });
}
