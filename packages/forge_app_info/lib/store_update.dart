import 'package:flutter/services.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

enum StoreUpdateOutcome { opened, unavailable, failed }

abstract class StoreUpdatePlatform extends PlatformInterface {
  StoreUpdatePlatform() : super(token: _token);
  static final Object _token = Object();
  static StoreUpdatePlatform _instance = MethodChannelStoreUpdate();
  static StoreUpdatePlatform get instance => _instance;
  static set instance(StoreUpdatePlatform value) {
    PlatformInterface.verifyToken(value, _token);
    _instance = value;
  }

  Future<bool> queryCapabilities();
  Future<StoreUpdateOutcome> openUpdate();
}

class MethodChannelStoreUpdate extends StoreUpdatePlatform {
  static const _channel = MethodChannel('forge_app_info/store_update');

  Future<bool> _invoke(String method) async =>
      await _channel
          .invokeMethod<bool>(method)
          .timeout(const Duration(seconds: 4)) ==
      true;

  @override
  Future<bool> queryCapabilities() async {
    try {
      return await _invoke('canUpdate');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<StoreUpdateOutcome> openUpdate() async {
    try {
      return await _invoke('openUpdate')
          ? StoreUpdateOutcome.opened
          : StoreUpdateOutcome.unavailable;
    } catch (_) {
      return StoreUpdateOutcome.failed;
    }
  }
}
