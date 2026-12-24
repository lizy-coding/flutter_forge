import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/shared/multi_window/multi_window_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/automation/app_fixture.dart';
import '../test/support/automation/smoke_scenarios.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows rejects direct native creation and retains navigation', (
    tester,
  ) async {
    expect(Platform.isWindows, isTrue);
    expect(MultiWindowManager.isSupported, isFalse);
    final main = await WindowController.fromCurrentEngine();
    await expectLater(
      WindowController.create(const WindowConfiguration(arguments: '{}')),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'WINDOW_CREATION_DISABLED',
        ),
      ),
    );
    expect((await WindowController.getAll()).map((w) => w.windowId), [
      main.windowId,
    ]);
    await withApp(tester, AppPlatformSnapshot.detect(), (app) async {
      await runCoreSmoke(tester, app);
      expect(find.byTooltip('在专注窗口打开'), findsNothing);
      expect(find.byTooltip('管理专注窗口'), findsNothing);
    });
  });
}
