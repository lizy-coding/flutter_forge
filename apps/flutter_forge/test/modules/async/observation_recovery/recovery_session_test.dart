import 'dart:math';

import 'package:flutter_forge_app/modules/async/observation_recovery/recovery.dart';
import 'package:flutter_forge_app/modules/async/observation_recovery/recovery_session.dart';
import 'package:flutter_forge_app/app/router/app_route_table.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late RecoverySession session;
  setUp(() => session = RecoverySession(random: Random(17)));
  tearDown(() => session.close());
  ActionReceipt send(String action, [Fields args = const {}]) =>
      session.dispatch(ExperimentAction(session.target, action, args));

  test('匿名样本不提前揭示历史；换证据清除判断；重新抽取清除历史与对照', () {
    final histories = <History>{};
    expect(send('sample', {'index': 3}).error, Rejection.invalidArgs);
    for (var index = 0; index < 3; index++) {
      send('sample', {'index': index});
      expect(session.revealed, isNull);
      expect(send('reveal').error, Rejection.notReady);
      expect(
        session.snapshot.observation!.values.keys,
        unorderedEquals(['counter', 'revision', 'epoch', 'summary']),
      );
      expect(session.reading, History.still.observe(Evidence.snapshot));
      send('answer', {'choice': 'unknown'});
      send('reveal');
      final truth = session.revealed!;
      histories.add(truth);
      send('evidence', {'kind': 'revision'});
      expect(session.answer, isNull);
      expect(session.revealed, isNull);
      expect(session.reading, truth.observe(Evidence.revision));
    }
    expect(histories, History.values.toSet());
    for (var i = 0; i < 3; i++) {
      send('control');
    }
    expect(session.captures, 1);
    expect(send('control').error, Rejection.notReady);
    send('reset');
    expect(session.captures, 0);
    expect(session.samples, hasLength(1));
    expect(session.evidence, Evidence.snapshot);
  });

  testWidgets('演示保留样本并可接管，不允许旧步骤覆盖新判断', (tester) async {
    final demo = session.startDemo(interval: const Duration(milliseconds: 10));
    for (final _ in session.steps) {
      await tester.pump(const Duration(milliseconds: 11));
    }
    await demo;
    expect(session.state, DemoState.completed);
    final history = session.revealed;
    expect(history, isNotNull);
    expect(session.evidence, Evidence.restart);
    expect(
      session.results.any(
        (s) =>
            s.observation?.values['revision'] ==
                history!.observe(Evidence.revision).revision &&
            s.observation?.values['epoch'] == 1,
      ),
      isTrue,
    );
    final pending = session.startDemo();
    await tester.pump();
    send('answer', {'choice': 'valid'});
    await tester.pump(const Duration(seconds: 2));
    await pending;
    expect(session.state, DemoState.stopped);
    expect(session.answer, Verdict.valid);
    expect(session.revealed, isNull);
  });

  for (final size in [const Size(360, 640), const Size(1100, 800)]) {
    testWidgets('从目录路由完成匿名判断、证据切换、对照及重置 $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final router = GoRouter(
        initialLocation: '/observation-recovery',
        routes: AppRouteTable.moduleRoutesFor(
          AppPlatformSnapshot(
            platform: size.width == 360
                ? AppTargetPlatform.android
                : AppTargetPlatform.macOS,
          ),
        ),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      Future<void> tap(String s) async {
        final node = find.text(s);
        await tester.ensureVisible(node);
        await tester.pumpAndSettle();
        await tester.tap(node);
        await tester.pumpAndSettle();
      }

      expect(find.text('旧预览还能用吗？'), findsOneWidget);
      expect(find.textContaining('实际历史'), findsNothing);
      await tap('可沿用');
      expect(find.text('再看证据'), findsOneWidget);
      await tap('证据不足');
      expect(find.text('判断有依据'), findsOneWidget);
      await tap('揭晓实际历史');
      expect(find.textContaining('实际历史'), findsOneWidget);
      await tap('内容修订');
      expect(find.textContaining('实际历史'), findsNothing);
      await tap('证据不足');
      expect(find.text('再看证据'), findsOneWidget);
      await tap('计数重置');
      await tap('证据不足');
      expect(find.text('判断有依据'), findsOneWidget);
      await tap('解锁');
      await tap('再次锁定');
      await tap('重复锁定报告');
      expect(find.text('连续观察对照 · 采集 1 次'), findsOneWidget);
      await tap('样本 2');
      expect(find.text('连续观察对照 · 采集 0 次'), findsOneWidget);
      await tap('重新抽取');
      expect(find.text('揭晓实际历史'), findsNothing);
      await tap('E2 查询与推送');
      expect(find.text('旧预览还能用吗？'), findsNothing);
      expect(find.text('实时推送 · 解锁'), findsOneWidget);
      expect(find.text('查询回复 · 锁定'), findsOneWidget);
      expect(find.text('揭晓取样顺序'), findsNothing);
      await tap('回复较新');
      expect(find.text('再看证据 · 待核实'), findsOneWidget);
      await tap('待核实');
      expect(find.text('判断有依据 · 待核实'), findsOneWidget);
      await tap('揭晓取样顺序');
      final histories = <String>{};
      for (final sample in ['样本 1', '样本 2']) {
        await tap(sample);
        await tap('同域修订');
        expect(find.textContaining('源端历史'), findsNothing);
        await tap('待核实');
        expect(find.textContaining('再看证据 · '), findsOneWidget);
        await tap('揭晓取样顺序');
        histories.add(tester.widget<Text>(find.textContaining('源端历史')).data!);
      }
      expect(histories, {'源端历史 · 推送较新', '源端历史 · 回复较新'});
      for (final tier in ['不同来源', '不同周期', '同版异值']) {
        await tap(tier);
        expect(find.textContaining('源端历史'), findsNothing);
        await tap('待核实');
        expect(find.text('判断有依据 · 待核实'), findsOneWidget);
      }
      await tap('重新抽取');
      expect(find.text('未提供版本'), findsNWidgets(2));
      await tap('E1 观察空窗');
      expect(find.text('旧预览还能用吗？'), findsOneWidget);
      expect(find.text('揭晓实际历史'), findsNothing);
      await tap('E2 查询与推送');
      expect(find.text('揭晓取样顺序'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
