import 'package:gcode_core/gcode_core.dart';
import 'spatial_program.dart';

export 'package:gcode_core/gcode_core.dart' show SpatialProjection;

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
