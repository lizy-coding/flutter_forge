import 'dart:math' as math;

const spatialSample = '''; XYZ 直线实验：毫米、初始位置 (0, 0, 0)
G21 G90
G0 X-30 Y-20 Z12
G1 Z0 F300
G1 X30 Y-20 Z0 F1200
Y20 Z5
X-30 Z10
Y-20 Z15
X30 Z20
Y20 Z25
X-30 Z30
G0 Z42
X0 Y0
G1 Z32 F300
G91
G1 X15 Y0 Z-6
Y15 Z-6
X-15 Z-6
Y-15 Z-6
G90
G0 Z45
M30
''';

class SpatialPoint {
  const SpatialPoint(this.x, this.y, this.z);
  static const zero = SpatialPoint(0, 0, 0);
  final double x, y, z;
  SpatialPoint lerp(SpatialPoint other, double t) => SpatialPoint(
    x + (other.x - x) * t,
    y + (other.y - y) * t,
    z + (other.z - z) * t,
  );
  double distanceTo(SpatialPoint other) {
    final dx = (other.x - x).abs(),
        dy = (other.y - y).abs(),
        dz = (other.z - z).abs();
    final scale = math.max(dx, math.max(dy, dz));
    if (scale == 0 || !scale.isFinite) return scale;
    // Scale first so squaring tiny or large components does not lose the move.
    return scale *
        math.sqrt(
          math.pow(dx / scale, 2) +
              math.pow(dy / scale, 2) +
              math.pow(dz / scale, 2),
        );
  }
}

class SpatialSegment {
  const SpatialSegment(
    this.start,
    this.end,
    this.rapid,
    this.sourceLine,
    this.feed,
  );
  final SpatialPoint start, end;
  final bool rapid;
  final int sourceLine;
  final double? feed;
  double get length => start.distanceTo(end);
}

class SpatialPosition {
  const SpatialPosition(
    this.point,
    this.segmentIndex,
    this.fraction,
    this.sourceLine,
  );
  final SpatialPoint point;
  final int segmentIndex, sourceLine;
  final double fraction;
}

class SpatialProgram {
  SpatialProgram(List<SpatialSegment> segments, {this.diagnostic})
    : segments = List.unmodifiable(segments) {
    var distance = 0.0;
    final boundaries = <double>[];
    for (final segment in this.segments) {
      if (![
        segment.start.x,
        segment.start.y,
        segment.start.z,
        segment.end.x,
        segment.end.y,
        segment.end.z,
      ].every((v) => v.isFinite)) {
        throw ArgumentError('Spatial segment endpoints must be finite.');
      }
      final next = _nextDistance(distance, segment.length);
      if (next == null) {
        throw ArgumentError(
          'Spatial distance boundaries must be finite and strictly increasing.',
        );
      }
      boundaries.add(next);
      distance = next;
    }
    ends = List.unmodifiable(boundaries);
  }
  final List<SpatialSegment> segments;
  late final List<double> ends;
  final String? diagnostic;
  bool get complete => diagnostic == null;
  double get length => ends.isEmpty ? 0 : ends.last;

  SpatialPosition positionAt(double progress) {
    if (segments.isEmpty) {
      return const SpatialPosition(SpatialPoint.zero, -1, 0, 0);
    }
    final value = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    if (value >= 1) {
      final last = segments.length - 1;
      return SpatialPosition(
        segments[last].end,
        last,
        1,
        segments[last].sourceLine,
      );
    }
    final distance = value * length;
    var low = 0, high = ends.length - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (ends[mid] <= distance) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final start = low == 0 ? 0.0 : ends[low - 1];
    final fraction = ((distance - start) / (ends[low] - start)).clamp(0.0, 1.0);
    return SpatialPosition(
      segments[low].start.lerp(segments[low].end, fraction),
      low,
      fraction,
      segments[low].sourceLine,
    );
  }

  // An interior point avoids round-trip division rounding onto the prior line.
  double progressInsideSegment(int index) {
    final start = index == 0 ? 0.0 : ends[index - 1];
    return (start + (ends[index] - start) / 2) / length;
  }
}

double? _nextDistance(double start, double segmentLength) {
  if (!segmentLength.isFinite || segmentLength <= 0) return null;
  final next = start + segmentLength;
  return next.isFinite && next > start ? next : null;
}

// Explicit experimental subset, independent of the BSL timing interpreter.
// Unsupported blocks stop interpretation so no invented bridge is drawn.
class SpatialProgramParser {
  static const maxCharacters = 1024 * 1024;
  static const maxLines = 10000;
  static const maxSegments = 5000;
  static final _word = RegExp(r'([A-Za-z])([+-]?(?:\d+\.?\d*|\.\d+))');

  SpatialProgram parse(String source) {
    final segments = <SpatialSegment>[];
    if (source.length > maxCharacters) {
      return SpatialProgram(segments, diagnostic: '实验输入上限为 1 MiB 字符。');
    }
    var current = SpatialPoint.zero;
    var absolute = true;
    var units = 1.0;
    bool? rapid;
    double? feed;
    var distance = 0.0;
    var percentOpened = false;
    var ended = false;
    final lines = source.split('\n');
    if (lines.length > maxLines) {
      return SpatialProgram(segments, diagnostic: '实验输入上限为 $maxLines 行。');
    }
    for (var i = 0; i < lines.length; i++) {
      try {
        final text = _stripComments(lines[i]).replaceAll(RegExp(r'\s+'), '');
        if (text.isEmpty) continue;
        if (text == '%') {
          if (percentOpened) {
            ended = true;
            break;
          }
          if (rapid != null || segments.isNotEmpty) {
            throw const FormatException('% 必须位于程序开始');
          }
          percentOpened = true;
          continue;
        }
        final words = <String, double>{};
        final codes = <int>[];
        int? endCode;
        var cursor = 0;
        for (final match in _word.allMatches(text)) {
          if (match.start != cursor) throw const FormatException('无法识别的字符或数值');
          cursor = match.end;
          final letter = match[1]!.toUpperCase();
          final value = double.parse(match[2]!);
          if (!value.isFinite) throw const FormatException('数值必须有限');
          if (letter == 'G' || letter == 'M') {
            if (value != value.truncateToDouble()) {
              throw const FormatException('此实验不支持小数指令编号');
            }
            final code = value.toInt();
            if (letter == 'G') {
              codes.add(code);
            } else {
              if (endCode != null || (code != 2 && code != 30)) {
                throw const FormatException('仅支持 M2/M30 程序结束');
              }
              endCode = code;
            }
          } else {
            if (!const {'X', 'Y', 'Z', 'F', 'N'}.contains(letter)) {
              throw FormatException('不支持参数 $letter');
            }
            if (words.containsKey(letter)) {
              throw FormatException('重复参数 $letter');
            }
            if (letter == 'N' &&
                (value < 0 || value != value.truncateToDouble())) {
              throw const FormatException('N 必须为非负整数');
            }
            words[letter] = value;
          }
        }
        if (cursor != text.length || cursor == 0) {
          throw const FormatException('不支持宏、表达式或该行格式');
        }
        var nextAbsolute = absolute, nextUnits = units;
        var nextRapid = rapid;
        final groups = <int>{};
        for (final code in codes) {
          final group = switch (code) {
            0 || 1 => 1,
            20 || 21 => 2,
            90 || 91 => 3,
            _ => 0,
          };
          if (group == 0) throw FormatException('不支持 G$code，已停止后续轨迹解释');
          if (!groups.add(group)) throw const FormatException('同一模态组存在冲突指令');
          if (group == 1) nextRapid = code == 0;
          if (group == 2) nextUnits = code == 20 ? 25.4 : 1;
          if (group == 3) nextAbsolute = code == 90;
        }
        var nextFeed = feed;
        if (words['F'] case final double value) {
          if (value <= 0) throw const FormatException('F 必须大于零');
          nextFeed = value * nextUnits;
          if (!nextFeed.isFinite) throw const FormatException('F 单位换算后必须有限');
        }
        final moving = words.keys.any((k) => const {'X', 'Y', 'Z'}.contains(k));
        if (moving && nextRapid == null) {
          throw const FormatException('坐标行之前必须指定 G0/G1');
        }
        double axis(String name, double old) {
          final value = words[name];
          return value == null
              ? old
              : (nextAbsolute ? 0 : old) + value * nextUnits;
        }

        final next = SpatialPoint(
          axis('X', current.x),
          axis('Y', current.y),
          axis('Z', current.z),
        );
        if ([next.x, next.y, next.z].any((v) => !v.isFinite || v.abs() > 1e9)) {
          throw const FormatException('坐标超出实验范围 ±10⁹ mm');
        }
        final segmentLength = current.distanceTo(next);
        if (moving && segmentLength > 0) {
          if (segments.length == maxSegments) {
            throw const FormatException('实验上限为 5000 条运动段');
          }
          final nextDistance = _nextDistance(distance, segmentLength);
          if (nextDistance == null) {
            throw const FormatException('累计路程无法以当前数值精度区分此运动段');
          }
          segments.add(
            SpatialSegment(current, next, nextRapid!, i + 1, nextFeed),
          );
          distance = nextDistance;
        }
        current = next;
        absolute = nextAbsolute;
        units = nextUnits;
        rapid = nextRapid;
        feed = nextFeed;
        if (endCode != null) {
          ended = true;
          break;
        }
      } on FormatException catch (error) {
        return SpatialProgram(
          segments,
          diagnostic: '第 ${i + 1} 行：${error.message}。仅保留此前可信轨迹。',
        );
      }
    }
    return SpatialProgram(
      segments,
      diagnostic: percentOpened && !ended ? '程序 % 包装未闭合；仅保留此前可信轨迹。' : null,
    );
  }

  String _stripComments(String line) {
    final out = StringBuffer();
    var comment = false;
    for (final rune in line.runes) {
      if (rune == 59 && !comment) break;
      if (rune == 40) {
        if (comment) throw const FormatException('不支持嵌套括号注释');
        comment = true;
      } else if (rune == 41) {
        if (!comment) throw const FormatException('多余的注释右括号');
        comment = false;
      } else if (!comment) {
        out.writeCharCode(rune);
      }
    }
    if (comment) throw const FormatException('注释括号未闭合');
    return out.toString();
  }
}
