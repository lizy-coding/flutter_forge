import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_app_info/forge_app_info.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('forge_app_info/store_update');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final store = MethodChannelStoreUpdate();
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'only explicit requests launch the store, without caller-supplied URLs',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.arguments, isNull);
        calls.add(call.method);
        return true;
      });
      expect(await store.queryCapabilities(), isTrue);
      expect(calls, ['canUpdate']);
      expect(await store.openUpdate(), StoreUpdateOutcome.opened);
      expect(calls, ['canUpdate', 'openUpdate']);
    },
  );

  test('unsupported devices and native errors degrade safely', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    expect(await store.queryCapabilities(), isFalse);
    expect(await store.openUpdate(), StoreUpdateOutcome.unavailable);
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'failed'),
    );
    expect(await store.queryCapabilities(), isFalse);
    expect(await store.openUpdate(), StoreUpdateOutcome.failed);
  });
}
