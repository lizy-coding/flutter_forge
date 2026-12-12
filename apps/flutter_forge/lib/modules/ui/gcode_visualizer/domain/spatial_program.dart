export 'package:gcode_core/gcode_spatial.dart';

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
