import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/shared/learning/demo_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/automation/app_fixture.dart';
import '../test/support/automation/interactions.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('stability: resubscribe, reconcile, explain, leave and reenter', (
    tester,
  ) async {
    await withApp(tester, AppPlatformSnapshot.detect(), (app) async {
      Future<void> tap(String label) => tapVisible(tester, find.text(label));
      await app.go(tester, '/stream-subscription/stream-demo');
      await tap('订阅');
      await tap('取消订阅');
      await tap('订阅');
      await tap('开始推送');
      await tap('添加错误');
      await waitForWidget(tester, find.text('错误: 模拟错误事件'));

      await app.go(tester, '/observation-recovery');
      await tap('E3 重连核对');
      for (var i = 1; i <= 8; i++) {
        await tap('下一事件');
        expect(
          find.text(i < 7 ? '未知 · 提交 1 次' : '已确认完成 · 提交 1 次'),
          findsOneWidget,
        );
      }
      await app.go(tester, '/genui-workbench');
      await tap('换成紧约束看看');
      await waitForWidget(tester, find.textContaining('Flutter 实际尺寸：240 × 60'));
      final port = tester.widget<DemoPanel>(find.byType(DemoPanel)).port;
      final measured = port.target;
      await tap('解释当前结果');
      await waitForWidget(
        tester,
        find.textContaining('回放规则说明（状态 v${measured.revision}）'),
      );
      expect(port.target, measured);
      await app.go(tester, '/observation-recovery');
      await waitForCondition(
        tester,
        () => port.closed,
        reason: 'Detached experiment remained active',
      );
      await tap('E3 重连核对');
      expect(find.text('未提交 · 提交 0 次'), findsOneWidget);
      expectNoFlutterErrors(tester, 'stability handoff');
    });
  });
}
