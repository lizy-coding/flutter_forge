import 'dart:async';

import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/agent_session.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/evaluation.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_session.dart';
import 'package:flutter_forge_app/shared/platform/build_features.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/automation/app_fixture.dart';

const _android = AppPlatformSnapshot(platform: AppTargetPlatform.android);

Future<void> _press(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: .45);
  await tester.pumpAndSettle();
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String query, String title) async {
  await _press(tester, find.byKey(const Key('learning-home-search')));
  await tester.enterText(find.byType(TextField).last, query);
  await tester.pumpAndSettle();
  await _press(tester, find.text(title));
}

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 680);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'Android search to Agent Lab allows manual takeover and discards the run on exit',
    (tester) async {
      _phone(tester);
      await withApp(tester, _android, (app) async {
        await _open(tester, 'Agent', 'Agent 决策实验室');
        expect(app.location, '/agent-lab');
        expect(find.textContaining('离线模拟'), findsOneWidget);
        final old = tester
            .widget<LabScoreboard>(find.byType(LabScoreboard))
            .session;
        await _press(tester, find.text('单步执行'));
        expect(old.active, isTrue);
        await _press(tester, find.byKey(const ValueKey('tool-east')));
        expect(old.history.last.outcome, Outcome.takeover);
        expect(find.textContaining('当前位置 B2'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(old.board.closed, isTrue);
        expect(find.text('Agent'), findsOneWidget);
        await _press(tester, find.text('Agent 决策实验室'));
        expect(find.textContaining('当前位置 A2'), findsOneWidget);
        expect(
          tester
              .widget<LabScoreboard>(find.byType(LabScoreboard))
              .session
              .history,
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets(
    'Android GenUI labels fixed replay and measures both real layouts across rotation',
    (tester) async {
      _phone(tester);
      await withApp(tester, _android, (app) async {
        await _open(tester, '生成式实验', '生成式实验工作区');
        expect(app.location, '/genui-workbench');
        expect(find.text('固定消息回放 · 未调用模型'), findsOneWidget);
        if (offlineEdition) expect(find.text('连接模型服务'), findsNothing);
        final session = tester
            .widgetList<AnimatedBuilder>(find.byType(AnimatedBuilder))
            .map((w) => w.animation)
            .whereType<GenuiSession>()
            .single;
        Future<void> replay(String label) async {
          final button = find.text(label);
          await Scrollable.ensureVisible(tester.element(button), alignment: .4);
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final done = Completer<void>();
            void finish() {
              if (!session.busy && !done.isCompleted) done.complete();
            }

            session.addListener(finish);
            try {
              await tester.tap(button.hitTestable());
              await done.future.timeout(const Duration(seconds: 4));
            } finally {
              session.removeListener(finish);
            }
          });
          await tester.pumpAndSettle();
        }

        await replay('换成紧约束看看');
        expect(find.textContaining('Flutter 实际尺寸：240 × 60'), findsOneWidget);
        await tester.runAsync(() => session.submit('解释当前结果'));
        await tester.pumpAndSettle();
        expect(find.textContaining('当前 Flutter 实际宽度：240.0'), findsOneWidget);
        await _press(tester, find.text('松约束'));
        expect(find.textContaining('当前 Flutter 实际宽度：240.0'), findsNothing);
        expect(find.textContaining('上一条解释已过期'), findsOneWidget);
        await tester.runAsync(() => session.submit('解释当前结果'));
        await tester.pumpAndSettle();
        expect(find.textContaining('当前 Flutter 实际宽度：120.0'), findsOneWidget);
        expect(find.textContaining('上一条解释已过期'), findsNothing);
        await _press(tester, find.text('紧约束'));
        final before = session.revision;
        tester.view.physicalSize = const Size(720, 320);
        await tester.pumpAndSettle();
        await replay('换成松约束看看');
        expect(session.revision, greaterThan(before));
        expect(find.textContaining('Flutter 实际尺寸：120 × 60'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('genui-question')), '离线天气');
        await replay('组织实验');
        expect(
          find.textContaining(offlineEdition ? '离线回放支持' : '回放仅支持'),
          findsOneWidget,
        );
        expect(session.actualWidth, 120);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('生成式实验'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    },
  );
}
