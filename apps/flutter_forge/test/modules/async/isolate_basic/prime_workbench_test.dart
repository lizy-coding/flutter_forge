import 'dart:async';
import 'dart:isolate';

import 'package:flutter_forge_app/modules/async/isolate_basic/module_root.dart';
import 'package:flutter_forge_app/modules/async/isolate_basic/prime_workbench.dart';
import 'package:flutter_forge_app/shared/learning/observation_review.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> tap(WidgetTester tester, String label) async {
  final control = find.text(label);
  if (label == '应用参数') {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }
  await Scrollable.ensureVisible(tester.element(control), alignment: 0.5);
  await tester.pump();
  await tester.tap(control.hitTestable());
  await tester.pump();
}

void main() {
  testWidgets(
    'narrow layout allows safe recipe import, single runs and read-only review',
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
            child: HomePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, '导入与导出实验参数');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'prime-v1/9999999/12');
      await tap(tester, '应用参数');
      expect(find.textContaining('无效参数码'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'prime-v1/100000/1');
      await tap(tester, '应用参数');
      await tester.pumpAndSettle();
      expect(find.textContaining('等待开始'), findsOneWidget);
      expect(find.text('取消计算'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tap(tester, '单跑主 Isolate');
        await tester.pumpAndSettle();
      }
      expect(find.text('每轮素数 9592'), findsOneWidget);
      expect(find.text('观测回看 · 2/2'), findsOneWidget);
      final port = tester
          .widget<ObservationReview>(find.byType(ObservationReview))
          .port;
      final before = port.target;
      await tap(tester, '观测回看 · 2/2');
      await tester.pumpAndSettle();
      await tap(tester, '上一步');
      await tap(tester, '设为参照');
      await tap(tester, '下一步');
      expect(find.textContaining('参照 · v'), findsOneWidget);
      expect(port.target, before);
      expect(port.samples, hasLength(2));
      await tap(tester, '30 万');
      await tester.pumpAndSettle();
      expect(find.text('每轮素数 9592'), findsNothing);
      expect(find.text('尚无记录'), findsNWidgets(2));
      await tap(tester, '清空记录');
      await tester.pumpAndSettle();
      expect(port.samples, isEmpty);
      expect(find.textContaining('观测回看 · '), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pair cancellation during transition does not start the worker', (
    tester,
  ) async {
    var spawns = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PrimeWorkbench(
              spawn: (out, err) {
                spawns++;
                return Completer<Isolate>().future;
              },
            ),
          ),
        ),
      ),
    );
    await tap(tester, '1 轮');
    await tap(tester, '10 万');
    await tap(tester, '运行对照');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('准备开始独立 Isolate'), findsOneWidget);
    await tap(tester, '取消计算');
    await tester.pump(const Duration(seconds: 3));
    expect(spawns, 0);
    expect(find.textContaining('已停止对照'), findsOneWidget);
    expect(find.text('重跑对照'), findsOneWidget);
    expect(find.textContaining('两组结果一致'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
