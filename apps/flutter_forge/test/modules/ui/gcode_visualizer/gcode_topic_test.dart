import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gcode_core/gcode_core.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/domain/gcode_comparison.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_topic_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_comparison_page.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/pages/gcode_raster_page.dart';
import 'support/fake_line_scene.dart';

void main() {
  for (final width in [360.0, 1280.0]) {
    testWidgets('topic has four usable entries at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: GcodeTopicPage(
            createScene: (data) => FakeLineScene(data),
            projectionViewBuilder: (_, _) =>
                const ColoredBox(color: Color(0xffeef2ff)),
            rasterCanvasBuilder: (_, _) =>
                const ColoredBox(color: Color(0xffeef2ff)),
          ),
        ),
      );
      for (final entry in const [
        ('2d', 'G-code 解析与轨迹动画'),
        ('raster', 'G-code 曝光光栅实验'),
        ('3d', 'G-code 三维空间实验'),
        ('compare', 'G-code 同源横向对比'),
      ]) {
        final key = find.byKey(ValueKey('gcode-topic-${entry.$1}'));
        await tester.ensureVisible(key);
        await tester.tap(key);
        await tester.pumpAndSettle();
        expect(find.text(entry.$2), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('G-code 轨迹实验专题'), findsOneWidget);
      }
    });
  }
  for (final width in [360.0, 1280.0]) {
    testWidgets(
      'comparison synchronizes both views without replacing the model at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1500);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final scenes = <FakeLineScene>[];
        final adapters = <SpatialProjection>[];
        final progress = <double>[];
        await tester.pumpWidget(
          MaterialApp(
            home: GcodeComparisonPage(
              createScene: (data) {
                final s = FakeLineScene(data);
                scenes.add(s);
                return s;
              },
              projectionViewBuilder: (p, value) {
                adapters.add(p);
                progress.add(value);
                return const ColoredBox(color: Color(0xffeef2ff));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final model = adapters.last;
        tester
            .widget<Slider>(find.byKey(const Key('comparison-progress')))
            .onChanged!(.65);
        await tester.pump();
        expect(progress.last, .65);
        expect(identical(model, adapters.last), isTrue);
        expect(scenes.length, 1);
        expect(scenes.single.index, model.program.positionAt(.65).segmentIndex);
        expect(find.byKey(const Key('comparison-z-warning')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('comparison-source')));
        await tester.enterText(
          find.byKey(const Key('comparison-source')),
          'G0 X0 Y0 Z10\nG1 Z0\nG1 X20',
        );
        await tester.ensureVisible(find.byKey(const Key('comparison-parse')));
        await tester.tap(find.byKey(const Key('comparison-parse')));
        await tester.pumpAndSettle();
        expect(scenes.first.disposed, isTrue);
        expect(adapters.last.segments.length, 3);
        expect(find.text('1 条 XY 段'), findsOneWidget);
        expect(find.text('3 条 XYZ 段'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        expect(scenes.every((s) => s.disposed), isTrue);
      },
    );
  }
  testWidgets('raster playback reuses data and sample switching replaces it', (
    tester,
  ) async {
    final images = <ExposureBitmap>[];
    await tester.pumpWidget(
      MaterialApp(
        home: GcodeRasterPage(
          canvasBuilder: (image, _) {
            images.add(image);
            return const ColoredBox(color: Color(0xffeef2ff));
          },
        ),
      ),
    );
    final initial = images.last;
    tester.widget<Slider>(find.byKey(const Key('raster-progress'))).onChanged!(
      .5,
    );
    await tester.pump();
    expect(identical(initial, images.last), isTrue);
    expect(find.text('已完成行：32/64 · 50%'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('raster-checker')));
    await tester.tap(find.byKey(const Key('raster-checker')));
    await tester.pump();
    expect(identical(initial, images.last), isFalse);
    await tester.tap(find.byKey(const Key('raster-reverse')));
    await tester.pump();
    expect(images.last.firstRowRightToLeft, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
