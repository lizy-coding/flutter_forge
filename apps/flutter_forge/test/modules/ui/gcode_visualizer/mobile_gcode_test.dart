import 'dart:async';
import 'dart:convert';
import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/data/bounded_gcode_reader.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_parser_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_spatial_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_topic_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/widgets/gcode_editor_panel.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/widgets/gcode_document_viewport.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/state/gcode_player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gcode_core/gcode_core.dart'
    show GcodeLoadStage, PlaybackControls;
import 'package:material_ui/material_ui.dart';
import 'support/fake_line_scene.dart';

const _source = 'G1 X3 Y4\nG1 Z2';

class _Document extends PickedFile {
  const _Document(this.bytes)
    : super(path: 'content://private/42', name: 'trace.nc');
  final Stream<List<int>> bytes;
  @override
  Stream<List<int>> openRead(int end) {
    expect(end, maxGcodeFileBytes + 1);
    return bytes;
  }
}

class _Picker implements FilePickerService {
  _Picker(this.files);
  final List<PickedFile?> files;
  @override
  Future<PickedFile?> pickFile({
    List<String> allowedExtensions = const [],
    String? title,
    String? message,
  }) async => files.removeAt(0);
}

_Document _good() => _Document(Stream.value(utf8.encode(_source)));

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 680);
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  test('partial XYZ stays failed after reset and cancelled import', () async {
    final player = GcodePlayerController(
      vsync: const TestVSync(),
      projectSpatial: true,
      filePicker: _Picker([null, _good()]),
    );
    addTearDown(player.dispose);
    player.updateSource('G1 X1\nG2 X2');
    await player.parse();
    expect(player.loadStage, GcodeLoadStage.failed);
    player.reset();
    expect(player.loadStage, GcodeLoadStage.failed);
    await player.pickFilePathAndLoad();
    expect(player.loadStage, GcodeLoadStage.failed);
    expect(player.loadMessage, contains('解析中止'));
    await player.pickFilePathAndLoad();
    expect(player.loadStage, GcodeLoadStage.ready);
    expect(player.loadMessage, isNot(contains('解析中止')));
  });

  testWidgets(
    'projected inspector preserves feed on the original and inherited lines',
    (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        const MaterialApp(home: GcodeTopicPage(advanced: false)),
      );
      await _tap(tester, find.byKey(const Key('gcode-topic-parse')));
      await tester.enterText(
        find.byKey(const Key('gcode-input')),
        'G20 G90 G1 X1 F60\nG91 Z1',
      );
      await _tap(tester, find.text('解析'));
      await _tap(tester, find.text('预览二维刀路'));
      expect(find.text('F 1524 mm/min'), findsOneWidget);
      tester
          .widget<PlaybackControls>(find.byType(PlaybackControls))
          .onSeek(.75);
      await tester.pumpAndSettle();
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('F 1524 mm/min'), findsOneWidget);
    },
  );

  testWidgets(
    'XY projection keeps spatial distance, source lines and pure Z intervals',
    (tester) async {
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        projectSpatial: true,
      );
      addTearDown(player.dispose);
      player.updateSource('G21 G90\nG1 X2\nG1 Z6\nG91\nX2');
      await player.parse();
      expect(player.errorCount, 0);
      expect(player.totalSegments, 3);
      player.seek(.3);
      await tester.pump();
      expect(player.currentSegment!.command.lineNumber, 3);
      expect(player.currentSegmentProgress, closeTo(1 / 6, 1e-8));
      expect(player.canvasProgress, closeTo(7 / 18, 1e-8));
      player.seek(1);
      await tester.pump();
      expect(player.currentSegment!.end.x, 4);
      expect(player.currentSegment!.command.lineNumber, 5);
      player.updateSource('G1 X7\nG2 X9');
      await player.parse();
      expect(player.loadStage, GcodeLoadStage.failed);
      expect(player.loadMessage, contains('解析中止'));
      expect(player.totalSegments, 1);
    },
  );

  testWidgets(
    'default XYZ handoff preserves all motions without legacy parser errors',
    (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        const MaterialApp(home: GcodeTopicPage(advanced: false)),
      );
      await _tap(tester, find.byKey(const Key('gcode-topic-parse')));
      await _tap(tester, find.text('预览二维刀路'));
      GcodeEditorPanel editor() =>
          tester.widget<GcodeEditorPanel>(find.byType(GcodeEditorPanel));
      for (var i = 0; i < 60 && editor().segmentCount == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(editor().hasParsed, isTrue);
      expect(editor().errorCount, 0);
      expect(editor().segmentCount, 17);
      expect(editor().initialText, contains('G21 G90'));
      expect(find.textContaining('XYZ 同源投影'), findsWidgets);
    },
  );
  test(
    '2D reads the selected bytes, rejects overflow, handles cancel and retries',
    () async {
      final picker = _Picker([
        _good(),
        _Document(Stream.value(List.filled(maxGcodeFileBytes + 1, 65))),
        null,
        _good(),
      ]);
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        filePicker: picker,
      );
      addTearDown(player.dispose);
      await player.pickFilePathAndLoad();
      expect(player.source, _source);
      expect(player.loadStage, GcodeLoadStage.ready);
      expect(player.totalSegments, greaterThan(0));
      await player.pickFilePathAndLoad();
      expect(player.loadMessage, contains('1 MiB'));
      expect(player.source, _source);
      expect(player.importRevision, 1);
      await player.pickFilePathAndLoad();
      expect(player.loadMessage, contains('已取消'));
      await player.pickFilePathAndLoad();
      expect(player.loadStage, GcodeLoadStage.ready);
      expect(player.importRevision, 2);
    },
  );

  test(
    'reparsing 2D cancels a stalled document and owns the resulting commands',
    () async {
      final subscribed = Completer<void>();
      final stream = StreamController<List<int>>.broadcast(
        onListen: subscribed.complete,
      );
      addTearDown(stream.close);
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        filePicker: _Picker([_Document(stream.stream)]),
      );
      addTearDown(player.dispose);
      final pending = player.pickFilePathAndLoad();
      await subscribed.future.timeout(const Duration(seconds: 2));
      expect(stream.hasListener, isTrue);
      stream.add([71, 49]);
      player.updateSource('G1 X14');
      await player.parse();
      expect(stream.hasListener, isFalse);
      await pending;
      expect(player.source, 'G1 X14');
      expect(player.linesRead, 1);
      expect(player.importRevision, 0);
    },
  );

  for (final cancel in [true, false]) {
    testWidgets(
      'document replacement stops playback and pending seek on ${cancel ? 'cancel' : 'failure'}',
      (tester) async {
        final subscribed = Completer<void>();
        final bytes = StreamController<List<int>>(
          onListen: subscribed.complete,
        );
        addTearDown(() async {
          if (!bytes.isClosed) await bytes.close();
        });
        final player = GcodePlayerController(
          vsync: const TestVSync(),
          projectSpatial: true,
          filePicker: _Picker([_Document(bytes.stream), _good()]),
        );
        addTearDown(player.dispose);
        player.updateSource('G1 X4\nG1 X8');
        await player.parse();
        player.seek(.2);
        player.play();
        expect(player.isPlaying, isTrue);
        expect(player.progress, .2);
        player.seek(.9);
        final pending = player.pickFilePathAndLoad();
        await subscribed.future;
        expect(player.loadStage, GcodeLoadStage.reading);
        await tester.pump();
        expect((player.isPlaying, player.progress), (false, .2));
        expect(player.currentSegment!.command.lineNumber, 1);

        player.play();
        player.seek(.75);
        await tester.pump();
        expect((player.isPlaying, player.progress), (false, .2));

        if (cancel) {
          player.cancelDocumentRead();
        } else {
          bytes.add([255]);
          await bytes.close();
        }
        await pending;
        expect(bytes.hasListener, isFalse);
        expect(player.loadMessage, contains(cancel ? '已取消读取' : 'UTF-8'));
        await tester.pump(const Duration(milliseconds: 500));
        expect((player.isPlaying, player.progress), (false, .2));
        player.play();
        expect(player.isPlaying, cancel);

        await player.pickFilePathAndLoad();
        expect(player.source, _source);
        expect(player.loadStage, GcodeLoadStage.ready);
        expect((player.isPlaying, player.progress), (false, 0.0));
        player.play();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(player.progress, greaterThan(0));
      },
    );
  }

  testWidgets(
    'parser cancels partial reads and retries a denied document without exposing its URI',
    (tester) async {
      _phone(tester);
      final stream = StreamController<List<int>>.broadcast();
      addTearDown(stream.close);
      final picker = _Picker([
        _Document(stream.stream),
        _Document(
          Stream.value(1).map(
            (_) => throw PlatformException(
              code: 'permission_denied',
              message: 'content://private/42',
            ),
          ),
        ),
        _good(),
      ]);
      await tester.pumpWidget(
        MaterialApp(home: GcodeParserPage(filePicker: picker)),
      );
      await _tap(tester, find.text('读取文件'));
      stream.add(utf8.encode('G1 X99'));
      await tester.pump();
      await _tap(tester, find.text('取消读取'));
      expect(stream.hasListener, isFalse);
      expect(find.text('G1 X99'), findsNothing);
      await _tap(tester, find.text('读取文件'));
      expect(find.textContaining('拒绝'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      await _tap(tester, find.text('读取文件'));
      expect(find.textContaining('2 段 · 路程 7.00 mm'), findsOneWidget);
      expect(find.textContaining('拒绝'), findsNothing);
    },
  );

  testWidgets(
    '3D opens a document and releases the next read on edit or exit',
    (tester) async {
      _phone(tester);
      final edit = StreamController<List<int>>.broadcast();
      final exit = StreamController<List<int>>.broadcast();
      addTearDown(edit.close);
      addTearDown(exit.close);
      final picker = _Picker([
        _good(),
        _Document(edit.stream),
        _Document(exit.stream),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeSpatialPage(
            filePicker: picker,
            createScene: FakeLineScene.new,
          ),
        ),
      );
      await _tap(tester, find.text('读取文件'));
      expect(find.textContaining('2 条空间运动'), findsOneWidget);
      await _tap(tester, find.text('读取文件'));
      expect(edit.hasListener, isTrue);
      await tester.enterText(find.byKey(const Key('spatial-source')), 'G1 X11');
      await tester.pumpAndSettle();
      expect(edit.hasListener, isFalse);
      await _tap(tester, find.text('解析并重建'));
      expect(find.textContaining('路程 11.0 mm'), findsOneWidget);
      await _tap(tester, find.text('读取文件'));
      expect(exit.hasListener, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(exit.hasListener, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile parser hands only a complete source to both previews and preserves it on back',
    (tester) async {
      _phone(tester);
      final scenes = <_TouchScene>[];
      final picker = _Picker([_good()]);
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeTopicPage(
            advanced: false,
            filePicker: picker,
            createScene: (data) {
              final scene = _TouchScene(data);
              scenes.add(scene);
              return scene;
            },
          ),
        ),
      );
      await _tap(tester, find.byKey(const Key('gcode-topic-parse')));
      final input = find.byKey(const Key('gcode-input'));
      final xy = find.text('预览二维刀路');
      final xyz = find.text('预览三维空间');
      await tester.enterText(input, 'G1 X1\nG2 X2');
      await _tap(tester, find.text('解析'));
      expect(xy, findsNothing);
      expect(xyz, findsNothing);
      await _tap(tester, find.text('读取文件'));
      expect(xy, findsOneWidget);
      await _tap(tester, xyz);
      expect(find.text(_source), findsOneWidget);
      final scene = scenes.single;
      expect(scene.data.segments, hasLength(2));
      final canvas = find.byKey(ObjectKey(scene));
      await tester.ensureVisible(canvas);
      await tester.pumpAndSettle();
      await tester.drag(canvas, const Offset(70, 0));
      await tester.pump();
      expect(scene.orbits, greaterThan(0));
      final slider = find.byKey(const Key('spatial-progress'));
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getRect(slider).centerRight - const Offset(3, 0),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Z 2.00 mm · 100%'), findsOneWidget);
      expect(scene.index, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(scene.disposed, isTrue);
      expect(find.text(_source), findsOneWidget);
      await _tap(tester, xy);
      expect(
        tester
            .widget<GcodeEditorPanel>(find.byType(GcodeEditorPanel))
            .initialText,
        _source,
      );
      expect(find.text('输入 G-code 文件路径'), findsNothing);
      int segmentCount() => tester
          .widget<GcodeEditorPanel>(find.byType(GcodeEditorPanel))
          .segmentCount;
      for (var i = 0; i < 60 && segmentCount() == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(segmentCount(), greaterThan(0));
      expect(picker.files, isEmpty);
      await tester.pumpAndSettle();
      if (find.text('重试绘制').evaluate().isNotEmpty) {
        expect(find.textContaining('二维 GPU 绘制不可用'), findsOneWidget);
      } else {
        expect(find.text('双指缩放与平移'), findsOneWidget);
      }
      tester.widget<PlaybackControls>(find.byType(PlaybackControls)).onSeek(.5);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PlaybackControls>(find.byType(PlaybackControls)).progress,
        .5,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(_source), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '2D touch viewport zooms, resets and recovers from a failed render',
    (tester) async {
      _phone(tester);
      late ValueChanged<Object> failRender;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 280,
              child: GcodeDocumentViewport(
                buildCanvas: (report) {
                  failRender = report;
                  return const ColoredBox(color: Color(0xff003344));
                },
              ),
            ),
          ),
        ),
      );
      await _tap(tester, find.text('双指缩放与平移'));
      final viewer = find.byType(InteractiveViewer);
      final transform = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      final center = tester.getCenter(viewer);
      final first = await tester.startGesture(center - const Offset(20, 0));
      final second = await tester.startGesture(center + const Offset(20, 0));
      for (var i = 0; i < 3; i++) {
        await first.moveBy(const Offset(-18, 0));
        await second.moveBy(const Offset(18, 0));
        await tester.pump();
      }
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(transform.value.getMaxScaleOnAxis(), greaterThan(1));
      await _tap(tester, find.text('复位并恢复滚动'));
      expect(transform.value.isIdentity(), isTrue);
      failRender(StateError('private'));
      await tester.pumpAndSettle();
      expect(find.textContaining('private'), findsNothing);
      await _tap(tester, find.text('重试绘制'));
      expect(viewer, findsOneWidget);
    },
  );
}

class _TouchScene extends FakeLineScene {
  _TouchScene(super.data);
  int orbits = 0;
  @override
  void orbit(Offset delta) {
    if (delta.distance > 0) orbits++;
  }
}
