import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_forge_app/modules/ui/gcode_visualizer/data/bounded_gcode_reader.dart';

void main() {
  test(
    'exact byte boundary and split UTF-8 sequences decode completely',
    () async {
      final bytes = utf8.encode('; 中文\nG1 X2');
      final source = await readBoundedGcodeBytes(
        Stream.fromIterable([
          bytes.sublist(0, 3),
          bytes.sublist(3, 5),
          bytes.sublist(5),
        ]),
        maxBytes: bytes.length,
      );
      expect(source, '; 中文\nG1 X2');
      expect(
        await readBoundedGcodeBytes(const Stream.empty(), maxBytes: 0),
        '',
      );
    },
  );
  test(
    'overflow cancels subscription before returning any partial source',
    () async {
      var cancelled = 0;
      final controller = StreamController<List<int>>(
        onCancel: () => cancelled++,
      );
      final read = readBoundedGcodeBytes(controller.stream, maxBytes: 4);
      final assertion = expectLater(read, throwsFormatException);
      controller.add([71, 49, 32, 88]);
      controller.add([49]);
      await assertion;
      expect(cancelled, 1);
      await controller.close();
    },
  );
  test('malformed UTF-8 and stream read failures propagate', () async {
    await expectLater(
      readBoundedGcodeBytes(Stream.value([255])),
      throwsFormatException,
    );
    await expectLater(
      readBoundedGcodeBytes(
        Stream.error(const FileSystemException('read failed')),
      ),
      throwsA(isA<FileSystemException>()),
    );
    await expectLater(
      readBoundedGcodeBytes(const Stream.empty(), maxBytes: -1),
      throwsArgumentError,
    );
  });
  test(
    'a file grown after an old metadata check is limited by actual bytes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'gcode-byte-limit-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/sample.nc');
      await file.writeAsString('G1X1');
      expect(await file.length(), lessThan(16));
      await file.writeAsString('G1 X${'1' * 200}');
      await expectLater(
        readBoundedGcodeFile(file.path, maxBytes: 16),
        throwsFormatException,
      );
      await file.writeAsString('G1X2');
      expect(await readBoundedGcodeFile(file.path, maxBytes: 4), 'G1X2');
    },
  );
  test('the default one MiB limit is enforced on file contents', () async {
    final directory = await Directory.systemTemp.createTemp(
      'gcode-mebibyte-limit-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/large.nc');
    await file.writeAsString('X' * (maxGcodeFileBytes + 1));
    await expectLater(readBoundedGcodeFile(file.path), throwsFormatException);
    expect(
      () => readBoundedGcodeFile(file.path, maxBytes: maxGcodeFileBytes + 1),
      throwsArgumentError,
    );
  });
}
