import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_topic_page.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'G-code topic entries and shared XY/XYZ comparison render on macOS',
    (tester) async {
      expect(defaultTargetPlatform, TargetPlatform.macOS);
      final scenes = <LinePathSceneRuntime>[];
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('topic-evidence-root'),
          child: MaterialApp(
            home: GcodeTopicPage(
              createScene: (data) {
                final scene = LinePathSceneRuntime(data);
                scenes.add(scene);
                return scene;
              },
            ),
          ),
        ),
      );
      await binding.setSurfaceSize(const Size(1280, 1000));
      addTearDown(() => binding.setSurfaceSize(null));
      await tester.pumpAndSettle();
      final evidence = Directory(
        '${Directory.systemTemp.path}/forge-gcode-topic-evidence',
      );
      await evidence.create(recursive: true);
      Future<int> capture(
        String name,
        Key key, {
        bool grayscale = false,
      }) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${evidence.path}/$name.png').writeAsBytes(
            png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
          final raw = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final pixels = raw!.buffer.asUint8List(
            raw.offsetInBytes,
            raw.lengthInBytes,
          );
          var ink = 0;
          for (var i = 0; i < pixels.length; i += 4) {
            final grayInk =
                (pixels[i] - pixels[i + 1]).abs() < 5 &&
                (pixels[i + 1] - pixels[i + 2]).abs() < 5 &&
                pixels[i] < 150;
            final greenInk =
                pixels[i + 1] > pixels[i] + 30 &&
                pixels[i + 1] > pixels[i + 2] + 30;
            if (grayscale ? grayInk : greenInk) {
              ink++;
            }
          }
          return ink;
        } finally {
          image.dispose();
        }
      }

      Future<void> open(String id) async {
        final entry = find.byKey(ValueKey('gcode-topic-$id'));
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await tester.pumpAndSettle();
      }

      await capture('topic-home', const Key('topic-evidence-root'));
      await open('2d');
      for (
        var i = 0;
        i < 60 && find.textContaining('指令列表').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('G-code 解析与轨迹动画'), findsOneWidget);
      expect(find.textContaining('指令列表'), findsOneWidget);
      expect(find.textContaining('GPU 绘制不可用'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await open('raster');
      tester
          .widget<Slider>(find.byKey(const Key('raster-progress')))
          .onChanged!(.75);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('GPU 光栅不可用'), findsNothing);
      final raster = await capture(
        'topic-raster',
        const Key('raster-canvas-boundary'),
        grayscale: true,
      );
      expect(raster, greaterThan(100));
      await capture('topic-raster-page', const Key('topic-evidence-root'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await open('3d');
      for (
        var i = 0;
        i < 60 && scenes.last.rendering.metrics.renderCalls == 0;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scenes.last.rendering.metrics.lastError, isNull);
      expect(scenes.last.rendering.metrics.renderCalls, greaterThan(0));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(scenes.last.rendering.isDisposed, isTrue);
      await open('compare');
      for (
        var i = 0;
        i < 60 && scenes.last.rendering.metrics.renderCalls == 0;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final runtime = scenes.last;
      expect(runtime.rendering.metrics.lastError, isNull);
      final geometry = runtime.geometryBuilds;
      final beforeXY = await capture(
        'comparison-xy-start',
        const Key('comparison-xy-boundary'),
      );
      final beforeXYZ = await capture(
        'comparison-xyz-start',
        const Key('spatial-scene-boundary'),
      );
      tester
          .widget<Slider>(find.byKey(const Key('comparison-progress')))
          .onChanged!(.65);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final afterXY = await capture(
        'comparison-xy-played',
        const Key('comparison-xy-boundary'),
      );
      final afterXYZ = await capture(
        'comparison-xyz-played',
        const Key('spatial-scene-boundary'),
      );
      expect(afterXY, greaterThan(beforeXY + 30));
      expect(afterXYZ, greaterThan(beforeXYZ + 30));
      expect(runtime.geometryBuilds, geometry);
      expect(find.byKey(const Key('comparison-z-warning')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('comparison-xy-boundary'))).dx,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('spatial-scene-boundary'))).dx,
        ),
      );
      await capture('topic-comparison', const Key('topic-evidence-root'));
      await binding.watchPerformance(() async {
        await tester.ensureVisible(find.byKey(const Key('comparison-play')));
        await tester.tap(find.byKey(const Key('comparison-play')));
        await tester.pump();
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.tap(find.byKey(const Key('comparison-play')));
        await tester.pump();
      }, reportKey: 'topicComparisonPlayback');
      expect(runtime.geometryBuilds, geometry);
      expect(runtime.rendering.metrics.lastError, isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(runtime.rendering.isDisposed, isTrue);
      binding.reportData!['topic'] = {
        'logical_test_viewport': [1280, 1000],
        'native_device_pixel_ratio': tester.view.devicePixelRatio,
        'evidence_directory': evidence.path,
        'raster_gray_ink_pixels': raster,
        'xy_before': beforeXY,
        'xy_after': afterXY,
        'xyz_before': beforeXYZ,
        'xyz_after': afterXYZ,
        'spatial_geometry_builds': geometry,
        'all_scenes_disposed': scenes.every((s) => s.rendering.isDisposed),
        'scope':
            'Native macOS GPU with explicit logical test viewport; not native window resize or DPI acceptance.',
      };
      await File(
        '${evidence.path}/metrics.json',
      ).writeAsString(jsonEncode(binding.reportData));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );
}
