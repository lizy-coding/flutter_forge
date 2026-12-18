export 'package:gcode_core/gcode_core.dart'
    if (dart.library.js_interop) 'bounded_gcode_reader_web.dart'
    show maxGcodeFileBytes, readBoundedGcodeFile, readBoundedGcodeBytes;

String gcodeFileError(Object error) {
  if (error is FormatException) {
    if (error.message.contains('1 MiB')) {
      return '文件超过 1 MiB，请缩小文件后重试。';
    }
    return '文件编码无法识别，请另存为 UTF-8 后重试。';
  }
  return '无法读取文件，请检查文件是否存在、是否有读取权限，然后重新选择。';
}
