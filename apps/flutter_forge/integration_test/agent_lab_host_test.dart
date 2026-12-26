import 'dart:convert';

import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/agent_session.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/assessment.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/evaluation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/automation/app_fixture.dart';
import '../test/support/automation/interactions.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Agent Lab compares mounted tools, transfers control and reopens', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await withApp(tester, AppPlatformSnapshot.detect(), (app) async {
        Future<void> tap(String label) => tapVisible(tester, find.text(label));
        AgentSession current() =>
            tester.widget<LabScoreboard>(find.byType(LabScoreboard)).session;
        await app.go(tester, '/agent-lab');
        await tap('三路对照');
        final session = current();
        await waitForCondition(
          tester,
          () => !session.active,
          timeout: const Duration(seconds: 42),
          reason: 'Comparison did not finish',
        );
        expect(session.history.map((t) => t.outcome), [
          Outcome.blocked,
          Outcome.success,
          Outcome.success,
        ]);
        expect(session.history.map((t) => t.calls), [1, 7, 7]);
        expect(find.textContaining('当前位置 E2 · 已交付'), findsOneWidget);
        await tap('直达');
        await tap('单步执行');
        await tapVisible(tester, find.byKey(const ValueKey('tool-east')));
        expect(session.history.last.outcome, Outcome.takeover);
        expect(session.board.cell, 6);
        await tap('自动运行');
        await app.go(tester, '/');
        await waitForCondition(
          tester,
          () => session.board.closed,
          reason: 'Running board outlived the route',
        );
        await app.go(tester, '/agent-lab');
        expect(current().history, isEmpty);
        expect(current().active, isFalse);
        await tap('自动评测 · 18 项');
        final matrix = current();
        await waitForCondition(
          tester,
          () => !matrix.active,
          timeout: const Duration(seconds: 90),
          reason: 'The six scenarios and three paths did not finish',
        );
        await tester.pumpAndSettle();
        final report = assessmentSummary(matrix.assessment);
        debugPrint('AGENT_MATRIX ${jsonEncode(report)}');
        for (final trial in matrix.assessment) {
          final row = trialReport(trial)..remove('trace');
          debugPrint('AGENT_TRIAL ${jsonEncode(row)}');
        }
        expect(report['passed'], isTrue);
        expect(find.text('自动评测 · 全部符合预期'), findsOneWidget);
        final target = matrix.board.target;
        await tap('执行轨迹与状态差异');
        await tap('定位异常');
        expect(find.text('预期 B2 · 实测 A2'), findsOneWidget);
        await tap('固定此步');
        await tapVisible(tester, find.byTooltip('上一条轨迹'));
        expect(find.text('与步骤 4 对比'), findsOneWidget);
        expect(matrix.board.target, target);
        expect(matrix.calls, 1);
        expectNoFlutterErrors(tester, 'Agent Lab reentry');
        debugPrint(
          'AGENT_HOST comparison=blocked,success,success calls=1,7,7 takeover=B2 reentry=idle',
        );
      });
    } finally {
      semantics.dispose();
    }
  });
}
