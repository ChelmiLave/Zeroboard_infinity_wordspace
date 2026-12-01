import 'dart:async';

import 'package:flutter/services.dart';

/// Files the user opens with ZeroBoard from outside (a `.zboard` tapped in
/// WhatsApp, Files, Drive...). Injected so tests never touch the platform.
abstract interface class IncomingFileGateway {
  /// The file that launched the app, once; null when there is none.
  Future<List<int>?> takeInitial();

  /// Files opened while the app is already running.
  Stream<List<int>> get files;
}

/// Platform channel implementation (see `MainActivity.kt`).
class MethodChannelIncomingFileGateway implements IncomingFileGateway {
  /// Creates the gateway and starts listening for files sent by the platform.
  MethodChannelIncomingFileGateway() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'file') return;
      final data = call.arguments;
      if (data is Uint8List) _controller.add(data);
    });
  }

  static const MethodChannel _channel = MethodChannel('zeroboard/incoming_file');
  final StreamController<List<int>> _controller = StreamController<List<int>>.broadcast();

  @override
  Future<List<int>?> takeInitial() async {
    try {
      return await _channel.invokeMethod<Uint8List>('takeInitial');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      // Platforms without the channel (iOS, tests) simply have no file.
      return null;
    }
  }

  @override
  Stream<List<int>> get files => _controller.stream;
}
