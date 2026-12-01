import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Decoded images for image elements, loaded on demand and downscaled so large
/// photos do not exhaust memory. Notifies listeners when an image becomes
/// available so the painter repaints.
class CanvasImageCache extends ChangeNotifier {
  /// Creates a cache that resolves asset ids with [resolvePath].
  CanvasImageCache(this._resolvePath);

  final Future<String?> Function(String assetId) _resolvePath;

  /// Widest decoded size kept in memory, in pixels.
  static const int maxDecodeWidth = 1600;

  final Map<String, ui.Image> _images = {};
  final Map<String, Future<void>> _loading = {};
  final Set<String> _failed = {};
  bool _disposed = false;

  /// The decoded image, or null while loading / when it failed. Starts a load
  /// the first time an id is requested.
  ui.Image? imageFor(String? assetId) {
    if (assetId == null) return null;
    final image = _images[assetId];
    if (image != null) return image;
    if (!_loading.containsKey(assetId) && !_failed.contains(assetId)) {
      unawaited(_load(assetId));
    }
    return null;
  }

  /// Whether the asset could not be loaded (missing file, bad data).
  bool hasFailed(String? assetId) => assetId != null && _failed.contains(assetId);

  /// Loads [assetId] and returns it, or null on failure.
  Future<ui.Image?> ensure(String assetId) async {
    await _load(assetId);
    return _images[assetId];
  }

  Future<void> _load(String assetId) {
    if (_images.containsKey(assetId)) return Future<void>.value();
    return _loading[assetId] ??= _decode(assetId);
  }

  Future<void> _decode(String assetId) async {
    try {
      final path = await _resolvePath(assetId);
      if (path == null) {
        _failed.add(assetId);
        return;
      }
      final bytes = await File(path).readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final tooWide = descriptor.width > maxDecodeWidth;
      final codec = await descriptor.instantiateCodec(
        targetWidth: tooWide ? maxDecodeWidth : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      if (_disposed) {
        frame.image.dispose();
        return;
      }
      _images[assetId] = frame.image;
    } on Exception {
      _failed.add(assetId);
    } finally {
      _loading.remove(assetId)?.ignore();
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    super.dispose();
  }
}
