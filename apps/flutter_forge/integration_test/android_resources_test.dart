import 'dart:async';
import 'dart:ui' show PluginUtilities;

import 'package:flutter/services.dart';
import 'package:flutter_battery/flutter_battery.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _host = MethodChannel('forge.test/lifecycle');
const _external = bool.fromEnvironment('FORGE_RESOURCE_AVD');
const _timeout = Duration(seconds: 8);
typedef StateMap = Map<String, dynamic>;
typedef Reading = BatteryOutcome<BatterySnapshot>;

Future<BatteryObservation> _open() async {
  final result = await FlutterBattery().watchChanges();
  if (!result.isAvailable) throw StateError('watchChanges: ${result.status}');
  return result.value!;
}

// This isolate deliberately keeps its subscription alive past Activity.finish.
// Only Engine destruction can clean up the plugin in this part of the test.
@pragma('vm:entry-point')
Future<void> batteryWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  const owner = MethodChannel('forge.test/owner');
  runApp(
    const MaterialApp(home: Scaffold(body: Text('Forge · retained engine'))),
  );
  try {
    // Same native handler, new listener. Any old data, error or premature
    // completion would prevent the replacement from receiving "fresh" first.
    const control = EventChannel('forge.test/stale');
    for (final (id, expected) in [('old', 'ready'), ('new', 'fresh')]) {
      final actual = await control
          .receiveBroadcastStream(id)
          .first
          .timeout(_timeout);
      if (actual != expected) {
        throw StateError('Late callback reached new sink');
      }
    }
    await owner.invokeMethod<void>('isolated');
    final observation = await _open();
    await for (final event in observation.events) {
      if (event.status == BatteryStatus.pending) continue;
      if (!event.isAvailable) throw StateError(event.status.name);
      await owner.invokeMethod<void>('level', event.value!.level);
    }
  } catch (error) {
    await owner.invokeMethod<void>('failure', error.runtimeType.toString());
  }
}

Future<StateMap> _native([String op = 'read']) async => (await _host
    .invokeMapMethod<String, dynamic>('resources', {
      'op': op,
      if (op == 'launch')
        'handle': PluginUtilities.getCallbackHandle(
          batteryWorker,
        )!.toRawHandle(),
    })
    .timeout(_timeout))!;

Future<StateMap> _until(bool Function(StateMap) ready) async {
  final timer = Stopwatch()..start();
  StateMap data;
  do {
    data = await _native();
    expect(data['failure'], isNull, reason: data.toString());
    if (ready(data)) return data;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  } while (timer.elapsed < _timeout);
  throw TimeoutException('Native state not confirmed: $data');
}

Future<StateMap> _checkpoint(String label, int expected) async {
  final state = await _until((s) => s['active'] == expected);
  expect(state['peak'], lessThanOrEqualTo(1));
  expect((state['opens'] as int) - (state['closes'] as int), expected);
  debugPrint('P2B $label $state');
  if (_external && !label.startsWith('cycle')) {
    await Future<void>.delayed(const Duration(milliseconds: 800));
  }
  return state;
}

Future<void> _initial(BatteryObservation owner) async {
  final first = await owner.events
      .firstWhere((r) => r.status != BatteryStatus.pending)
      .timeout(_timeout);
  expect(first.delivery, BatteryEventDelivery.initial);
  expect(first.isAvailable, isTrue);
}

// A queued Dart delivery is different from a late Android broadcast. Pause
// downstream only: prove the old owner saw the native value before closing.
Future<void> _checkQueuedDelivery() async {
  final old = await _open();
  addTearDown(old.close);
  final delivered = <int>[];
  final drained = Completer<void>();
  final sub = old.events.listen((reading) {
    if (reading.isAvailable) delivered.add(reading.value!.level);
  }, onDone: drained.complete);
  addTearDown(sub.cancel);
  await _until((_) => delivered.isNotEmpty);
  expect(delivered, [46]);
  sub.pause();
  debugPrint('P2B set=62');
  await _until((_) => old.current.value?.level == 62);
  expect(old.current.delivery, BatteryEventDelivery.change);
  expect(delivered, [46]);
  expect((await old.close()).status, BatteryStatus.closed);
  await _checkpoint('pausedClosed', 0);

  debugPrint('P2B set=52');
  final battery = FlutterBattery();
  final clock = Stopwatch()..start();
  while ((await battery.read(sample: BatterySample.level)).value?.level != 52) {
    if (clock.elapsed > _timeout) {
      throw TimeoutException('AVD did not reach 52');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final next = await _open();
  addTearDown(next.close);
  final live = next.events.listen((reading) {
    if (reading.isAvailable) delivered.add(reading.value!.level);
  });
  addTearDown(live.cancel);
  await _until((_) => delivered.length >= 2);
  expect(next.current.delivery, BatteryEventDelivery.initial);
  sub.resume();
  await drained.future.timeout(_timeout);
  expect(delivered, [46, 52]);
  debugPrint('P2B set=37');
  await _until((_) => delivered.length >= 3);
  expect(delivered, [46, 52, 37]);
  expect(next.current.delivery, BatteryEventDelivery.change);
  debugPrint('P2B oldQueued=62 delivered=$delivered');
  expect((await next.close()).status, BatteryStatus.closed);
  await _checkpoint('final', 0);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android same-source ownership, recreation and engine teardown', (
    tester,
  ) async {
    expect(const bool.fromEnvironment('FORGE_LIFECYCLE_TEST'), isTrue);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Forge · owner test'))),
    );
    await tester.pumpAndSettle();
    final start = await _checkpoint('empty', 0);
    final a = await _open();
    addTearDown(a.close);
    await _initial(a);
    final first = await _checkpoint('a', 1);
    final b = await _open();
    addTearDown(b.close);
    await _initial(b);
    final both = await _checkpoint('both', 1);
    expect(both['opens'], first['opens']);
    final received = <Reading>[];
    final sub = a.events.listen(received.add);
    addTearDown(sub.cancel);
    await Future<void>.delayed(Duration.zero);
    final aValues = received.where((e) => e.isAvailable).length;
    expect(aValues, greaterThan(0));
    expect((await a.close()).status, BatteryStatus.closed);
    final remaining = await _checkpoint('onlyB', 1);
    expect(remaining['opens'], first['opens']);
    expect(b.state, BatteryObservationState.active);
    if (_external) {
      expect(b.current.value?.level, isNot(73));
      debugPrint('P2B set=73');
      await _until((_) => b.current.value?.level == 73);
      expect(b.current.delivery, BatteryEventDelivery.change);
      debugPrint('P2B survivor change=73');
    }
    expect(received.where((e) => e.isAvailable), hasLength(aValues));
    expect((await b.close()).status, BatteryStatus.closed);
    await _checkpoint('emptyAgain', 0);

    for (var i = 0; i < 10; i++) {
      final old = await _open();
      await _initial(old);
      final closing = old.close();
      final next = await _open();
      expect((await closing).status, BatteryStatus.closed);
      await _initial(next);
      expect((await next.close()).status, BatteryStatus.closed);
      await _checkpoint('cycle$i', 0);
    }
    final baseline = await _native();
    expect(baseline['opens'], (start['opens'] as int) + 21);
    var destroyed = false;
    addTearDown(() async {
      if (!destroyed) await _native('abort');
    });
    await _native('launch');
    await _until((s) => s['initial'] != null && s['focused'] == true);
    final original = await _checkpoint('attached', 1);
    expect(original['isolated'], isTrue);
    expect(original['activity'], isNotNull);
    expect(original['engine'], isNotNull);
    await _native('recreate');
    await _until(
      (s) => s['activity'] != original['activity'] && s['focused'] == true,
    );
    final rebuilt = await _checkpoint('rebuilt', 1);
    expect(rebuilt['engine'], original['engine']);
    expect(rebuilt['opens'], original['opens']);
    expect(rebuilt['events'], [
      'engineAttach',
      'attach',
      'configDetach',
      'reattach',
    ]);
    if (_external) {
      debugPrint('P2B set=46');
      await _until((s) => s['level'] == 46 && s['initial'] == 73);
    }
    await _native('finish');
    await _until((s) => s['activity'] == null && s['mainFocused'] == true);
    final detached = await _checkpoint('hostGone', 1);
    expect(detached['engine'], original['engine']);
    expect(detached['opens'], original['opens']);
    expect((detached['events'] as List).last, 'detach');
    await _native('destroy');
    destroyed = true;
    final done = await _checkpoint('destroyed', 0);
    expect(done['engine'], isNull);
    expect(done['events'], [
      'engineAttach',
      'attach',
      'configDetach',
      'reattach',
      'detach',
      'engineDetach',
    ]);
    expect(done['closes'], done['opens']);
    expect(done['opens'], (start['opens'] as int) + 22);
    if (_external) await _checkQueuedDelivery();
  });
}
