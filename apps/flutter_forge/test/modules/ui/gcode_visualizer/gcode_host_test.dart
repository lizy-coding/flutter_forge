import 'package:flutter_forge_app/module_registry/app_platform_scope.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_host_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final platform in [
    AppTargetPlatform.windows,
    AppTargetPlatform.macOS,
    AppTargetPlatform.android,
  ]) {
    testWidgets('G-code experiments on $platform', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AppPlatformScope(
            platform: AppPlatformSnapshot(platform: platform),
            child: GcodeHostPage(probe: () async => AndroidGpuHost.eligible),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (platform == AppTargetPlatform.windows) {
        expect(find.byKey(const Key('gcode-input')), findsOneWidget);
        expect(find.byKey(const Key('gcode-topic-2d')), findsNothing);
        return;
      }
      for (final id in ['2d', '3d', 'parse', 'compare', 'raster']) {
        final hidden =
            platform == AppTargetPlatform.android &&
            ['compare', 'raster'].contains(id);
        expect(
          find.byKey(Key('gcode-topic-$id')),
          hidden ? findsNothing : findsOneWidget,
        );
      }
    });
  }
  testWidgets('Android probe failure keeps parsing available', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppPlatformScope(
          platform: const AppPlatformSnapshot(
            platform: AppTargetPlatform.android,
          ),
          child: GcodeHostPage(
            probe: () => AndroidGpuHost.queryCapabilities(
              load: () async => throw StateError('missing'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gcode-input')), findsOneWidget);
    expect(find.textContaining('Android 10+'), findsOneWidget);
  });
}
