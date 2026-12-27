import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/shared/learning/learning_slider.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:genui/genui.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_session.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_workbench_page.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/workbench_protocol.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/workbench_source.dart';

class ControlledSource implements WorkbenchSource {
  final tokens = <CancelToken>[];
  final streams = <StreamController<String>>[];
  final requests = <WorkbenchRequest>[];
  @override
  String get label => '测试传输';
  @override
  bool get isReplay => false;
  @override
  Stream<String> generate(WorkbenchRequest request, CancelToken cancelToken) {
    tokens.add(cancelToken);
    requests.add(request);
    final stream = StreamController<String>();
    streams.add(stream);
    return stream.stream;
  }

  @override
  void dispose() {}
}

void main() {
  testWidgets(
    'T2-10 idle timeout cancels the producer and isolates the next generation',
    (tester) async {
      final source = ControlledSource();
      final session = GenuiSession(source: source);
      addTearDown(() {
        session.dispose();
        for (final controller in source.streams) {
          unawaited(controller.close());
        }
      });
      var finished = false;
      unawaited(session.submit('first').then((_) => finished = true));
      final old = source.streams.single;
      await tester.pump();
      expect(old.hasListener, isTrue);
      await tester.pump(session.generationTimeout);
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        finished,
        isTrue,
        reason:
            'must settle without EOF at the idle deadline; busy=${session.busy}, token=${source.tokens.single.isCancelled}, listener=${old.hasListener}, error=${session.error}',
      );
      expect(session.error, contains('超时'));
      expect(old.hasListener, isFalse);
      expect(source.tokens.single.isCancelled, isTrue);
      await tester.runAsync(() async {
        final next = session.submit('next');
        old.addError(StateError('late'));
        unawaited(old.close());
        for (final message in initialMessages()) {
          source.streams.last.add('${jsonEncode(message)}\n');
        }
        await source.streams.last.close();
        await next.timeout(const Duration(seconds: 2));
      });
      expect(tester.takeException(), isNull);
      expect(session.error, isNull);
      expect(session.hasExperiment, isTrue);
      expect(source.tokens.last.isCancelled, isFalse);
    },
  );

  test(
    'T2-09 changed measurement supersedes an explanation already in flight',
    () async {
      final session = GenuiSession();
      addTearDown(session.dispose);
      final port = session.attachPort();
      await session.submit('松约束');
      final first = session.revision;
      session.observe(first, 120, 60);
      final source = ControlledSource();
      session.setSource(source);
      final old = session.submit('解释当前结果');
      expect(source.requests.single.snapshot['actualWidth'], 120);
      session.observe(first, 112, 60);
      String note(String text) =>
          '${jsonEncode(envelope('updateComponents', {
            'components': [
              {'id': 'intro', 'component': 'Note', 'text': text},
            ],
          }))}\n';
      source.streams.single.add(note('old measurement 120'));
      await source.streams.single.close();
      await old;
      expect(session.explanationRevision, isNull);
      expect(session.records.join(), isNot(contains('old measurement 120')));
      expect(session.error, contains('重新解释'));
      expect(session.revision, greaterThan(first));
      expect(port.samples.map((s) => s.observation!.values['actualWidth']), [
        120,
        112,
      ]);
      session.observe(first, 120, 60);
      final revision = session.revision;
      final current = session.submit('解释当前结果');
      expect(source.requests.last.snapshot['actualWidth'], 112);
      session.observe(revision, 112, 60);
      source.streams.last.add(note('current measurement 112'));
      await source.streams.last.close();
      await current;
      expect(session.revision, revision);
      expect(session.explanationRevision, revision);
      expect(session.error, isNull);
      expect(session.records.join(), contains('current measurement 112'));
    },
  );

  test(
    'a new request keeps the Note id without resending an obsolete measurement',
    () async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      await s.submit('紧约束');
      s.observe(s.revision, 240, 60);
      await s.submit('解释当前结果');
      String noteText() =>
          s
                  .buildRequest('解释当前结果')
                  .components
                  .singleWhere((c) => c['id'] == 'intro')['text']
              as String;
      expect(noteText(), contains('240.0'));
      s.updateParameter('tight', false);
      s.observe(s.revision, 120, 60);
      expect(noteText(), isNot(contains('240.0')));
      expect(s.records.join(), contains('240.0'));
      await s.submit('解释当前结果');
      expect(noteText(), contains('120.0'));
    },
  );

  test('T2-09 fixed replay never explains an unmeasured surface', () async {
    final session = GenuiSession();
    addTearDown(session.dispose);
    await session.submit('解释当前结果');
    expect(session.hasSurface, isFalse);
    expect(session.error, contains('观测'));
    expect(session.explanationRevision, isNull);
    await session.submit('松约束');
    session.observe(session.revision, 120, 60);
    await session.submit('解释当前结果');
    expect(session.explanationRevision, session.revision);
  });

  test(
    'T2-09 an explanation cannot change the input it claims to explain',
    () async {
      final session = GenuiSession();
      addTearDown(session.dispose);
      await session.submit('松约束');
      final revision = session.revision;
      session.observe(revision, 120, 60);
      final source = ControlledSource();
      session.setSource(source);
      final pending = session.submit('解释当前结果');
      source.streams.single.add(
        '${jsonEncode(envelope("updateDataModel", {"path": "/tight", "value": true}))}\n',
      );
      await source.streams.single.close();
      await pending;
      expect(session.value('tight'), isFalse);
      expect(session.revision, revision);
      expect(session.explanationRevision, isNull);
      expect(session.error, contains('解释'));
    },
  );

  test(
    'replay uses official parser and preserves parameters across follow-ups',
    () async {
      final session = GenuiSession();
      addTearDown(session.dispose);
      await session.submit('为什么设置宽度却没有生效？');
      expect(session.error, isNull);
      expect(session.hasSurface, isTrue);
      expect(
        session.controller
            .contextFor(workbenchSurfaceId)
            .definition
            .value!
            .components,
        contains('preview'),
      );
      session.updateParameter('requestedWidth', 190.0);
      session.observe(session.revision, 190, 60);
      await session.submit('换成紧约束看看');
      expect(session.error, isNull);
      expect(session.value('tight'), isTrue);
      expect(session.value('requestedWidth'), 190.0);
      expect(session.observationReady, isFalse);
      session.observe(session.revision, 240, 60);
      await session.submit('解释当前结果');
      expect(session.error, isNull);
      expect(session.explanationRevision, session.revision);
      session.updateParameter('parentWidth', 210);
      expect(session.explanationStale, isTrue);
      expect(
        () => session.updateParameter('parentWidth', double.infinity),
        throwsFormatException,
      );
      expect(
        () => session.updateParameter('arbitrary', 80),
        throwsFormatException,
      );
      session.reset();
      expect(session.hasSurface, isFalse);
      expect(session.records, isEmpty);
    },
  );

  test(
    'reset ignores delayed response; new request and disposal are independent',
    () async {
      final source = ControlledSource();
      final session = GenuiSession(source: source);
      final old = session.submit('first');
      session.reset();
      final current = session.submit('second');
      for (final message in initialMessages()) {
        source.streams[0].add('${jsonEncode(message)}\n');
        source.streams[1].add('${jsonEncode(message)}\n');
      }
      await source.streams[0].close();
      await source.streams[1].close();
      await Future.wait([old, current]);
      expect(session.hasSurface, isTrue);
      expect(session.lastPrompt, 'second');
      session.observe(session.revision, 120, 60);
      final pending = session.submit('third');
      session.dispose();
      source.streams.last.add('${jsonEncode(initialMessages().first)}\n');
      await source.streams.last.close();
      await pending;
    },
  );

  test(
    'cyclic references, unknown components and invalid state are rejected',
    () {
      expect(
        () => validateComponents([
          {
            'id': 'root',
            'component': 'LabColumn',
            'children': ['root'],
          },
        ], {}),
        throwsFormatException,
      );
      expect(
        () => validateComponents([
          {'id': 'root', 'component': 'WebView'},
        ], {}),
        throwsFormatException,
      );
      expect(
        () => validateComponents([
          {
            'id': 'root',
            'component': 'LabColumn',
            'children': ['missing'],
          },
        ], {}),
        throwsFormatException,
      );
      expect(
        () => validateExperimentValue('tight', 'yes'),
        throwsFormatException,
      );
    },
  );

  test('malformed versioned messages are caught by the SDK parser', () async {
    final source = ControlledSource();
    final session = GenuiSession(source: source);
    final pending = session.submit('generate');
    source.streams.single.add('{"version":"v0.8","createSurface":{}}');
    await source.streams.single.close();
    await pending;
    expect(session.error, isNotNull);
    expect(session.hasSurface, isFalse);
    expect(session.busy, isFalse);
    session.dispose();
  });

  testWidgets(
    'SDK Surface renders real layout and generated action returns current snapshot',
    (tester) async {
      final session = GenuiSession();
      await tester.runAsync(() => session.submit('为什么设置宽度却没有生效？'));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ColoredBox(
              color: Colors.white,
              child: GenuiWorkbenchPage(session: session),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Surface), findsOneWidget);
      expect(session.actualWidth, 120);
      final slider = tester.widget<LearningSlider>(
        find.byKey(const ValueKey('genui-requestedWidth')),
      );
      slider.onChanged!(280);
      await tester.pumpAndSettle();
      expect(session.actualWidth, 240);
      final explain = find.text('解释当前结果');
      await tester.ensureVisible(explain);
      await tester.tap(explain);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      for (var i = 0; i < 20 && session.busy; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(
        session.busy,
        isFalse,
        reason: '${session.error}\n${session.records.join('\n')}',
      );
      await tester.pumpAndSettle();
      expect(session.error, isNull);
      expect(
        session.records.any(
          (record) =>
              record.startsWith('事件') &&
              record.contains('"requestedWidth":280.0') &&
              record.contains('"actualWidth":240.0'),
        ),
        isTrue,
      );
      expect(session.explanationRevision, session.revision);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets('observation transcript keeps machine dump out of semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final session = GenuiSession();
    await tester.runAsync(() => session.submit('为什么设置宽度却没有生效？'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GenuiWorkbenchPage(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('观察生成过程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('观察生成过程'));
    await tester.pumpAndSettle();
    // 可见内容不变：快照 JSON 仍渲染在页面上。
    expect(find.textContaining('状态 · {'), findsOneWidget);
    // 语义树上：机器 JSON 不暴露；转写文本（走 value 属性）仍可达。
    String semanticsText(SemanticsNode node) {
      final buffer = StringBuffer();
      bool visit(SemanticsNode current) {
        final data = current.getSemanticsData();
        buffer
          ..write(data.label)
          ..write(' ')
          ..write(data.value);
        current.visitChildren(visit);
        return true;
      }

      visit(node);
      return buffer.toString();
    }

    // rootPipelineOwner 上不挂语义 owner；从根 RenderObject 的已构建语义节点取树根。
    final root = tester.binding.renderViews.first.debugSemantics;
    expect(root, isNotNull, reason: 'ensureSemantics 后语义树应存在');
    final treeText = semanticsText(root!);
    expect(treeText, isNot(contains('状态 · {')));
    expect(treeText, contains('请求 · '));
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
    semantics.dispose();
  });

  testWidgets('360dp and large text can reach controls without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = GenuiSession();
    await tester.runAsync(() => session.submit('换成紧约束看看'));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(body: GenuiWorkbenchPage(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('解释当前结果'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(session.actualWidth, 240);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
