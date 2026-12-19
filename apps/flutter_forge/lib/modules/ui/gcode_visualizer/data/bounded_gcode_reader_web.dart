import 'dart:convert';
import 'dart:typed_data';

const maxGcodeFileBytes = 1024 * 1024;

Future<String> readBoundedGcodeBytes(Stream<List<int>> stream) async {
  final bytes = BytesBuilder();
  await for (final chunk in stream) {
    if (chunk.length > maxGcodeFileBytes - bytes.length) {
      throw const FormatException('文件超过 1 MiB');
    }
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}
