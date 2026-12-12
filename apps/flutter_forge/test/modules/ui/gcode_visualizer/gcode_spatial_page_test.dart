import 'dart:async';
import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';
import 'support/fake_line_scene.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_spatial_page.dart';

class _PendingPicker implements FilePickerService {
  final pending = Completer<PickedFile?>();
  @override
  Future<PickedFile?> pickFile({
    List<String> allowedExtensions = const [],
    String? title,
    String? message,
  }) => pending.future;
}

void main() {
  for (final width in [360.0, 600.0, 1280.0]) {
    testWidgets('spatial controls parse and clean up at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scenes = <FakeLineScene>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeSpatialPage(
            createScene: (data) {
              final scene = FakeLineScene(data);
              scenes.add(scene);
              return scene;
            },
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(scenes.single.data.segments.length, greaterThan(10));
      await tester.tap(find.byKey(const Key('spatial-view-top')));
      expect(scenes.single.view, LinePathView.top);
      await tester.ensureVisible(find.byKey(const Key('spatial-source')));
      await tester.enterText(
        find.byKey(const Key('spatial-source')),
        'G21G90\nG1Z10\nX20\nG2X30\nG1Z99',
      );
      await tester.ensureVisible(find.byKey(const Key('spatial-parse')));
      await tester.tap(find.byKey(const Key('spatial-parse')));
      await tester.pump();
      expect(scenes.first.disposed, isTrue);
      expect(scenes.last.data.segments.length, 2);
      expect(find.byKey(const Key('spatial-diagnostic')), findsOneWidget);
      final row = find.textContaining('第 3 行 · G1');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('spatial-source-line'))).data,
        '当前源行：3',
      );

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(scenes.every((s) => s.disposed), isTrue);
    });
  }
  testWidgets('leaving during GPU initialization ignores stale completion', (
    tester,
  ) async {
    final pending = Completer<void>();
    late FakeLineScene scene;
    await tester.pumpWidget(
      MaterialApp(
        home: GcodeSpatialPage(
          createScene: (data) => scene = FakeLineScene(data, pending: pending),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    pending.complete();
    await tester.pump();
    expect(scene.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'initialization failure is visible and rebuilding uses a fresh scene',
    (tester) async {
      final pending = Completer<void>();
      final scenes = <FakeLineScene>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeSpatialPage(
            createScene: (data) {
              final scene = FakeLineScene(
                data,
                pending: scenes.isEmpty ? pending : null,
              );
              scenes.add(scene);
              return scene;
            },
          ),
        ),
      );
      pending.completeError(StateError('injected initialization failure'));
      await tester.pump();
      expect(find.textContaining('三维场景不可用'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('spatial-parse')));
      await tester.tap(find.byKey(const Key('spatial-parse')));
      await tester.pumpAndSettle();
      expect(scenes.first.disposed, isTrue);
      expect(scenes.length, 2);
      expect(find.textContaining('三维场景不可用'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(scenes.last.disposed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'parsing supersedes a pending file picker result before reading it',
    (tester) async {
      final picker = _PendingPicker();
      final scenes = <FakeLineScene>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeSpatialPage(
            filePicker: picker,
            createScene: (data) {
              final scene = FakeLineScene(data);
              scenes.add(scene);
              return scene;
            },
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('读取文件'));
      await tester.tap(find.text('读取文件'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('spatial-source')), 'G1 Z7');
      await tester.ensureVisible(find.byKey(const Key('spatial-parse')));
      await tester.tap(find.byKey(const Key('spatial-parse')));
      await tester.pump();
      picker.pending.complete(
        const PickedFile(path: '/no-such-stale-gcode-file.nc'),
      );
      await tester.pumpAndSettle();
      expect(scenes.last.data.segments.single.end.z, 7);
      expect(find.textContaining('文件读取失败'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'picker completion after leaving does not notify disposed state',
    (tester) async {
      final picker = _PendingPicker();
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeSpatialPage(
            filePicker: picker,
            createScene: (data) => FakeLineScene(data),
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('读取文件'));
      await tester.tap(find.text('读取文件'));
      await tester.pumpWidget(const SizedBox());
      picker.pending.completeError(StateError('late picker failure'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
