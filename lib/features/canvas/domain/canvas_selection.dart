import 'dart:math' as math;

import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';

/// How selected elements move in the back-to-front stack.
enum ReorderMode { toFront, toBack, forward, backward }

/// Ids of [ids] plus every other member of the groups they belong to. Ids that
/// are not in [elements] are dropped.
Set<String> expandToGroups(List<CanvasElement> elements, Set<String> ids) {
  final groups = <String>{
    for (final e in elements)
      if (ids.contains(e.id) && e.groupId != null) e.groupId!,
  };
  return {
    for (final e in elements)
      if (ids.contains(e.id) || (e.groupId != null && groups.contains(e.groupId)))
        e.id,
  };
}

/// Elements reordered according to [mode], keeping the relative order of the
/// selected ones. Returns [elements] itself when nothing changes.
List<CanvasElement> reordered(
  List<CanvasElement> elements,
  Set<String> ids,
  ReorderMode mode,
) {
  final n = elements.length;
  final out = List<CanvasElement>.of(elements);
  bool sel(int i) => ids.contains(out[i].id);
  switch (mode) {
    case ReorderMode.toFront:
      final others = [for (final e in elements) if (!ids.contains(e.id)) e];
      final chosen = [for (final e in elements) if (ids.contains(e.id)) e];
      out
        ..clear()
        ..addAll([...others, ...chosen]);
    case ReorderMode.toBack:
      final others = [for (final e in elements) if (!ids.contains(e.id)) e];
      final chosen = [for (final e in elements) if (ids.contains(e.id)) e];
      out
        ..clear()
        ..addAll([...chosen, ...others]);
    case ReorderMode.forward:
      for (var i = n - 2; i >= 0; i--) {
        if (sel(i) && !sel(i + 1)) {
          final t = out[i];
          out[i] = out[i + 1];
          out[i + 1] = t;
        }
      }
    case ReorderMode.backward:
      for (var i = 1; i < n; i++) {
        if (sel(i) && !sel(i - 1)) {
          final t = out[i];
          out[i] = out[i - 1];
          out[i - 1] = t;
        }
      }
  }
  for (var i = 0; i < n; i++) {
    if (!identical(out[i], elements[i])) return out;
  }
  return elements;
}

/// Puts [ids] (at least two existing elements) into one new group
/// [groupId]. Groups left with a single member are dissolved. Returns
/// [elements] itself when the group cannot be formed.
List<CanvasElement> grouped(
  List<CanvasElement> elements,
  Set<String> ids,
  String groupId,
) {
  final count = elements.where((e) => ids.contains(e.id)).length;
  if (count < 2) return elements;
  final assigned = [
    for (final e in elements) ids.contains(e.id) ? e.copyWith(groupId: groupId) : e,
  ];
  final sizes = <String, int>{};
  for (final e in assigned) {
    final g = e.groupId;
    if (g != null) sizes[g] = (sizes[g] ?? 0) + 1;
  }
  return [
    for (final e in assigned)
      (e.groupId != null && sizes[e.groupId] == 1) ? e.copyWith(clearGroup: true) : e,
  ];
}

/// Dissolves every group that has a member in [ids] (all its members are freed). Returns [elements] itself when
/// none of them was grouped.
List<CanvasElement> ungrouped(List<CanvasElement> elements, Set<String> ids) {
  final groups = {
    for (final e in elements)
      if (ids.contains(e.id) && e.groupId != null) e.groupId!,
  };
  if (groups.isEmpty) return elements;
  return [
    for (final e in elements)
      e.groupId != null && groups.contains(e.groupId) ? e.copyWith(clearGroup: true) : e,
  ];
}

/// Ids of elements whose bounds overlap [area].
Set<String> idsInRect(List<CanvasElement> elements, Rect2 area) => {
      for (final e in elements)
        if (e.bounds.overlaps(area) || _touches(e, area)) e.id,
    };

// Flat lines have a zero-size box; count them when the area spans them.
bool _touches(CanvasElement e, Rect2 area) {
  final b = e.bounds;
  if (b.width > 0 && b.height > 0) return false;
  return b.left <= area.right &&
      b.right >= area.left &&
      b.top <= area.bottom &&
      b.bottom >= area.top;
}

/// Smallest rectangle containing the elements in [ids], or null if none.
Rect2? selectionBounds(List<CanvasElement> elements, Set<String> ids) {
  Rect2? r;
  for (final e in elements) {
    if (!ids.contains(e.id)) continue;
    final b = e.bounds;
    r = r == null
        ? b
        : Rect2(
            math.min(r.left, b.left),
            math.min(r.top, b.top),
            math.max(r.right, b.right),
            math.max(r.bottom, b.bottom),
          );
  }
  return r;
}

/// Copies of the elements in [ids], appended on top in their original order,
/// shifted by ([dx], [dy]). Each copied group gets a fresh group id.
({List<CanvasElement> all, Set<String> newIds}) duplicated(
  List<CanvasElement> elements,
  Set<String> ids,
  String Function() nextId, {
  double dx = 24,
  double dy = 24,
}) {
  final groupMap = <String, String>{};
  final copies = <CanvasElement>[];
  for (final e in elements) {
    if (!ids.contains(e.id)) continue;
    final g = e.groupId;
    copies.add(e.copyWith(
      id: nextId(),
      x: e.x + dx,
      y: e.y + dy,
      groupId: g == null ? null : groupMap.putIfAbsent(g, nextId),
    ));
  }
  return (all: [...elements, ...copies], newIds: {for (final c in copies) c.id});
}

/// Copies of [source] (clipboard contents) shifted by ([dx], [dy]) with fresh
/// ids; each copied group gets a fresh group id. Order is preserved.
List<CanvasElement> pastedCopies(
  List<CanvasElement> source,
  String Function() nextId, {
  double dx = 24,
  double dy = 24,
}) {
  final groupMap = <String, String>{};
  return [
    for (final e in source)
      e.copyWith(
        id: nextId(),
        x: e.x + dx,
        y: e.y + dy,
        groupId: e.groupId == null ? null : groupMap.putIfAbsent(e.groupId!, nextId),
      ),
  ];
}

/// Corner handles of a multi-selection's bounding box (world coordinates).
List<({ResizeHandle handle, Point2 at})> selectionHandles(Rect2 box) => [
      (handle: ResizeHandle.nw, at: Point2(box.left, box.top)),
      (handle: ResizeHandle.ne, at: Point2(box.right, box.top)),
      (handle: ResizeHandle.sw, at: Point2(box.left, box.bottom)),
      (handle: ResizeHandle.se, at: Point2(box.right, box.bottom)),
    ];

/// Handle of [box] within [radius] world units of [p], or null.
ResizeHandle? selectionHandleAt(Rect2 box, Point2 p, double radius) {
  ResizeHandle? best;
  var bestDist = radius;
  for (final h in selectionHandles(box)) {
    final d = distanceBetween(p, h.at);
    if (d <= bestDist) {
      best = h.handle;
      bestDist = d;
    }
  }
  return best;
}

/// Largest size (world units) the bounding box of a scaled selection may reach.
const double maxSelectionExtent = 20000;

/// Scale factor for resizing [box] by dragging [handle] to [p]: the opposite
/// corner stays fixed and the aspect ratio is kept, so shapes, text and
/// strokes are never distorted. Clamped so the box stays between 24 and
/// [maxSelectionExtent] world units on its longest side.
double selectionScaleFor(Rect2 box, ResizeHandle handle, Point2 p) {
  final west = handle == ResizeHandle.nw || handle == ResizeHandle.sw;
  final north = handle == ResizeHandle.nw || handle == ResizeHandle.ne;
  final anchorX = west ? box.right : box.left;
  final anchorY = north ? box.bottom : box.top;
  final dx = (west ? -1 : 1) * (p.x - anchorX);
  final dy = (north ? -1 : 1) * (p.y - anchorY);
  var t = 0.0;
  if (box.width > 0) t = math.max(t, dx / box.width);
  if (box.height > 0) t = math.max(t, dy / box.height);
  final longest = math.max(box.width, box.height);
  if (longest <= 0) return 1;
  return t.clamp(24 / longest, maxSelectionExtent / longest);
}

/// [elements] where those in [ids] are scaled by the drag of [handle] on their
/// common [box] to [p]. [elements] must be the state before the gesture began,
/// so the result is absolute (not cumulative). Font sizes scale too; stroke
/// widths do not, as in most drawing tools.
List<CanvasElement> scaledSelection(
  List<CanvasElement> elements,
  Set<String> ids,
  Rect2 box,
  ResizeHandle handle,
  Point2 p,
) {
  final west = handle == ResizeHandle.nw || handle == ResizeHandle.sw;
  final north = handle == ResizeHandle.nw || handle == ResizeHandle.ne;
  final ax = west ? box.right : box.left;
  final ay = north ? box.bottom : box.top;
  final k = selectionScaleFor(box, handle, p);
  return [
    for (final e in elements)
      ids.contains(e.id)
          ? e.copyWith(
              x: ax + (e.x - ax) * k,
              y: ay + (e.y - ay) * k,
              w: e.w * k,
              h: e.h * k,
              fontSize: e.hasText ? (e.fontSize * k).clamp(6, 400).toDouble() : null,
            )
          : e,
  ];
}
