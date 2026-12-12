import 'dart:typed_data';
import 'dart:ui';
import 'package:gcode_core/gcode_core.dart';

enum RasterSampleKind { gradient, hatch, checker }

ExposureBitmap buildRasterSample(
  RasterSampleKind kind, {
  bool reverse = false,
}) {
  const width = 96, height = 64;
  final samples = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      samples[y * width + x] = switch (kind) {
        RasterSampleKind.gradient =>
          (255 * x / (width - 1) * (.3 + .7 * y / (height - 1))).round(),
        RasterSampleKind.hatch => x % 16 < 2 || y % 16 < 2 ? 255 : 0,
        RasterSampleKind.checker => (x ~/ 8 + y ~/ 8).isEven ? 255 : 0,
      };
    }
  }
  return ExposureBitmap(
    width: width,
    height: height,
    samples: samples,
    origin: const Offset(0, 32),
    columnStep: const Offset(.5, 0),
    rowStep: const Offset(0, -.5),
    firstRowRightToLeft: reverse,
  );
}
