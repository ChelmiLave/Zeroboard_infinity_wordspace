import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_area.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/note_preview.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_painter.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Full-screen picker: shows the whole drawing and lets the user drag out a
/// rectangle (and adjust it by its corners and edges). Returns the area in
/// world units, or null when cancelled.
Future<Rect2?> showCanvasAreaPicker(
  BuildContext context, {
  required String projectId,
  Rect2? initial,
}) {
  return Navigator.of(context).push<Rect2>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CanvasAreaPicker(projectId: projectId, initial: initial),
    ),
  );
}

/// See [showCanvasAreaPicker].
class CanvasAreaPicker extends ConsumerStatefulWidget {
  /// Creates the picker.
  const CanvasAreaPicker({required this.projectId, this.initial, super.key});

  /// Canvas shown.
  final String projectId;

  /// Area chosen before, if any.
  final Rect2? initial;

  @override
  ConsumerState<CanvasAreaPicker> createState() => _CanvasAreaPickerState();
}

class _CanvasAreaPickerState extends ConsumerState<CanvasAreaPicker> {
  Rect2? _rect;
  AreaHandle? _handle;
  Rect2? _startRect;
  Point2? _anchor;
  Offset? _dragStart;

  /// How close, in screen pixels, a finger must be to grab an edge or corner.
  static const double _grab = 28;

  @override
  void initState() {
    super.initState();
    _rect = widget.initial;
  }

  /// World region the picker shows: all the content with some air, plus the
  /// current area so it never falls outside.
  Rect2 _worldView(List<CanvasElement> elements, Rect2 fallback) {
    final content = contentBounds(elements);
    var r = (content ?? fallback).inflate(48);
    final sel = _rect;
    if (sel != null) {
      r = Rect2(
        math.min(r.left, sel.left),
        math.min(r.top, sel.top),
        math.max(r.right, sel.right),
        math.max(r.bottom, sel.bottom),
      );
    }
    return r;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final doc = ref.watch(canvasEditorProvider(widget.projectId)).value?.doc;
    final images = ref.watch(canvasImageCacheProvider(widget.projectId));
    final notes = ref.watch(notePreviewsProvider).value ?? const <String, NotePreview>{};
    final elements = doc?.elements ?? const [];
    final view = ref.read(canvasEditorProvider(widget.projectId).notifier).viewSize;
    final fallback = doc == null || view.width <= 0
        ? const Rect2(0, 0, 800, 600)
        : doc.viewport.visibleWorld(view.width, view.height);
    final rect = _rect;
    return Scaffold(
      key: const Key('area-picker'),
      appBar: AppBar(
        title: Text(l10n.exportAreaTitle),
        actions: [
          TextButton(
            key: const Key('area-done'),
            onPressed: rect == null ? null : () => Navigator.of(context).pop(rect),
            child: Text(l10n.exportAreaDone),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final world = _worldView(elements, fallback);
          const pad = 12.0;
          final scale = math.max(
            0.0001,
            math.min((box.maxWidth - 2 * pad) / world.width, (box.maxHeight - 2 * pad) / world.height),
          );
          final dx = (box.maxWidth - world.width * scale) / 2 - world.left * scale;
          final dy = (box.maxHeight - world.height * scale) / 2 - world.top * scale;
          final viewport = CanvasViewport(scale: scale, dx: dx, dy: dy);
          Point2 toWorld(Offset o) => viewport.toWorld(Point2(o.dx, o.dy));
          final scene = CanvasScene(
            elements: elements,
            viewport: viewport,
            selectedIds: const {},
            marquee: null,
            editingId: null,
            textDirection: Directionality.of(context),
            accent: Theme.of(context).colorScheme.primary,
            notes: notes,
            noteUnavailableLabel: l10n.noteUnavailable,
            imageUnavailableLabel: l10n.imageUnavailable,
          );
          return Column(
            children: [
              Expanded(
                child: GestureDetector(
                  key: const Key('area-surface'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) {
                    final p = toWorld(d.localPosition);
                    final current = _rect;
                    final h = current == null ? null : areaHandleAt(current, p, _grab / scale);
                    setState(() {
                      _dragStart = d.localPosition;
                      _handle = h;
                      _startRect = current;
                      _anchor = h == null ? p : null;
                    });
                  },
                  onPanUpdate: (d) {
                    final start = _dragStart;
                    if (start == null) return;
                    final now = d.localPosition;
                    setState(() {
                      final anchor = _anchor;
                      final h = _handle;
                      final r0 = _startRect;
                      if (anchor != null) {
                        _rect = areaFromCorners(anchor, toWorld(now));
                      } else if (h != null && r0 != null) {
                        _rect = areaDragged(
                          r0,
                          h,
                          (now.dx - start.dx) / scale,
                          (now.dy - start.dy) / scale,
                        );
                      }
                    });
                  },
                  onPanEnd: (_) => _dragStart = null,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                      CustomPaint(
                        painter: CanvasPainter(
                          scene,
                          images,
                          showGrid: false,
                          paper: const Color(0xFFFFFFFF),
                        ),
                      ),
                      if (rect != null)
                        CustomPaint(
                          painter: _AreaPainter(rect, viewport, Theme.of(context).colorScheme.primary),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  rect == null
                      ? l10n.exportAreaHint
                      : '${rect.width.round()} × ${rect.height.round()}  ·  ${l10n.exportAreaAdjust}',
                  key: const Key('area-hint'),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Dims everything outside the area and draws its frame and handles.
class _AreaPainter extends CustomPainter {
  const _AreaPainter(this.area, this.viewport, this.accent);

  final Rect2 area;
  final CanvasViewport viewport;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final a = viewport.toScreen(Point2(area.left, area.top));
    final b = viewport.toScreen(Point2(area.right, area.bottom));
    final r = Rect.fromLTRB(a.x, a.y, b.x, b.y);
    final dim = Paint()..color = const Color(0x88000000);
    final whole = Offset.zero & size;
    canvas
      ..drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(whole), Path()..addRect(r)),
        dim,
      )
      ..drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent,
      );
    final fill = Paint()..color = Colors.white;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accent;
    for (final p in [
      r.topLeft, r.topCenter, r.topRight, r.centerRight,
      r.bottomRight, r.bottomCenter, r.bottomLeft, r.centerLeft,
    ]) {
      final h = Rect.fromCenter(center: p, width: 14, height: 14);
      canvas
        ..drawRect(h, fill)
        ..drawRect(h, ring);
    }
  }

  @override
  bool shouldRepaint(_AreaPainter old) =>
      old.area != area || old.viewport != viewport || old.accent != accent;
}
