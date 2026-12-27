import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_spatial_page.dart';
import 'support/android_gpu_driver.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(publishGpuDriverEndpoint);
  testWidgets('XYZ scene renders, projects, reuses geometry and disposes', (
    tester,
  ) async {
    expect(
      defaultTargetPlatform,
      anyOf(TargetPlatform.macOS, TargetPlatform.android),
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      expect(await AndroidGpuHost.queryCapabilities(), AndroidGpuHost.eligible);
    }
    final evidence = Directory(
      '${Directory.systemTemp.path}/forge-spatial-evidence',
    );
    late LinePathSceneRuntime runtime;
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('spatial-full-page'),
        child: MaterialApp(
          home: GcodeSpatialPage(
            createScene: (data) => runtime = LinePathSceneRuntime(data),
          ),
        ),
      ),
    );
    for (
      var i = 0;
      i < 100 &&
          runtime.rendering.metrics.renderCalls == 0 &&
          !runtime.rendering.isFaulted;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(runtime.rendering.metrics.lastError, isNull);
    expect(runtime.rendering.metrics.renderCalls, greaterThan(0));
    await evidence.create(recursive: true);
    final geometry = runtime.geometryBuilds;
    expect(geometry, greaterThan(0));
    Future<List<int>> capture(String name, {Finder? finder}) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        finder ?? find.byKey(const Key('spatial-scene-boundary')),
      );
      final image = await boundary.toImage(pixelRatio: 1);
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('${evidence.path}/$name.png').writeAsBytes(
          png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final bytes = rgba!.buffer.asUint8List(
          rgba.offsetInBytes,
          rgba.lengthInBytes,
        );
        var colored = 0;
        for (var i = 0; i < bytes.length; i += 4) {
          if (bytes[i + 1] > bytes[i] + 35 &&
              bytes[i + 1] > bytes[i + 2] + 35) {
            colored++;
          }
        }
        return [colored, image.width, image.height];
      } finally {
        image.dispose();
      }
    }

    final start = await capture('spatial-start');
    tester.widget<Slider>(find.byKey(const Key('spatial-progress'))).onChanged!(
      .65,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final perspective = await capture('spatial-perspective');
    expect(perspective.first, greaterThan(start.first + 30));
    expect(
      tester.widget<Slider>(find.byKey(const Key('spatial-progress'))).value,
      .65,
    );
    for (final view in ['top', 'front', 'side', 'perspective']) {
      await tester.ensureVisible(find.byKey(ValueKey('spatial-view-$view')));
      await tester.tap(find.byKey(ValueKey('spatial-view-$view')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await capture('spatial-$view');
      expect(runtime.rendering.metrics.lastError, isNull);
    }
    await tester.drag(
      find.byKey(const Key('spatial-scene')),
      const Offset(45, 20),
    );
    await tester.pump();
    expect(runtime.geometryBuilds, geometry);
    await binding.watchPerformance(() async {
      await tester.ensureVisible(find.byKey(const Key('spatial-play')));
      await tester.tap(find.byKey(const Key('spatial-play')));
      await tester.pump();
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.tap(find.byKey(const Key('spatial-play')));
      await tester.pump();
    }, reportKey: 'spatialPlayback');
    final playback = binding.reportData!['spatialPlayback'] as Map;
    expect(playback['frame_count'], greaterThan(0));
    // The Android test runner removes app-private files after the test.
    for (final entry in playback.entries) {
      if (entry.value is num) {
        debugPrint('SPATIAL_FRAME ${entry.key}=${entry.value}');
      }
    }
    expect(
      tester.widget<Slider>(find.byKey(const Key('spatial-progress'))).value,
      greaterThan(.65),
    );
    expect(runtime.geometryBuilds, geometry);
    expect(runtime.rendering.metrics.lastError, isNull);
    await tester.ensureVisible(
      find.text('XYZ 直线子集 · 初始位置 (0, 0, 0) mm · Z 向上'),
    );
    await tester.pump();
    await capture(
      'spatial-page',
      finder: find.byKey(const Key('spatial-full-page')),
    );
    final calls = runtime.rendering.metrics.renderCalls;
    await tester.pump(const Duration(milliseconds: 350));
    expect(runtime.rendering.metrics.renderCalls, calls);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 250));
    expect(runtime.rendering.isDisposed, isTrue);
    expect(runtime.rendering.metrics.renderCalls, calls);
    final scene = {
      'geometry_builds': geometry,
      'render_calls': calls,
      'calls_after_dispose': runtime.rendering.metrics.renderCalls,
      'source_segments': runtime.data.segments.length,
      'start_colored_pixels': start.first,
      'played_colored_pixels': perspective.first,
      'image_width': perspective[1],
      'image_height': perspective[2],
      'device_pixel_ratio': tester.view.devicePixelRatio,
      'resource_controller_disposed': runtime.rendering.isDisposed,
    };
    binding.reportData!['spatialScene'] = {
      ...scene,
      'evidence_directory': evidence.path,
    };
    await File(
      '${evidence.path}/metrics.json',
    ).writeAsString(jsonEncode(binding.reportData));
    debugPrint('SPATIAL_SCENE ${jsonEncode(scene)}');
    expect(tester.takeException(), isNull);
  });
}
