import 'dart:math' show min;

import 'package:file_selector/file_selector.dart' show XFile;

class PickedFile {
  const PickedFile({
    required this.path,
    this.name,
    this.file,
  });

  final String path;
  final String? name;
  final XFile? file;

  /// Read at most [end] bytes from the selected file, stopping at EOF.
  Stream<List<int>> openRead(int end) async* {
    final source = file ?? XFile(path);
    // Android's in-memory XFile uses sublist, which rejects ends past EOF.
    final stop = min(end, await source.length());
    if (stop == 0) return;
    yield* source.openRead(0, stop);
  }
}

abstract class FilePickerService {
  Future<PickedFile?> pickFile({
    List<String> allowedExtensions = const [],
    String? title,
    String? message,
  });
}
