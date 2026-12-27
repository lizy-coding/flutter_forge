import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_topic_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_spatial_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/state/gcode_player_controller.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/state/spatial_playback_controller.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/widgets/gcode_editor_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gcode_core/gcode_core.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_line_scene.dart';

const a = 'G1 X90\nG1 X91\nG1 X92';
const b = '; replacement\nG1 X4\nG1 X8';
const partial = '; interrupted\nG1 X7\nG2 X19';

// The same document handle is reused even though its bytes change.
class _File extends PickedFile {
  const _File(this.text)
    : super(path: 'content://fixture/job.nc', name: 'job.nc');
  final String text;
  @override
  Stream<List<int>> openRead(int end) => Stream.value(utf8.encode(text));
}

class _Picker implements FilePickerService {
  _Picker(this.inputs);
  final List<String> inputs;
  @override
  Future<PickedFile?> pickFile({
    List<String> allowedExtensions = const [],
    String? title,
    String? message,
  }) async => inputs.isEmpty ? null : _File(inputs.removeAt(0));
}

class _Scene extends FakeLineScene {
  _Scene(super.data, {super.pending});
  int positions = 0;
  int views = 0;
  (int, int) get activity => (positions, views);
  @override
  Widget buildView() {
    views++;
    return super.buildView();
  }

  @override
  void setPosition(int segmentIndex, double fraction) {
    positions++;
    super.setPosition(segmentIndex, fraction);
  }
}

// Exercise the native-path branch without touching the host filesystem.
class _VersionedFile implements File {
  _VersionedFile(this.path, this.bytes);
  @override
  final String path;
  final Stream<List<int>> bytes;
  @override
  Future<int> length() async => 64;
  @override
  Stream<List<int>> openRead([int? start, int? end]) => bytes;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

GcodeLoadSnapshot _ready(String source) {
  final parsed = GcodeParser().parse(source);
  return GcodeLoadSnapshot(
    stage: GcodeLoadStage.ready,
    commands: parsed.commands,
    errors: parsed.errors,
    segments: ToolpathBuilder.build(parsed.commands),
    linesRead: source.split('\n').length,
    message: 'loaded $source',
  );
}

void main() {
  testWidgets('native path read cannot queue a seek into the replacement', (
    tester,
  ) async {
    final subscribed = Completer<void>();
    final bytes = StreamController<List<int>>(onListen: subscribed.complete);
    final player = GcodePlayerController(
      vsync: const TestVSync(),
      projectSpatial: true,
    );
    addTearDown(player.dispose);
    player.updateSource(a);
    await player.parse();
    final loading = IOOverrides.runZoned(
      () => player.loadFilePath('job.nc'),
      createFile: (name) => _VersionedFile(name, bytes.stream),
    );
    await subscribed.future;
    expect(player.loadStage, GcodeLoadStage.reading);
    player.seek(.75);
    await tester.pump();
    bytes.add(utf8.encode(b));
    await bytes.close();
    await loading;
    expect(player.source, b);
    expect(player.progress, 0);
    expect(player.currentSegment!.command.lineNumber, 2);
    player.seek(.75);
    await tester.pump();
    expect(player.currentSegment!.command.lineNumber, 3);
  });

  test(
    'native path B retains projection and its own diagnostic after late A failure',
    () async {
      const path = 'job.nc';
      const modal = 'G21 G90\nG1 X4\nG91\nX6';
      final subscribed = Completer<void>();
      final stalled = StreamController<List<int>>(
        onListen: subscribed.complete,
      );
      Stream<List<int>> contents = stalled.stream;
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        projectSpatial: true,
        loadSnapshots: (reader) =>
            Stream.value(_ready((reader as StringGcodeLineReader).source)),
      );
      addTearDown(player.dispose);
      await IOOverrides.runZoned(() async {
        final old = player.loadFilePath(path);
        await subscribed.future;
        stalled.add(utf8.encode(a));
        contents = Stream.value(utf8.encode(modal));
        await player.loadFilePath(path);
        expect(stalled.hasListener, isFalse);
        stalled.addError(StateError('late A failure'));
        await stalled.close();
        await old;
        expect(player.source, modal);
        expect(player.segments.last.end.x, 10);
        expect(player.segments.last.command.lineNumber, 4);
        expect(player.errorCount, 0);
        expect(player.importRevision, 1);
        expect(player.loadStage, GcodeLoadStage.ready);
        contents = Stream.value(utf8.encode(partial));
        await player.loadFilePath(path);
        expect(player.loadStage, GcodeLoadStage.failed);
        expect(player.loadMessage, contains('第 3 行'));
        expect(player.currentSegment!.command.lineNumber, 2);
        expect(player.isPlaying, isFalse);
        contents = Stream.value([255]);
        await player.loadFilePath(path);
        expect(player.loadMessage, contains('UTF-8'));
        expect(player.source, partial);
        expect(player.loadStage, GcodeLoadStage.failed);
      }, createFile: (name) => _VersionedFile(name, contents));
    },
  );

  testWidgets(
    'a failed streamed prefix stays failed after a cancelled replacement',
    (tester) async {
      final picker = _Picker([]);
      final stream = StreamController<GcodeLoadSnapshot>();
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        filePicker: picker,
        loadSnapshots: (reader) => stream.stream,
      );
      addTearDown(player.dispose);
      final load = player.parse();
      final prefix = _ready(a);
      stream.add(
        GcodeLoadSnapshot(
          stage: GcodeLoadStage.failed,
          commands: prefix.commands,
          errors: prefix.errors,
          segments: prefix.segments,
          linesRead: 3,
          message: 'fixture: parse interrupted',
        ),
      );
      await stream.close();
      await load;
      expect(player.loadStage, GcodeLoadStage.failed);
      await player.pickFilePathAndLoad();
      player.play();
      expect(player.loadStage, GcodeLoadStage.failed);
      expect(player.loadMessage, contains('parse interrupted'));
      expect(player.isPlaying, isFalse);
    },
  );

  testWidgets(
    'retired parser previews cannot navigate unparsed edits or a later document',
    (tester) async {
      final picker = _Picker([a, b]);
      await tester.pumpWidget(
        MaterialApp(home: GcodeTopicPage(advanced: false, filePicker: picker)),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const Key('gcode-topic-parse')));
      await tap(find.text('读取文件'));
      final openA = tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '预览二维刀路'))
          .onPressed!;
      await tester.enterText(find.byKey(const Key('gcode-input')), partial);
      await tester.pump();
      openA();
      await tester.pumpAndSettle();
      expect(find.byType(GcodeEditorPanel), findsNothing);
      await tap(find.text('读取文件'));
      openA();
      await tester.pumpAndSettle();
      expect(find.byType(GcodeEditorPanel), findsNothing);
      expect(find.text(b), findsOneWidget);
      await tap(find.text('预览二维刀路'));
      expect(
        tester
            .widget<GcodeEditorPanel>(find.byType(GcodeEditorPanel))
            .initialText,
        b,
      );
    },
  );

  testWidgets(
    'XYZ interrupted prefix permits inspection but not timed playback',
    (tester) async {
      final controller = SpatialPlaybackController(
        vsync: const TestVSync(),
        initialSource: a,
      );
      addTearDown(controller.dispose);
      controller.play();
      await tester.pump();
      controller.load(partial);
      expect(controller.playing, isFalse);
      controller.seek(.5);
      expect(controller.activeLine.value, 2);
      controller.reset();
      controller.play();
      expect(controller.playing, isFalse);
      expect(controller.program.diagnostic, contains('第 3 行'));
      controller.load(b);
      controller.play();
      expect(controller.playing, isTrue);
    },
  );

  testWidgets(
    'same path B can replace A during parsing before A finishes cancelling',
    (tester) async {
      final cleanup = Completer<void>();
      final old = StreamController<GcodeLoadSnapshot>(
        onCancel: () => cleanup.future,
      );
      final picker = _Picker([a, b]);
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        filePicker: picker,
        loadSnapshots: (reader) {
          final text = (reader as StringGcodeLineReader).source;
          return text == a ? old.stream : Stream.value(_ready(text));
        },
      );
      var changes = 0;
      player.addListener(() => changes++);
      try {
        final first = player.pickFilePathAndLoad();
        await tester.pump();
        expect(old.hasListener, isTrue);
        player.seek(.9);
        final second = player.pickFilePathAndLoad();
        await tester.pump();
        expect(player.source, b);
        expect(player.importRevision, 2);
        expect(old.hasListener, isFalse);
        expect(player.progress, 0);
        expect(player.currentCommandIndex, 0);
        expect(player.currentSegment!.command.lineNumber, 2);
        player.seek(.75);
        await tester.pump();
        final before = changes;
        old.add(_ready(a));
        old.addError(StateError('late A'));
        cleanup.complete();
        await tester.pump();
        await Future.wait([first, second]);
        expect(changes, before);
        expect(player.loadMessage, 'loaded $b');
        expect(player.currentSegment!.command.rawLine, 'G1 X8');
        expect(player.currentSegment!.command.lineNumber, 3);
        expect(player.currentCommandIndex, 1);
        expect(player.progress, .75);
        expect(player.isPlaying, isFalse);
      } finally {
        player.dispose();
        if (!cleanup.isCompleted) cleanup.complete();
        unawaited(old.close());
      }
    },
  );

  testWidgets(
    'interrupted projection cannot play after replacement, reset or a queued seek',
    (tester) async {
      final player = GcodePlayerController(
        vsync: const TestVSync(),
        projectSpatial: true,
      );
      addTearDown(player.dispose);
      player.updateSource(a);
      final first = player.parse();
      player.seek(.9);
      player.updateSource(partial);
      final second = player.parse();
      await tester.pump();
      await Future.wait([first, second]);
      expect(player.currentSegment!.command.lineNumber, 2);
      expect(player.loadMessage, contains('第 3 行'));
      expect(player.progress, 0);
      player.reset();
      player.play();
      expect(player.loadStage, GcodeLoadStage.failed);
      expect(player.isPlaying, isFalse);
      player.updateSource(b);
      final next = player.parse();
      await tester.pump();
      await next;
      expect(player.loadMessage, isNot(contains('解析中止')));
      player.play();
      expect(player.isPlaying, isTrue);
    },
  );

  testWidgets(
    'parser to XYZ and XY isolates same-path replacement, late scenes and reentry',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 850);
      addTearDown(tester.view.reset);
      final requests = _Picker([a, b, b]);
      final initA = Completer<void>();
      final initOnExit = Completer<void>();
      final scenes = <_Scene>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeTopicPage(
            advanced: false,
            filePicker: requests,
            createScene: (data) {
              final scene = _Scene(
                data,
                pending: switch (scenes.length) {
                  0 => initA,
                  2 => initOnExit,
                  _ => null,
                },
              );
              scenes.add(scene);
              return scene;
            },
          ),
        ),
      );
      Future<void> advance() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
      }

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pump();
        await tester.tap(f.hitTestable());
        await advance();
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      final xyz = find.text('预览三维空间');
      final xy = find.text('预览二维刀路');
      final read = find.text('读取文件');
      final anchor = find.byKey(const Key('spatial-source-line'));
      await tap(find.byKey(const Key('gcode-topic-parse')));
      await tap(read);
      await tap(xyz);
      final old = scenes.single;
      final row = find.widgetWithText(TextButton, '第 2 行 · G1 进给 → Z 0.0');
      final oldTap = tester.widget<TextButton>(row).onPressed!;
      final oldSeek = tester
          .widget<Slider>(find.byKey(const Key('spatial-progress')))
          .onChanged!;
      await tap(
        find.descendant(of: find.byType(GcodeSpatialPage), matching: read),
      );
      expect(old.disposed, isTrue);
      expect(find.text(b), findsOneWidget);
      final oldCount = old.activity;
      final current = scenes.last;
      final updates = current.positions;
      initA.completeError(StateError('late A'));
      await tester.pump();
      expect(find.textContaining('late A'), findsNothing);
      expect(old.activity, oldCount);
      expect(current.positions, updates);
      final slider = find.byKey(const Key('spatial-progress'));
      expect(tester.widget<Text>(anchor).data, '当前源行：2');
      oldTap();
      oldSeek(.75);
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, 0);
      expect(tester.widget<Text>(anchor).data, '当前源行：2');
      tester.widget<Slider>(slider).onChanged!(1);
      await tester.pump();
      expect(tester.widget<Text>(anchor).data, '当前源行：3');
      await back();
      expect(current.disposed, isTrue);
      final disposedCount = current.activity;
      oldTap();
      oldSeek(.8);
      expect(current.activity, disposedCount);
      expect(find.text(a), findsOneWidget);
      await tap(xyz);
      final closing = scenes.last;
      await back();
      expect(closing.disposed, isTrue);
      final calls = closing.activity;
      await tap(xy);
      await tester.pumpAndSettle();
      final editor = tester.widget<GcodeEditorPanel>(
        find.byType(GcodeEditorPanel),
      );
      expect(editor.initialText, a);
      expect(editor.segmentCount, 3);
      expect(editor.errorCount, 0);
      expect(
        tester.widget<PlaybackControls>(find.byType(PlaybackControls)).progress,
        0,
      );
      final queuedPlay = tester
          .widget<PlaybackControls>(find.byType(PlaybackControls))
          .onPlay;
      final queuedSeek = tester
          .widget<PlaybackControls>(find.byType(PlaybackControls))
          .onSeek;
      final panel = tester.state<GcodeEditorPanelState>(
        find.byType(GcodeEditorPanel),
      );
      panel.text = b;
      editor.onParse();
      await tester.pumpAndSettle();
      queuedSeek(.8);
      queuedPlay();
      await tester.pump();
      final replaced = tester.widget<PlaybackControls>(
        find.byType(PlaybackControls),
      );
      expect(replaced.isPlaying, isFalse);
      expect(replaced.progress, 0);
      expect(
        tester
            .widget<GcodeEditorPanel>(find.byType(GcodeEditorPanel))
            .segmentCount,
        2,
      );
      await back();
      await tap(read);
      await tap(xyz);
      initOnExit.complete();
      await tester.pump();
      expect(closing.activity, calls);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('spatial-source')))
            .controller!
            .text,
        b,
      );
      expect(tester.widget<Text>(anchor).data, '当前源行：2');
      expect(tester.widget<Slider>(slider).value, 0);
      await back();
      expect(scenes.every((s) => s.disposed), isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
