import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/domain/gcode_comparison.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/domain/spatial_program.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/domain/raster_samples.dart';

void main() {
  test(
    'same-source projection keeps pure Z segments and their playback interval',
    () {
      const source = 'G0 X0 Y0 Z10\nG1 Z0 F600\nG1 X20 Y0';
      final program = SpatialProgramParser().parse(source);
      final comparison = GcodeComparison(source, program);
      expect(comparison.legacy!.errors, isEmpty);
      expect(comparison.legacyZLines, 2);
      expect(comparison.legacySegmentCount, 1);
      expect(comparison.projection.segments.length, 3);
      expect(comparison.projection.progressFor(.375), .5);
      expect(program.positionAt(.375).point.z, 5);
      expect(comparison.projection.segments[1].start.x, 0);
      expect(comparison.projection.segments[1].end.x, 0);
    },
  );
  for (final sample in comparisonSamples.entries) {
    test('XY head follows the XYZ head for ${sample.key}', () {
      final program = SpatialProgramParser().parse(sample.value);
      final projection = SpatialProjection(program, sample.value);
      expect(program.complete, isTrue);
      expect(projection.segments.length, program.segments.length);
      for (final p in [0.0, .01, .13, .3, .65, .9, 1.0]) {
        final mapped = projection.progressFor(p) * projection.segments.length;
        final index = mapped.floor().clamp(0, projection.segments.length - 1);
        final t = (mapped - index).clamp(0.0, 1.0);
        final segment = projection.segments[index];
        final expected = program.positionAt(p).point;
        expect(
          segment.start.x + (segment.end.x - segment.start.x) * t,
          closeTo(expected.x, 1e-7),
        );
        expect(
          segment.start.y + (segment.end.y - segment.start.y) * t,
          closeTo(expected.y, 1e-7),
        );
      }
    });
  }
  test('unsupported input renders only the common trusted prefix', () {
    const source = 'G1 X10\nG2 X20\nG1 X30';
    final program = SpatialProgramParser().parse(source);
    final c = GcodeComparison(source, program);
    expect(c.legacySegmentCount, 2);
    expect(c.projection.segments.length, 1);
    expect(c.projection.segments.single.end.x, 10);
    expect(program.complete, isFalse);
  });
  test('out-of-bounds input does not run a second unbounded parser', () {
    final source = ' ' * (SpatialProgramParser.maxCharacters + 1);
    expect(
      GcodeComparison(source, SpatialProgramParser().parse(source)).legacy,
      isNull,
    );
  });
  for (final kind in RasterSampleKind.values) {
    test('raster $kind is bounded immutable exposure data', () {
      final image = buildRasterSample(kind, reverse: true);
      expect(image.width, 96);
      expect(image.samples.length, 6144);
      expect(image.samples.any((x) => x > 0), isTrue);
      expect(image.samples.any((x) => x == 0), isTrue);
      expect(image.bounds.maxX, 48);
      expect(image.bounds.minY, 0);
      expect(image.firstRowRightToLeft, isTrue);
      expect(() => image.samples[0] = 0, throwsUnsupportedError);
    });
  }
}
