import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Some Android keyboards set Shift only in the arrow's metaState. Flutter
/// doesn't synthesize a physical modifier for virtual keyboards. Run the
/// editor's own selection action before an @ picker consumes the arrow.
bool extendAndroidDraftSelection(KeyEvent event) {
  if (defaultTargetPlatform != TargetPlatform.android || event is KeyUpEvent) return false;
  final intent = switch (event.logicalKey) {
    LogicalKeyboardKey.arrowLeft => const ExtendSelectionByCharacterIntent(forward: false, collapseSelection: false),
    LogicalKeyboardKey.arrowRight => const ExtendSelectionByCharacterIntent(forward: true, collapseSelection: false),
    LogicalKeyboardKey.arrowUp => const ExtendSelectionVerticallyToAdjacentLineIntent(
      forward: false,
      collapseSelection: false,
    ),
    LogicalKeyboardKey.arrowDown => const ExtendSelectionVerticallyToAdjacentLineIntent(
      forward: true,
      collapseSelection: false,
    ),
    _ => null,
  };
  if (intent == null || HardwareKeyboard.instance.isShiftPressed) return false;
  // Only the raw event retains Android's metaState in this case.
  // ignore: deprecated_member_use
  final pressed = RawKeyboard.instance.keysPressed;
  if (!pressed.contains(LogicalKeyboardKey.shiftLeft) && !pressed.contains(LogicalKeyboardKey.shiftRight)) return false;
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  Actions.maybeInvoke(context, intent);
  return true;
}
