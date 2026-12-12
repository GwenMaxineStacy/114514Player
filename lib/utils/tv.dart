import 'dart:io' show Platform;

import 'package:flutter/services.dart';

const _tvChannel = MethodChannel('piliplus/tv');
const tvBuild = bool.fromEnvironment('pili.tv');
bool isTelevision = false;
bool isSystemTelevision = false;
bool televisionOverride = false;

Future<void> initializeTvInput() async {
  if (!Platform.isAndroid) return;
  isTelevision = tvBuild || (await _tvChannel.invokeMethod<bool>('isTelevision') ?? false);
  isSystemTelevision =
      tvBuild || (await _tvChannel.invokeMethod<bool>('isSystemTelevision') ?? false);
  televisionOverride = isTelevision && !isSystemTelevision;
}

Future<void> setTelevisionOverride(bool enabled) async {
  await _tvChannel.invokeMethod<void>('setTelevisionOverride', enabled);
  televisionOverride = enabled;
}

Future<void> enableTvPointer() =>
    _tvChannel.invokeMethod<void>('enablePointer');
