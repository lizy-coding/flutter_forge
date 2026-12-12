import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/domain/spatial_program.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/state/spatial_playback_controller.dart';

void main() {
  final parser = SpatialProgramParser();
  test('XYZ modes, modal motion and source lines use one spatial model', () {
    final p = parser.parse('G21 G90\nN20 G0X0Y0Z5\nG1Z-2F300\nX20\nG91 Y10 Z1');
    expect(p.complete, isTrue);
    expect(p.segments, hasLength(4));
    expect(p.segments[1].length, 7);
    expect(p.segments[1].sourceLine, 3);
    expect(p.segments.last.end.x, 20);
    expect(p.segments.last.end.y, 10);
    expect(p.segments.last.end.z, -1);
    expect(p.segments.last.feed, 300);
  });
  test('inch input and relative moves normalize to mm', () {
    final p = parser.parse('g20g90g1x+1z.5f60\ng91x-.5z.5');
    expect(p.complete, isTrue);
    expect(p.segments.first.end.x, closeTo(25.4, 1e-9));
    expect(p.segments.last.end.x, closeTo(12.7, 1e-9));
    expect(p.segments.last.end.z, closeTo(25.4, 1e-9));
    expect(p.segments.last.feed, closeTo(1524, 1e-9));
  });
  test('comments, program wrappers and M30 do not join separate programs', () {
    final p = parser.parse('%\nG1 X10 (note) ; ignored X999\n%\nG1 X99');
    expect(p.complete, isTrue);
    expect(p.segments.single.end.x, 10);
    expect(parser.parse('G1X10\nM30\nG2X20').complete, isTrue);
    expect(parser.parse('%\nG1X10').complete, isFalse);
  });
  for (final invalid in [
    'G2X20',
    'G0G1X20',
    'G90G91X20',
    'G1 X20 X30',
    'G1 E5',
    'G1 Xabc',
    'G1 X20 (open',
    'G1 F0',
    'G1 X1000000001',
    'G1 F${'9' * 309}',
  ]) {
    test('unsupported block stops at trusted prefix: $invalid', () {
      final p = parser.parse('G1X10\n$invalid\nG1X99');
      expect(p.complete, isFalse);
      expect(p.diagnostic, contains('第 2 行'));
      expect(p.segments, hasLength(1));
      expect(p.segments.single.end.x, 10);
    });
  }
  test('axis-only first block is not silently interpreted', () {
    expect(parser.parse('X10').complete, isFalse);
  });
  test('distance playback preserves vertical segments and endpoints', () {
    final p = parser.parse('G1X3Y4\nZ5');
    expect(p.length, 10);
    expect(p.positionAt(.5).point.z, 0);
    expect(p.positionAt(.5).sourceLine, 2);
    expect(p.positionAt(.75).point.z, 2.5);
    expect(p.positionAt(1).point.z, 5);
    expect(p.positionAt(1).fraction, 1);
    expect(p.progressInsideSegment(1), .75);
    expect(parser.parse('G1X0').segments, isEmpty);
  });
  test(
    'source jumps resolve to the selected segment despite floating point boundaries',
    () {
      final p = parser.parse(spatialSample);
      for (var i = 0; i < p.segments.length; i++) {
        expect(p.positionAt(p.progressInsideSegment(i)).segmentIndex, i);
      }
    },
  );
  test('size and segment limits are explicit', () {
    expect(
      parser.parse(' ' * (SpatialProgramParser.maxCharacters + 1)).complete,
      isFalse,
    );
    final p = parser.parse(
      List.generate(5001, (i) => 'G1 X${i + 1}').join('\n'),
    );
    expect(p.complete, isFalse);
    expect(p.segments, hasLength(5000));
  });

  test(
    'unrepresentable cumulative interval is rejected as a partial prefix',
    () {
      final source = <String>['G90 G1 X1000000000'];
      for (var i = 1; i < 4000; i++) {
        source.add('X${i.isEven ? 1000000000 : 0}');
      }
      source.add('X.000001');
      final p = parser.parse(source.join('\n'));
      expect(p.complete, isFalse);
      expect(p.diagnostic, contains('第 4001 行'));
      expect(p.diagnostic, contains('数值精度'));
      expect(p.segments.length, 4000);
      for (var i = 1; i < p.ends.length; i++) {
        expect(p.ends[i], greaterThan(p.ends[i - 1]));
      }
      expect(p.positionAt(1).fraction, 1);
      expect(p.positionAt(1).point.x, p.segments.last.end.x);
    },
  );
  test(
    '100 percent returns the exact last endpoint despite interval rounding',
    () {
      final p = parser.parse('G1 X1000000000\nX0\nX.0000004');
      expect(p.complete, isTrue);
      expect(p.positionAt(1).fraction, 1);
      expect(identical(p.positionAt(1).point, p.segments.last.end), isTrue);
      expect(p.positionAt(1).point.x, .0000004);
      expect(p.positionAt(1.1).point.x, .0000004);
    },
  );
  test(
    'program construction refuses invalid or collapsed distance boundaries',
    () {
      expect(
        () => SpatialProgram([
          const SpatialSegment(
            SpatialPoint.zero,
            SpatialPoint.zero,
            false,
            1,
            null,
          ),
        ]),
        throwsArgumentError,
      );
      expect(
        () => SpatialProgram([
          const SpatialSegment(
            SpatialPoint.zero,
            SpatialPoint(double.infinity, 0, 0),
            false,
            1,
            null,
          ),
        ]),
        throwsArgumentError,
      );
      expect(
        () => SpatialProgram([
          const SpatialSegment(
            SpatialPoint.zero,
            SpatialPoint(1e9, 0, 0),
            false,
            1,
            null,
          ),
          const SpatialSegment(
            SpatialPoint(1e9, 0, 0),
            SpatialPoint.zero,
            false,
            2,
            null,
          ),
          const SpatialSegment(
            SpatialPoint.zero,
            SpatialPoint(1e-9, 0, 0),
            false,
            3,
            null,
          ),
        ]),
        throwsArgumentError,
      );
    },
  );
  test('tiny representable moves are not lost by squaring underflow', () {
    final value = '0.${'0' * 199}1';
    final p = parser.parse('G1 X$value');
    expect(p.complete, isTrue);
    expect(p.segments, hasLength(1));
    expect(p.length, 1e-200);
    expect(p.positionAt(1).point.x, 1e-200);
  });
  testWidgets('playback, replacement and disposal settle their state', (
    tester,
  ) async {
    final c = SpatialPlaybackController(vsync: tester);
    c.load('G1X3Y4\nZ5');
    c.seek(.75);
    expect(c.position.point.z, 2.5);
    expect(c.activeLine.value, 2);
    c.play();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(c.playing, isFalse);
    expect(c.progress.value, 1);
    c.play();
    expect(c.progress.value, 0);
    c.load('G1Z10');
    expect(c.progress.value, 0);
    expect(c.playing, isFalse);
    c.dispose();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
