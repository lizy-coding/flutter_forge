import 'package:device_info_plus/device_info_plus.dart';

/// Static host prerequisites only. The renderer still has to present a frame.
enum AndroidGpuHost {
  eligible,
  unsupported,
  unknown;

  static Future<AndroidGpuHost> queryCapabilities({
    Future<AndroidDeviceInfo> Function()? load,
  }) async {
    try {
      final info = await (load?.call() ?? DeviceInfoPlugin().androidInfo)
          .timeout(const Duration(seconds: 5));
      return info.version.sdkInt >= 29 &&
              info.supportedAbis.contains('arm64-v8a')
          ? eligible
          : unsupported;
    } catch (_) {
      return unknown;
    }
  }
}
