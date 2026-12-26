import 'dart:math' show min;

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum FilePickerFailure {
  denied,
  unavailable,
  other;

  static FilePickerFailure from(Object error) {
    if (error is MissingPluginException) return unavailable;
    if (error is! PlatformException) return other;
    return switch (error.code.toLowerCase()) {
      'permission_denied' ||
      'access_denied' ||
      'read_permission_denied' =>
        denied,
      'unavailable' ||
      'not_available' ||
      'not_implemented' ||
      'channel-error' =>
        unavailable,
      _ => other,
    };
  }
}

class PickedFile {
  const PickedFile({
    required this.path,
    this.name,
    this.file,
  });

  final String path;
  final String? name;
  final XFile? file;

  /// Android's selector constructs XFile.fromData. Its path can be just
  /// a display name, even when it looks like a filesystem path.
  bool get hasLocalPath =>
      !kIsWeb &&
      path.trim().isNotEmpty &&
      !path.toLowerCase().startsWith('content:') &&
      !(file != null && defaultTargetPlatform == TargetPlatform.android);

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
