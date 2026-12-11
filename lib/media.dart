import 'package:flutter/services.dart';

abstract interface class VideoExporter {
  Future<void> export(List<String> frames, String output);
}

class NativeMedia implements VideoExporter {
  const NativeMedia();

  static const _channel = MethodChannel('stillwork/media');

  Future<void> prepareStorage(String path) =>
      _channel.invokeMethod<void>('prepareStorage', {'path': path});

  @override
  Future<void> export(List<String> frames, String output) {
    return _channel.invokeMethod<void>('export', {
      'frames': frames,
      'output': output,
    });
  }

  Future<void> normalize(String input, String output, {required bool front}) {
    return _channel.invokeMethod<void>('normalize', {
      'input': input,
      'output': output,
      'front': front,
    });
  }

  Future<void> save(String path) =>
      _channel.invokeMethod<void>('save', {'path': path});

  Future<void> share(String path) =>
      _channel.invokeMethod<void>('share', {'path': path});

  Future<void> awake(bool value) =>
      _channel.invokeMethod<void>('awake', {'value': value});

  Future<void> dim(bool value) =>
      _channel.invokeMethod<void>('dim', {'value': value});
}
