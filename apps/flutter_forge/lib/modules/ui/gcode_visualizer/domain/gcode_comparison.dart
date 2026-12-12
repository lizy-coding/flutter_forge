import 'package:gcode_core/gcode_core.dart';
import 'spatial_program.dart';

const planarComparisonSample = '''; XY 兼容样例，毫米原点
G90
G0 X0 Y0
G1 X40 Y0 F1200
G1 X40 Y30
G1 X0 Y30
G1 X0 Y0
''';
const modalComparisonSample = '''; 多模态和继承样例
N10 G21 G90 G0 X0 Y0 Z5
N20 G1 Z0 F300
N30 X20 Y0 Z5
N40 G91 Y10 Z-2
M30
''';
const comparisonSamples = <String, String>{
  'XYZ 升降与斜线': spatialSample,
  'XY 兼容样例': planarComparisonSample,
  '多模态与继承': modalComparisonSample,
};

/// An XY rendering adapter over an already interpreted XYZ program.
/// Keeps pure-Z segments as degenerate XY segments so playback stays aligned.
class SpatialProjection {
  SpatialProjection(this.program, String source) {
    final lines = source.split('\n');
    var extent = GcodeBounds.zero;
    segments = List.unmodifiable(
      program.segments.map((s) {
        extent = extent.expand(s.start.x, s.start.y).expand(s.end.x, s.end.y);
        return ToolpathSegment(
          start: MachinePosition(
            x: s.start.x,
            y: s.start.y,
            feedRate: s.feed ?? 0,
          ),
          end: MachinePosition(x: s.end.x, y: s.end.y, feedRate: s.feed ?? 0),
          type: s.rapid ? GcodeSegmentType.rapid : GcodeSegmentType.linear,
          command: GcodeCommand(
            lineNumber: s.sourceLine,
            rawLine: lines[s.sourceLine - 1],
            code: s.rapid ? 'G0' : 'G1',
            params: {'X': s.end.x, 'Y': s.end.y},
          ),
        );
      }),
    );
    bounds = extent;
  }
  final SpatialProgram program;
  late final List<ToolpathSegment> segments;
  late final GcodeBounds bounds;
  double progressFor(double commonProgress) {
    if (segments.isEmpty) return 0;
    final position = program.positionAt(commonProgress);
    return ((position.segmentIndex + position.fraction) / segments.length)
        .clamp(0.0, 1.0);
  }
}

class GcodeComparison {
  GcodeComparison(String source, this.program)
    : projection = SpatialProjection(program, source) {
    // Bound legacy parsing as well; exceeding a limit must not look like a pass.
    if (source.length <= SpatialProgramParser.maxCharacters &&
        source.split('\n').length <= SpatialProgramParser.maxLines) {
      legacy = GcodeParser().parse(source);
      legacySegmentCount = ToolpathBuilder.build(legacy!.commands).length;
      legacyZLines = legacy!.commands
          .where((c) => c.params.containsKey('Z'))
          .length;
    }
  }
  final SpatialProgram program;
  final SpatialProjection projection;
  GcodeParseResult? legacy;
  int legacySegmentCount = 0;
  int legacyZLines = 0;
}
