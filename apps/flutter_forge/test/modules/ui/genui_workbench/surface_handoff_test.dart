import 'dart:async';
import 'dart:convert';

import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_session.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_workbench_page.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/workbench_protocol.dart';
import 'package:flutter_forge_app/shared/learning/learning_slider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genui/genui.dart';
import 'package:material_ui/material_ui.dart';

import 'genui_workbench_test.dart' show ControlledSource;

Future<GenuiSession> _create(
  WidgetTester tester, {
  ControlledSource? source,
}) async {
  final s = GenuiSession();
  addTearDown(() {
    s.dispose();
    if (source != null) {
      for (final stream in source.streams) {
        unawaited(stream.close());
      }
    }
  });
  await tester.runAsync(() => s.submit('松约束'));
  if (source != null) s.setSource(source);
  return s;
}

Future<void> _mount(WidgetTester tester, GenuiSession s) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: GenuiWorkbenchPage(session: s)),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(Surface), findsOneWidget);
  expect(s.observationReady, isTrue);
}

LearningSlider _slider(WidgetTester tester) => tester.widget<LearningSlider>(
  find.byKey(const ValueKey('genui-requestedWidth')),
);
ChoiceChip _mode(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));
VoidCallback _explain(WidgetTester tester) => tester
    .widget<FilledButton>(
      find.ancestor(
        of: find.text('解释当前结果'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    )
    .onPressed!;
VoidCallback _sample(WidgetTester tester) => tester
    .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '换成紧约束看看'))
    .onPressed!;
VoidCallback _action(WidgetTester tester, String label) => tester
    .widget<TextButton>(find.widgetWithText(TextButton, label))
    .onPressed!;
String _note(Object text, {String id = 'intro'}) =>
    '${jsonEncode(envelope('updateComponents', {
      'components': [
        {'id': id, 'component': 'Note', 'text': text},
      ],
    }))}\n';

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  expect(tester.takeException(), isNull);
}

Future<GenuiSession> _replaceNote(
  WidgetTester tester,
  ControlledSource source, {
  bool withNote = true,
}) async {
  // Keep the SDK subscription and parser in the same async zone as setup.
  final s = (await tester.runAsync(() async {
    final session = GenuiSession();
    await session.submit('松约束');
    session.setSource(source);
    return session;
  }))!;
  addTearDown(s.dispose);
  await _mount(tester, s);
  // A partial update retains intro in the SDK, outside the rendered tree.
  await tester.runAsync(() async {
    final pending = s.submit('替换约束说明');
    final message = envelope('updateComponents', {
      'components': [
        {
          'id': 'root',
          'component': 'LabColumn',
          'children': [
            'header',
            'child',
            'mode',
            'preview',
            'result',
            'explain',
          ],
        },
        {
          'id': 'header',
          'component': 'LabColumn',
          'children': [if (withNote) 'summary'],
        },
        if (withNote) {'id': 'summary', 'component': 'Note', 'text': '等待本轮解释'},
      ],
    });
    source.streams.single.add('${jsonEncode(message)}\n');
    await source.streams.single.close();
    await pending;
  });
  await tester.pumpAndSettle();
  expect(s.error, isNull);
  expect(find.text('等待本轮解释'), withNote ? findsOneWidget : findsNothing);
  expect(s.actualWidth, 120);
  return s;
}

Future<void> _finishExplanation(
  WidgetTester tester,
  GenuiSession session, {
  ControlledSource? source,
  String? response,
}) async {
  final send = _explain(tester);
  await tester.runAsync(() async {
    final finished = Completer<void>();
    void check() {
      if (session.lastPrompt != '解释当前结果' || finished.isCompleted) return;
      if (!session.busy) {
        finished.complete();
      } else if (source != null && !source.streams.last.isClosed) {
        source.streams.last.add(response ?? _note('错误的归属'));
        unawaited(source.streams.last.close());
      }
    }

    session.addListener(check);
    try {
      send();
      await finished.future.timeout(const Duration(seconds: 2));
    } finally {
      session.removeListener(check);
    }
  });
  await tester.pumpAndSettle();
}

void _expectReplayWidth(GenuiSession session, double expected) {
  // Web prints integral doubles without a trailing ".0".
  expect(session.actualWidth, expected);
  expect(find.textContaining('当前 Flutter 实际宽度：$expected dp。'), findsOneWidget);
}

void main() {
  testWidgets('a blank explanation cannot erase the visible note', (
    tester,
  ) async {
    final source = ControlledSource();
    final s = await _replaceNote(tester, source);
    await _finishExplanation(
      tester,
      s,
      source: source,
      response: _note(' \t ', id: 'summary'),
    );
    expect(s.explanationRevision, isNull);
    expect(s.error, contains('解释'));
    expect(find.text('等待本轮解释'), findsOneWidget);
    await _finishExplanation(
      tester,
      s,
      source: source,
      response: _note('当前实测为 120 dp', id: 'summary'),
    );
    expect(s.error, isNull);
    expect(s.explanationRevision, s.revision);
    expect(find.text('当前实测为 120 dp'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets(
    'replay explains the visible nested Note after a source handoff',
    (tester) async {
      final s = await _replaceNote(tester, ControlledSource());
      final owner = s.dataModel;
      _action(tester, '切换固定回放')();
      await tester.pumpAndSettle();
      await _finishExplanation(tester, s);
      expect(s.error, isNull);
      expect(s.explanationRevision, s.revision);
      _expectReplayWidth(s, 120);
      expect(find.text('等待本轮解释'), findsNothing);
      _mode(tester, '紧约束').onSelected!(true);
      await tester.pumpAndSettle();
      expect(s.explanationStale, isTrue);
      expect(find.textContaining('上一条解释已过期'), findsOneWidget);
      await _finishExplanation(tester, s);
      expect(s.dataModel, same(owner));
      expect(s.explanationRevision, s.revision);
      _expectReplayWidth(s, 240);
      await _leave(tester);
    },
  );

  testWidgets(
    'an explanation targeting a detached Note cannot report success',
    (tester) async {
      final source = ControlledSource();
      final s = await _replaceNote(tester, source);
      await _finishExplanation(tester, s, source: source);
      expect(source.requests, hasLength(2));
      expect(source.requests.last.snapshot, s.snapshot);
      expect(s.busy, isFalse);
      expect(s.explanationRevision, isNull);
      expect(s.error, contains('解释'));
      expect(find.text('等待本轮解释'), findsOneWidget);
      expect(find.textContaining('Flutter 实际尺寸：120 × 60'), findsOneWidget);
      await _leave(tester);
    },
  );

  testWidgets(
    'replay without a visible Note keeps controls usable and recovers on reset',
    (tester) async {
      final s = await _replaceNote(tester, ControlledSource(), withNote: false);
      _action(tester, '切换固定回放')();
      await tester.pumpAndSettle();
      final measured = s.snapshot;
      await _finishExplanation(tester, s);
      expect(s.explanationRevision, isNull);
      expect(s.snapshot, measured);
      expect(s.error, contains('重开工作区'));
      expect(find.text(s.error!), findsOneWidget);
      _slider(tester).onChanged!(180);
      await tester.pumpAndSettle();
      expect(s.actualWidth, 180);
      await tester.runAsync(() => s.submit('换成紧约束看看'));
      await tester.pumpAndSettle();
      expect(s.error, isNull);
      expect(s.value('requestedWidth'), 180);
      expect(s.actualWidth, 240);
      _action(tester, '重开工作区')();
      await tester.pumpAndSettle();
      expect(find.byType(Surface), findsNothing);
      await tester.runAsync(() => s.submit('松约束'));
      await tester.pumpAndSettle();
      await _finishExplanation(tester, s);
      expect(s.error, isNull);
      expect(s.explanationRevision, s.revision);
      _expectReplayWidth(s, 120);
      await _leave(tester);
    },
  );

  testWidgets(
    'pointer held across a mode change cannot continue writing the replacement layout',
    (tester) async {
      final s = await _create(tester);
      await _mount(tester, s);
      final slider = find.byKey(const ValueKey('genui-requestedWidth'));
      await Scrollable.ensureVisible(tester.element(slider), alignment: .5);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(slider);
      final drag = await tester.startGesture(
        bounds.centerLeft + Offset(bounds.width * .27, 0),
      );
      await drag.moveBy(const Offset(45, 0));
      await tester.pump();
      await drag.moveBy(const Offset(25, 0));
      await tester.pumpAndSettle();
      expect(s.value('requestedWidth'), isNot(120));
      _mode(tester, '紧约束').onSelected!(true);
      await tester.pumpAndSettle();
      final before = s.snapshot;
      await drag.moveBy(const Offset(75, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(s.snapshot, before);
      await tester.drag(slider, const Offset(-60, 0));
      await tester.pumpAndSettle();
      expect(s.value('requestedWidth'), isNot(before['requestedWidth']));
      expect(s.actualWidth, 240);
      await _leave(tester);
    },
  );

  testWidgets(
    'one uninterrupted SDK drag keeps all samples before the next frame',
    (tester) async {
      final s = await _create(tester);
      await _mount(tester, s);
      final slider = _slider(tester);
      slider.onChangeStart!(120);
      slider.onChanged!(150);
      slider.onChanged!(180);
      slider.onChangeEnd?.call(180);
      slider.onChanged!(70);
      await tester.pumpAndSettle();
      expect(s.actualWidth, 180);
      final revision = s.revision;
      slider.onChanged!(70);
      await tester.pumpAndSettle();
      expect(s.revision, revision);
      expect(s.actualWidth, 180);
      await _leave(tester);
    },
  );

  testWidgets(
    'SDK format failure keeps the measured surface, retry uses the current observation',
    (tester) async {
      final source = ControlledSource();
      final s = await _create(tester, source: source);
      await _mount(tester, s);
      final owner = s.dataModel;
      _explain(tester)();
      await tester.pump();
      expect(source.requests.single.snapshot['actualWidth'], 120);
      source.streams.single.add(_note(7));
      unawaited(source.streams.single.close());
      await tester.pump();
      await tester.pump();
      expect(s.busy, isFalse);
      await tester.pumpAndSettle();
      expect(s.error, isNotNull);
      expect(find.text(s.error!), findsOneWidget);
      expect(find.textContaining('Flutter 实际尺寸：120 × 60'), findsOneWidget);
      final retry = _action(tester, '重试');
      _mode(tester, '紧约束').onSelected!(true);
      await tester.pumpAndSettle();
      retry();
      await tester.pump();
      expect(source.requests, hasLength(1));
      final retryCurrent = _action(tester, '重试');
      await tester.runAsync(() async {
        final finished = Completer<void>();
        void check() {
          if (!s.busy && !finished.isCompleted) finished.complete();
        }

        s.addListener(check);
        try {
          retryCurrent();
          source.streams.last.add(_note('current 240'));
          await source.streams.last.close();
          await finished.future.timeout(const Duration(seconds: 2));
        } finally {
          s.removeListener(check);
        }
      });
      final request = source.requests.last;
      expect(request.prompt, '解释当前结果');
      expect(request.snapshot, s.snapshot);
      expect(request.snapshot['actualWidth'], 240);
      expect(s.busy, isFalse);
      await tester.pumpAndSettle();
      expect(s.dataModel, same(owner));
      expect(s.explanationRevision, s.revision);
      expect(s.error, isNull);
      expect(find.text('current 240'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      await _leave(tester);
    },
  );

  testWidgets(
    'session replacement cancels A and a queued B action cannot cross a revision or reentry',
    (tester) async {
      final oldSource = ControlledSource();
      final source = ControlledSource();
      final a = await _create(tester, source: oldSource);
      final b = await _create(tester, source: source);
      await _mount(tester, a);
      final old = _explain(tester);
      final slider = _slider(tester);
      _sample(tester)();
      await tester.pump();
      await _mount(tester, b);
      expect(oldSource.tokens.single.isCancelled, isTrue);
      oldSource.streams.single.add(_note('late from A'));
      old();
      slider.onChanged!(60);
      await tester.pumpAndSettle();
      expect(source.requests, isEmpty);
      expect(find.text('late from A'), findsNothing);
      _slider(tester).onChanged!(170);
      await tester.pumpAndSettle();
      final explainB = _explain(tester);
      explainB();
      b.updateParameter('requestedWidth', 200);
      await tester.pumpAndSettle();
      expect(source.requests, isEmpty);
      await _leave(tester);
      await _mount(tester, b);
      explainB();
      await tester.pump();
      expect(source.requests, isEmpty);
      _explain(tester)();
      await tester.pump();
      expect(source.requests.single.snapshot['actualWidth'], 200);
      expect(
        source.requests.single.snapshot['observationRevision'],
        b.revision,
      );
      b.cancel();
      await _leave(tester);
    },
  );

  for (final control in ['slider', 'mode', 'explain']) {
    testWidgets(
      'retired SDK $control cannot act after a new measured revision',
      (tester) async {
        final source = ControlledSource();
        final s = await _create(tester, source: source);
        await _mount(tester, s);
        final owner = s.dataModel;
        final slider = _slider(tester);
        final loose = _mode(tester, '松约束');
        final explain = _explain(tester);
        _mode(tester, '紧约束').onSelected!(true);
        await tester.pumpAndSettle();
        expect(s.actualWidth, 240);
        expect(s.dataModel, same(owner));
        final revision = s.revision;
        switch (control) {
          case 'slider':
            slider.onChangeStart!(120);
            slider.onChanged!(90);
          case 'mode':
            loose.onSelected!(true);
          case 'explain':
            explain();
        }
        await tester.pump();
        await tester.pump();
        expect(source.requests, isEmpty);
        expect(s.revision, revision);
        expect(s.value('requestedWidth'), 120);
        expect(s.value('tight'), true);
        _mode(tester, '松约束').onSelected!(true);
        await tester.pumpAndSettle();
        _slider(tester).onChanged!(160);
        await tester.pumpAndSettle();
        expect(find.textContaining('Flutter 实际尺寸：160 × 60'), findsOneWidget);
        _explain(tester)();
        await tester.pump();
        expect(source.requests.single.snapshot, s.snapshot);
        expect(source.requests.single.snapshot['actualWidth'], 160);
        s.cancel();
        await _leave(tester);
      },
    );
  }

  testWidgets(
    'page replacement revokes old sample button even for equal revisions',
    (tester) async {
      final a = await _create(tester);
      final source = ControlledSource();
      final b = await _create(tester, source: source);
      await _mount(tester, a);
      final sample = _sample(tester);
      final explain = _explain(tester);
      final oldSlider = _slider(tester);
      await _mount(tester, b);
      expect(a.revision, b.revision);
      oldSlider.onChanged!(210);
      explain();
      sample();
      await tester.pump();
      expect(source.requests, isEmpty);
      expect(b.actualWidth, 120);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('genui-question')))
            .controller!
            .text,
        isEmpty,
      );
      _sample(tester)();
      expect(source.requests.single.snapshot, b.snapshot);
      b.cancel();
      final retired = _sample(tester);
      await _leave(tester);
      retired();
      expect(source.requests, hasLength(1));
    },
  );

  testWidgets(
    'detaching the page ends its pending run before reattaching the same session',
    (tester) async {
      final source = ControlledSource();
      final s = await _create(tester, source: source);
      await _mount(tester, s);
      _sample(tester)();
      await tester.pump();
      final first = source.streams.single;
      expect(first.hasListener, isTrue);
      await _leave(tester);
      expect(s.busy, isFalse);
      expect(first.hasListener, isFalse);
      expect(source.tokens.single.isCancelled, isTrue);
      await _mount(tester, s);
      first.add(_note('late A'));
      unawaited(first.close());
      _sample(tester)();
      await tester.pump();
      expect(source.requests, hasLength(2));
      expect(find.textContaining('late A'), findsNothing);
      expect(source.requests.last.snapshot, s.snapshot);
      s.cancel();
      await _leave(tester);
    },
  );

  testWidgets(
    'retired cancel cannot interrupt a later run after timeout and retry',
    (tester) async {
      final source = ControlledSource();
      final s = await _create(tester, source: source);
      await _mount(tester, s);
      _sample(tester)();
      await tester.pump();
      final cancel = _action(tester, '取消生成');
      await tester.pump(s.generationTimeout);
      await tester.pumpAndSettle();
      expect(find.textContaining('生成超时'), findsOneWidget);
      expect(source.tokens.single.isCancelled, isTrue);
      _action(tester, '重试')();
      await tester.pump();
      cancel();
      await tester.pump();
      expect(source.tokens.last.isCancelled, isFalse);
      expect(s.busy, isTrue);
      expect(source.requests.last.snapshot, s.snapshot);
      _action(tester, '取消生成')();
      await tester.pumpAndSettle();
      expect(s.busy, isFalse);
      expect(s.observationReady, isTrue);
      final cancelled = source.streams.last;
      expect(cancelled.hasListener, isFalse);
      cancelled.add(_note('cancelled result'));
      unawaited(cancelled.close());
      _slider(tester).onChanged!(190);
      await tester.pumpAndSettle();
      _explain(tester)();
      await tester.pump();
      expect(source.requests, hasLength(3));
      expect(source.requests.last.snapshot['actualWidth'], 190);
      expect(source.requests.last.snapshot['revision'], s.revision);
      expect(find.text('cancelled result'), findsNothing);
      expect(s.error, isNull);
      await _leave(tester);
    },
  );
}
