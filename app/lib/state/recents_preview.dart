import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'android_features.dart';

/// Null when the OS has no separate Recents snapshot control.
final recentsPreviewHiddenProvider = AsyncNotifierProvider.autoDispose<RecentsPreview, bool?>(RecentsPreview.new);

class RecentsPreview extends AsyncNotifier<bool?> {
  static const _app = OptionalMethodChannel('dsh/app');

  @override
  Future<bool?> build() async {
    if (ref.watch(operatingSystemProvider) != 'android') return null;
    return _app.invokeMethod<bool>('recentsPreviewHidden');
  }

  Future<bool> setHidden(bool hidden) async {
    try {
      final saved = await _app.invokeMethod<bool>('recentsPreviewHidden', hidden);
      if (saved != hidden) return false;
      if (ref.mounted) state = AsyncData(saved);
      return true;
    } on PlatformException {
      return false;
    }
  }
}
