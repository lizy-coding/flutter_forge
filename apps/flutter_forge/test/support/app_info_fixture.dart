import 'package:flutter_test/flutter_test.dart';
import 'package:forge_app_info/forge_app_info.dart';

/// Installs deterministic installed-package data for unrelated About tests.
void useAppInfoFixture() {
  final previous = AppInfoPlatform.instance;
  final previousStore = StoreUpdatePlatform.instance;
  AppInfoPlatform.instance = _FixtureAppInfo();
  StoreUpdatePlatform.instance = _NoStore();
  addTearDown(() => StoreUpdatePlatform.instance = previousStore);
  addTearDown(() => AppInfoPlatform.instance = previous);
}

// Offline Android also probes the store when the version panel mounts.
class _NoStore extends StoreUpdatePlatform {
  @override
  Future<bool> queryCapabilities() async => false;

  @override
  Future<StoreUpdateOutcome> openUpdate() async =>
      throw StateError('An unsupported store must not be opened');
}

class _FixtureAppInfo extends AppInfoPlatform {
  @override
  Future<AppInfoOutcome> read() async => const AppInfoAvailable(
    InstalledAppInfo(
      version: '1.0.0',
      buildNumber: '1',
      packageName: 'fixture.forge',
    ),
  );
}
