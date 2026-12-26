import 'dart:async';

import 'package:flutter_battery/flutter_battery.dart';
import 'package:flutter_battery/src/native_battery_monitoring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'queued data from a closed owner cannot cross a session handoff',
    () async {
      final source = StreamController<Map<String, dynamic>>.broadcast();
      addTearDown(source.close);
      final hub = BatteryObservationCoordinator(
        source: source.stream,
        configure: (_) async {},
      );
      Future<BatteryObservation> open() async => BatteryObservation.fromNative(
        await hub.open(BatteryChangeOptions()),
        const Duration(seconds: 2),
      );
      Future<void> emit(int level) async {
        source.add({
          'type': 'BATTERY_LEVEL',
          'sample': 'level',
          'availability': 'available',
          'level': level,
        });
        await Future<void>.delayed(Duration.zero);
      }

      final old = await open();
      addTearDown(old.close);
      final seen = <int>[];
      final drained = Completer<void>();
      final sub = old.events.listen((e) {
        if (e.isAvailable) seen.add(e.value!.level);
      }, onDone: drained.complete);
      addTearDown(sub.cancel);
      await emit(80);
      expect(seen, [80]);
      sub.pause();
      await emit(62);
      expect(old.current.value?.level, 62);
      expect(old.current.delivery, BatteryEventDelivery.change);
      expect(seen, [80]);
      final closing = old.close();
      final next = await open();
      addTearDown(next.close);
      expect((await closing).status, BatteryStatus.closed);
      final live = next.events.listen((e) {
        if (e.isAvailable) seen.add(e.value!.level);
      });
      addTearDown(live.cancel);
      await emit(52);
      expect(next.current.delivery, BatteryEventDelivery.initial);
      sub.resume();
      await drained.future.timeout(const Duration(seconds: 2));
      expect(seen, [80, 52]);
      await emit(37);
      expect(next.current.delivery, BatteryEventDelivery.change);
      expect(seen, [80, 52, 37]);
      expect((await next.close()).status, BatteryStatus.closed);
      expect(source.hasListener, isFalse);
    },
  );
}
