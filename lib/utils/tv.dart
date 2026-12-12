import 'dart:io' show Platform;

import 'package:flutter/services.dart';

const _tvChannel = MethodChannel('piliplus/tv');
bool isTelevision = false;
bool isSystemTelevision = false;
bool televisionOverride = false;

Future<void> initializeTvInput() async {
  if (!Platform.isAndroid) return;
  isTelevision = await _tvChannel.invokeMethod<bool>('isTelevision') ?? false;
  isSystemTelevision =
      await _tvChannel.invokeMethod<bool>('isSystemTelevision') ?? false;
  televisionOverride = isTelevision && !isSystemTelevision;
}

Future<void> setTelevisionOverride(bool enabled) async {
  await _tvChannel.invokeMethod<void>('setTelevisionOverride', enabled);
  televisionOverride = enabled;
}

Future<void> enableTvPointer() =>
    _tvChannel.invokeMethod<void>('enablePointer');
