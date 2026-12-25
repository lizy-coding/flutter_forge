import 'package:flutter_forge_app/modules/async/observation_recovery/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('观察中断后只凭证据判断', () {
    test('三段历史的首尾快照相同，不能从当前锁定推断历史或预览有效性', () {
      final snapshots = History.values
          .map((h) => h.observe(Evidence.snapshot))
          .toSet();
      expect(snapshots, hasLength(1));
      expect(assess(snapshots.single), (
        changed: null,
        preview: Verdict.unknown,
      ));
    });

    test('夹具发生变化不等于内容发生变化', () {
      final same = History.relocked.observe(Evidence.counter);
      expect(same, History.replaced.observe(Evidence.counter));
      expect(assess(same), (changed: true, preview: Verdict.unknown));
      expect(assess(History.still.observe(Evidence.counter)).changed, isFalse);
    });

    test('同域内容修订决定旧预览是否可用，重置后的同号不可比较', () {
      for (final world in History.values) {
        expect(
          assess(world.observe(Evidence.revision)).preview,
          world == History.replaced ? Verdict.invalid : Verdict.valid,
        );
        expect(assess(world.observe(Evidence.restart)), (
          changed: null,
          preview: Verdict.unknown,
        ));
      }
    });

    test('重新观察不是动作；连续观察到有效变化时才计数且重复报告无效', () {
      final gate = CaptureGate();
      gate.observe(locked: true, report: 1, allowed: true);
      gate.observe(locked: false, report: 2, allowed: true);
      gate.observe(locked: true, report: 3, allowed: false);
      gate.observe(locked: true, report: 3, allowed: true);
      expect(gate.count, 0);
      gate.observe(locked: false, report: 4, allowed: true);
      gate.observe(locked: true, report: 5, allowed: true);
      gate.observe(locked: false, report: 4, allowed: true);
      gate.observe(locked: true, report: 5, allowed: true);
      gate.observe(locked: true, report: 6, allowed: true);
      expect(gate.count, 1);
    });
  });
}
