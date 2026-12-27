import 'dart:io' show Platform;

import 'package:flutter/services.dart';

const _tvChannel = MethodChannel('piliplus/tv');
const tvBuild = bool.fromEnvironment('pili.tv');
bool _detectedTelevision = false;
bool get isTelevision => tvBuild || _detectedTelevision;
set isTelevision(bool value) => _detectedTelevision = value;
bool isSystemTelevision = false;
bool televisionOverride = false;
bool _storeInstall = false;
bool get autoUpdateDefault => !_storeInstall;

// Older Android versions and unspecified sources only provide installer hints.
const _stores = {
  'org.fdroid.fdroid',
  'org.fdroid.basic',
  'org.fdroid.fdroid.privileged',
  'com.looker.droidify',
  'com.machiav3lli.fdroid',
  'com.android.vending',
  'com.aurora.store',
  'com.amazon.venezia',
  'com.huawei.appmarket',
  'com.xiaomi.market',
  'com.sec.android.app.samsungapps',
  'com.tencent.android.qqdownloader',
};

Future<void> initializeTvUpdateDefault() async {
  _storeInstall = (Platform.isAndroid || isTelevision) && await _detectStoreInstall();
}

Future<bool> _detectStoreInstall() async {
  try {
    final source = await _tvChannel.invokeMapMethod<String, Object?>(
      'updateInstallSource',
    );
    final store = source?['store'];
    if (store is bool) return store;
    return _stores.contains(source?['installer']) ||
        _stores.contains(source?['initiator']);
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<void> initializeTvInput({required Future<void> Function() onLongBack}) async {
  if (!Platform.isAndroid) return;
  isTelevision = tvBuild || (await _tvChannel.invokeMethod<bool>('isTelevision') ?? false);
  isSystemTelevision =
      tvBuild || (await _tvChannel.invokeMethod<bool>('isSystemTelevision') ?? false);
  televisionOverride = isTelevision && !isSystemTelevision;
  if (isTelevision) {
    _tvChannel.setMethodCallHandler((call) async {
      if (call.method == 'longBack') await onLongBack();
    });
  }
  await initializeTvUpdateDefault();
}

Future<void> setTelevisionOverride(bool enabled) async {
  await _tvChannel.invokeMethod<void>('setTelevisionOverride', enabled);
  televisionOverride = enabled;
}

Future<void> enableTvPointer() =>
    _tvChannel.invokeMethod<void>('enablePointer');
