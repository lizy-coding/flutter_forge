import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const maxGcodeFileBytes = 1024 * 1024;

/// Reads at most [maxBytes] of UTF-8 source, rejecting a larger actual stream.
///
/// The extra byte detects overflow even when the file grows or is replaced
/// after selection. No file-length snapshot is used as an allocation bound.
Future<String> readBoundedGcodeFile(
  String path, {
  int maxBytes = maxGcodeFileBytes,
}) {
  if (maxBytes < 0 || maxBytes > maxGcodeFileBytes) {
    throw ArgumentError.value(maxBytes, 'maxBytes');
  }
  return readBoundedGcodeBytes(
    File(path).openRead(0, maxBytes + 1),
    maxBytes: maxBytes,
  );
}

/// Collects a bounded source stream and cancels its subscription on overflow.
///
/// UTF-8 decoding happens after collection, preserving split multibyte words.
/// Read and decode failures propagate instead of returning partial source.
Future<String> readBoundedGcodeBytes(
  Stream<List<int>> stream, {
  int maxBytes = maxGcodeFileBytes,
}) async {
  if (maxBytes < 0 || maxBytes > maxGcodeFileBytes) {
    throw ArgumentError.value(maxBytes, 'maxBytes');
  }
  final bytes = BytesBuilder(copy: true);
  var size = 0;
  await for (final chunk in stream) {
    if (chunk.length > maxBytes - size) {
      throw FormatException(
        maxBytes == maxGcodeFileBytes
            ? '实验文件上限为 1 MiB（实际读取字节数）'
            : '输入超过 $maxBytes 字节上限',
      );
    }
    size += chunk.length;
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}
