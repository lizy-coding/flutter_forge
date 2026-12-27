import 'dart:async';

import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:gcode_core/gcode_core.dart'
    if (dart.library.js_interop) 'bounded_gcode_reader_web.dart'
    show maxGcodeFileBytes, readBoundedGcodeBytes;

export 'package:gcode_core/gcode_core.dart'
    if (dart.library.js_interop) 'bounded_gcode_reader_web.dart'
    show maxGcodeFileBytes, readBoundedGcodeFile, readBoundedGcodeBytes;

/// Owns one selected document. Cancelling must interrupt a silent stream,
/// not wait for the next event or return the already received prefix.
class GcodeDocumentRead {
  StreamIterator<List<int>>? _iterator;
  bool _cancelled = false;

  Future<String?> read(PickedFile document) async {
    if (_cancelled) return null;
    final text = await readBytes(document.openRead(maxGcodeFileBytes + 1));
    return _cancelled ? null : text?.replaceAll(RegExp(r'\r\n?'), '\n');
  }

  Future<String?> readBytes(Stream<List<int>> bytes) async {
    if (_cancelled) return null;
    final iterator = _iterator = StreamIterator(bytes);
    Stream<List<int>> chunks() async* {
      while (!_cancelled && await iterator.moveNext()) {
        yield iterator.current;
      }
    }

    try {
      final text = await readBoundedGcodeBytes(chunks());
      return _cancelled ? null : text;
    } catch (_) {
      if (_cancelled) return null;
      rethrow;
    } finally {
      iterator.cancel().ignore();
      _iterator = null;
    }
  }

  void cancel() {
    _cancelled = true;
    _iterator?.cancel().ignore();
  }
}

String gcodeFileError(Object error) {
  switch (FilePickerFailure.from(error)) {
    case FilePickerFailure.denied:
      return '读取被拒绝，请重新选择可读取的文件。';
    case FilePickerFailure.unavailable:
      return '文件选择器不可用，请粘贴 G-code 源码后解析。';
    case FilePickerFailure.other:
      break;
  }
  if (error is FormatException) {
    if (error.message.contains('1 MiB')) {
      return '文件超过 1 MiB，请缩小文件后重试。';
    }
    return '文件编码无法识别，请另存为 UTF-8 后重试。';
  }
  return '无法读取文件，请检查文件是否存在、是否有读取权限，然后重新选择。';
}
