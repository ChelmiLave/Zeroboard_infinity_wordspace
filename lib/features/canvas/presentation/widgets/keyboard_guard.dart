import 'package:flutter/widgets.dart';

/// Calls [onDismissed] when the on-screen keyboard is closed (for example with
/// the system back gesture) while [active] is true. Editors use it to end the
/// text edit so the style options come back instead of staying hidden behind a
/// keyboard that is no longer there.
class KeyboardDismissGuard extends StatefulWidget {
  /// Creates the guard around [child].
  const KeyboardDismissGuard({
    required this.active,
    required this.onDismissed,
    required this.child,
    super.key,
  });

  /// Whether a text edit is in progress.
  final bool active;

  /// Called once per keyboard close during an edit.
  final VoidCallback onDismissed;

  /// Wrapped content.
  final Widget child;

  @override
  State<KeyboardDismissGuard> createState() => _KeyboardDismissGuardState();
}

class _KeyboardDismissGuardState extends State<KeyboardDismissGuard>
    with WidgetsBindingObserver {
  bool _keyboardSeen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(KeyboardDismissGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new edit starts: the keyboard has not been shown for it yet.
    if (widget.active && !oldWidget.active) _keyboardSeen = _keyboardOpen();
    if (!widget.active) _keyboardSeen = false;
  }

  bool _keyboardOpen() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    return views.isNotEmpty && views.first.viewInsets.bottom > 0;
  }

  @override
  void didChangeMetrics() {
    if (!widget.active) return;
    if (_keyboardOpen()) {
      _keyboardSeen = true;
    } else if (_keyboardSeen) {
      _keyboardSeen = false;
      widget.onDismissed();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
