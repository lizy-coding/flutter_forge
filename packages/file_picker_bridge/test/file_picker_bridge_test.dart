import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Android uses selected bytes even with a path-like display name',
      (tester) async {
    final picked = PickedFile(
        path: 'cache/example.nc',
        file: XFile.fromData(Uint8List.fromList([71, 49])));
    expect(picked.hasLocalPath, isFalse);
    expect(await picked.openRead(3).single, [71, 49]);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  group('PickedFile.openRead', () {
    const limit = 1024 * 1024;

    test('Android memory file shorter than the read limit stops at EOF',
        () async {
      final bytes = Uint8List.fromList('G1 X3 Y4\nG91\nG1 Z2\n'.codeUnits);
      final picked = PickedFile(
        path: 'cache/ForgeQA1218.txt',
        file: XFile.fromData(bytes, length: bytes.length),
      );
      expect(await picked.openRead(limit + 1).expand((b) => b).toList(), bytes);
    });

    for (final size in [0, limit, limit + 1, limit + 2]) {
      test('preserves the overflow probe for $size bytes', () async {
        final picked =
            PickedFile(path: '', file: XFile.fromData(Uint8List(size)));
        final count = await picked
            .openRead(limit + 1)
            .fold<int>(0, (total, chunk) => total + chunk.length);
        expect(count, size > limit ? limit + 1 : size);
      });
    }
  });

  test('bounded read uses the selected object even without a local path',
      () async {
    final file = PickedFile(
      path: '',
      file: XFile.fromData(Uint8List.fromList([65, 66, 67]), name: 'a.nc'),
    );
    expect(await file.openRead(2).expand((chunk) => chunk).toList(), [65, 66]);
  });

  group('createFilePickerService', () {
    test('selects the file selector implementation on Windows', () {
      expect(
        createFilePickerService(platform: TargetPlatform.windows, web: false),
        isA<FileSelectorFilePicker>(),
      );
    });

    test('selects the file selector implementation on Android', () {
      expect(
        createFilePickerService(platform: TargetPlatform.android, web: false),
        isA<FileSelectorFilePicker>(),
      );
    });

    test('keeps the MethodChannel implementation on macOS', () {
      expect(
        createFilePickerService(platform: TargetPlatform.macOS, web: false),
        isA<MethodChannelFilePicker>(),
      );
    });

    test('selects the file selector implementation on Web', () {
      final picker = createFilePickerService(
        platform: TargetPlatform.macOS,
        web: true,
      );

      expect(picker, isA<FileSelectorFilePicker>());
      expect((picker as FileSelectorFilePicker).filterExtensions, isFalse);
    });
  });

  group('fileSelectorTypeGroupForExtensions', () {
    test('uses no type group when all file types are allowed', () {
      expect(fileSelectorTypeGroupForExtensions(const []), isNull);
    });

    test('maps allowed extensions to one XTypeGroup', () {
      final group = fileSelectorTypeGroupForExtensions(
        const ['.gcode', 'nc'],
      );

      expect(group, isNotNull);
      expect(group!.extensions, equals(['gcode', 'nc']));
    });
  });
}
