import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Only the disposable profile application shares its endpoint with the host.
/// Keep it in the app sandbox, out of logcat and the measurement report.
Future<void> publishGpuDriverEndpoint() async {
  if (!const bool.fromEnvironment('FORGE_GPU_TEST') ||
      !Platform.isAndroid ||
      !kProfileMode) {
    return;
  }
  final uri = (await Service.getInfo()).serverUri;
  if (uri == null) throw StateError('Profile VM service is unavailable');
  final file = File('${Directory.systemTemp.path}/forge-driver.json');
  await File(
    '${file.path}.tmp',
  ).writeAsString(jsonEncode({'pid': pid, 'uri': uri.toString()}));
  await File('${file.path}.tmp').rename(file.path);
}
