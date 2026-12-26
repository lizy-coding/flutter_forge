import 'package:flutter_forge_app/app/router/app_route_table.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/agent_session.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/evaluation.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/module_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

Future<void> tap(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.45);
  await tester.pump();
  await tester.tap(target.hitTestable());
  await tester.pump();
}

void main() {
  testWidgets('detached controls cannot stop or reset a replacement run', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AgentLabEntry()));
    final session = tester
        .widget<LabScoreboard>(find.byType(LabScoreboard))
        .session;
    await session.step();
    await tester.pump();
    final oldStop = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, '手动接管'))
        .onPressed!;
    final oldReset = tester
        .widget<TextButton>(find.widgetWithText(TextButton, '重置地图'))
        .onPressed!;
    session.reset();
    session.run();
    final board = session.board;
    await tester.pump();
    oldStop();
    oldReset();
    expect(session.board, same(board));
    expect(session.active, isTrue);
    await tap(tester, find.text('手动接管'));
    expect(session.active, isFalse);
    expect(session.history, hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'narrow trace compares pinned snapshots without replaying tools',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: AgentLabEntry(),
          ),
        ),
      );
      final session = tester
          .widget<LabScoreboard>(find.byType(LabScoreboard))
          .session;
      Future<void> press(Finder target) async {
        await tap(tester, target);
        await tester.pumpAndSettle();
      }

      await press(find.byKey(const ValueKey('tool-east')));
      await press(find.byKey(const ValueKey('tool-north')));
      final target = session.board.target;
      await press(find.text('执行轨迹与状态差异'));
      await press(find.text('固定此步'));
      await press(find.byTooltip('上一条轨迹'));
      expect(find.textContaining('位置  B1 → B2'), findsOneWidget);
      await press(find.text('取消固定'));
      expect(find.textContaining('位置  A2 → B2'), findsOneWidget);
      expect(find.textContaining('封路  畅通 → C2'), findsOneWidget);
      await press(find.text('跟随末步'));
      expect(session.board.target, target);
      expect(session.history, isEmpty);
      await press(find.text('重置地图'));
      expect(find.text('执行轨迹与状态差异'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final narrow in [false, true]) {
    testWidgets('route and real mounted semantics, narrow=$narrow', (
      tester,
    ) async {
      final size = narrow ? const Size(360, 640) : const Size(1280, 800);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final module = AppRouteTable.modules.singleWhere(
        (m) => m.path == '/agent-lab',
      );
      expect(module.platformSupport.excludedPlatforms, isEmpty);
      final router = GoRouter(
        initialLocation: module.path,
        routes: AppRouteTable.moduleRoutesFor(
          const AppPlatformSnapshot(platform: AppTargetPlatform.web),
        ),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(narrow ? 1.5 : 1)),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AgentLabEntry), findsOneWidget);
      final session = tester
          .widget<LabScoreboard>(find.byType(LabScoreboard))
          .session;
      expect(find.bySemanticsLabel('配送指令 · 向右'), findsOneWidget);
      await tap(tester, find.text('三路对照'));
      for (var i = 0; i < 80 && session.active; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      expect(session.history.map((t) => t.outcome), [
        Outcome.blocked,
        Outcome.success,
        Outcome.success,
      ]);
      expect(session.history.map((t) => t.attempts), [2, 7, 7]);
      expect(session.history.map((t) => t.calls), [1, 7, 7]);
      expect(session.board.delivered, isTrue);
      expect(session.log.any((e) => e.summary.contains('封路 C2')), isTrue);
      for (final name in ['固定脚本', '模型调工具', '语义按钮']) {
        expect(find.bySemanticsLabel(RegExp('^$name\\s+成功 ')), findsOneWidget);
      }
      expect(session.log.any((e) => e.summary.contains('配送指令 · 确认交付')), isTrue);
      expect(find.text('成功 1/1 · 100%'), findsNWidgets(2));
      expect(find.text('成功 0/1 · 0%'), findsOneWidget);
      expect(find.textContaining('当前位置 E2 · 已交付'), findsOneWidget);
      await tap(tester, find.text('直达'));
      expect(find.textContaining('当前位置 A2'), findsOneWidget);
      expect(find.text('尚无对照记录'), findsNWidgets(3));
      final oldPress = tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('tool-east')))
          .onPressed!;
      await tap(tester, find.text('单步执行'));
      oldPress();
      expect(session.active, isTrue);
      expect(session.board.cell, 5);
      expect(session.phase, Phase.plan);
      await tap(tester, find.byKey(const ValueKey('tool-east')));
      expect(session.history.last.outcome, Outcome.takeover);
      expect(session.board.cell, 6);
      await tap(tester, find.text('重置地图'));
      expect(session.board.cell, 5);
      await tap(tester, find.text('自动运行'));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 14));
      expect(session.board.closed, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
