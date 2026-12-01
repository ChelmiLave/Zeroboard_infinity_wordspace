import 'package:flutter/material.dart';

/// One choice in an [UpwardPanel]: an icon with a short label under it.
@immutable
class PanelOption {
  /// Creates an option.
  const PanelOption({
    required this.keyName,
    required this.label,
    required this.icon,
    required this.onTap,
    this.selected = false,
  });

  /// Key of the button (for tests).
  final String keyName;

  /// Short text under the icon, so each button says what it does.
  final String label;

  /// The icon (or a glyph).
  final Widget icon;

  /// Whether it is the current choice.
  final bool selected;

  /// Called when it is tapped.
  final VoidCallback onTap;
}

/// Height of one row of options.
const double panelRowHeight = 60;

/// Width of one option.
const double panelOptionWidth = 78;

/// Rows of options the panel shows before it scrolls.
const int panelMaxRows = 2;

/// Wraps a bar ([child]) and, while [open], shows [options] in a small panel
/// that unfolds *upwards* from it, at most [panelMaxRows] rows tall (it
/// scrolls beyond that), so a bar of many tools never needs to grow sideways
/// or take room from the page. The panel cannot take the keyboard focus, so
/// choosing an option never ends the text edit. A tap outside it, or on an
/// option, calls [onClose].
class UpwardPanel extends StatefulWidget {
  /// Creates the panel host.
  const UpwardPanel({
    required this.open,
    required this.options,
    required this.onClose,
    required this.child,
    this.panelKey = const Key('upward-panel'),
    super.key,
  });

  /// Whether the panel is shown.
  final bool open;

  /// What to show.
  final List<PanelOption> options;

  /// Called to close the panel.
  final VoidCallback onClose;

  /// Key of the panel itself.
  final Key panelKey;

  /// The bar the panel unfolds from.
  final Widget child;

  @override
  State<UpwardPanel> createState() => _UpwardPanelState();
}

class _UpwardPanelState extends State<UpwardPanel> {
  final OverlayPortalController _controller = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final Object _group = Object();
  double _width = 0;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(UpwardPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  /// Shows or hides the overlay after the frame (it cannot change while the
  /// tree is being built).
  void _sync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.open && !_controller.isShowing) {
        _controller.show();
      } else if (!widget.open && _controller.isShowing) {
        _controller.hide();
      }
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          _width = constraints.maxWidth;
          return OverlayPortal(
            controller: _controller,
            overlayChildBuilder: _panel,
            child: CompositedTransformTarget(
              link: _link,
              child: TapRegion(groupId: _group, child: widget.child),
            ),
          );
        },
      );

  Widget _panel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CompositedTransformFollower(
      link: _link,
      targetAnchor: Alignment.topLeft,
      followerAnchor: Alignment.bottomLeft,
      showWhenUnlinked: false,
      child: Align(
        alignment: AlignmentDirectional.bottomStart,
        child: SizedBox(
          width: _width,
          child: TextFieldTapRegion(
            child: TapRegion(
              groupId: _group,
              onTapOutside: (_) => widget.onClose(),
              child: ExcludeFocus(
                child: Material(
                  key: widget.panelKey,
                  color: scheme.surfaceContainerHigh,
                  elevation: 4,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: panelRowHeight * panelMaxRows + 12),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(6),
                      child: Wrap(
                        alignment: WrapAlignment.start,
                        children: [for (final o in widget.options) _OptionButton(option: o)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({required this.option});

  final PanelOption option;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = option.selected;
    return Semantics(
      button: true,
      selected: on,
      label: option.label,
      excludeSemantics: true,
      child: InkWell(
        key: Key(option.keyName),
        borderRadius: BorderRadius.circular(10),
        onTap: option.onTap,
        child: Container(
          width: panelOptionWidth,
          height: panelRowHeight,
          decoration: BoxDecoration(
            color: on ? scheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme.merge(
                data: IconThemeData(
                  size: 22,
                  color: on ? scheme.onPrimaryContainer : scheme.onSurface,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 18, color: on ? scheme.onPrimaryContainer : scheme.onSurface),
                  child: option.icon,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                option.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
