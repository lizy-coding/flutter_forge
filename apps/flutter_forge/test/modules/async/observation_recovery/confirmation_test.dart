import 'package:flutter_forge_app/modules/async/observation_recovery/confirmation.dart';
import 'package:flutter_forge_app/modules/async/observation_recovery/module_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const task = (id: 'T7', attempt: 2);
  test('T2-04 only a fresh read can confirm the same attempt after a gap', () {
    final client = TaskConfirmation(task);
    expect(client.submitOnce(), isTrue);
    final old = client.query();
    client.disconnect();
    expect(client.submitOnce(), isFalse);
    expect(client.receive(old, task, finished: true), isFalse);
    client.reconnect();
    final first = client.query();
    expect(first.sequence, old.sequence);
    expect(client.receive(old, task, finished: true), isFalse);
    final current = client.query();
    expect(client.receive(first, task, finished: true), isFalse);
    expect(
      client.receive(current, (id: 'T7', attempt: 1), finished: true),
      isFalse,
    );
    expect(
      client.receive(current, (id: 'T8', attempt: 2), finished: true),
      isFalse,
    );
    expect(client.receive(current, task, finished: null), isTrue);
    expect(client.receive(current, task, finished: true), isFalse);
    expect(client.status, Confirmation.unknown);
    expect(client.submitOnce(), isFalse);
    final running = client.query();
    expect(client.receive(running, task, finished: false), isTrue);
    expect(client.status, Confirmation.running);
    final checked = client.query();
    expect(client.receive(checked, task, finished: true), isTrue);
    expect(client.receive(checked, task, finished: false), isFalse);
    expect(client.status, Confirmation.completed);
    expect(client.submissions, 1);
  });
  test('T2-04 another instance cannot satisfy the same numbered query', () {
    final a = TaskConfirmation(task)..submitOnce();
    final b = TaskConfirmation(task)..submitOnce();
    final qa = a.query();
    final qb = b.query();
    expect(b.receive(qa, task, finished: true), isFalse);
    expect(b.status, Confirmation.unknown);
    expect(b.receive(qb, task, finished: true), isTrue);
    expect(a.status, Confirmation.unknown);
  });
  testWidgets(
    'T2-04 reconnect replay keeps one submission until independent proof',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(home: ObservationRecoveryEntry()),
      );
      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tap('E3 重连核对');
      final previous = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '下一事件'))
          .onPressed!;
      for (var i = 0; i < 6; i++) {
        await tap('下一事件');
        expect(find.text('未知 · 提交 1 次'), findsOneWidget);
      }
      await tap('下一事件');
      expect(find.text('已确认完成 · 提交 1 次'), findsOneWidget);
      await tap('下一事件');
      expect(find.text('已确认完成 · 提交 1 次'), findsOneWidget);
      await tap('重新开始');
      previous();
      await tester.pump();
      expect(find.text('未提交 · 提交 0 次'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
