import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_surface.dart';

void main() {
  const size = Size(400, 225);
  const fit = 400 / 1920;

  test('the fitted view is kept in place and zoom is limited to 0.5..4', () {
    expect(SlideZoom.fit.clamped(size, fit).pan, Offset.zero);
    expect(const SlideZoom(zoom: 9).clamped(size, fit).zoom, slideMaxZoom);
    expect(const SlideZoom(zoom: 0.1).clamped(size, fit).zoom, slideMinZoom);
  });

  test('a slide smaller than the box is centered on both axes', () {
    const half = SlideZoom(zoom: 0.5, pan: Offset(300, 300));
    // 960x540 box, fitted scale 0.5 -> half zoom is 480x270.
    const big = Size(960, 540);
    final v = half.clamped(big, 0.5);
    expect(v.pan, const Offset((960 - 480) / 2, (540 - 270) / 2));
  });

  test('a zoomed slide can be dragged only slightly past its edges', () {
    const view = SlideZoom(zoom: 2, pan: Offset(100, 50));
    expect(view.clamped(size, fit).pan, const Offset(slidePadding, slidePadding));
    const far = SlideZoom(zoom: 2, pan: Offset(-5000, -5000));
    expect(
      far.clamped(size, fit).pan,
      const Offset(-400 - slidePadding, -225 - slidePadding),
    );
  });

  test('the fitted scale leaves room around the slide', () {
    final s = SlideZoom.fitScale(const Size(1000, 2000));
    expect(s, closeTo((1000 - 2 * slidePadding) / 1920, 1e-9));
    final wide = SlideZoom.fitScale(const Size(3000, 500));
    expect(wide, closeTo((500 - 2 * slidePadding) / 1080, 1e-9));
  });

  test('zooming keeps the slide point under the fingers fixed', () {
    const focal = Offset(300, 100);
    final before = SlideZoom.fit.viewport(fit).toWorld(Point2(focal.dx, focal.dy));
    final zoomed = SlideZoom.fit.zoomedAt(focal, 3, fit);
    final after = zoomed.viewport(fit).toWorld(Point2(focal.dx, focal.dy));
    expect(after.x, closeTo(before.x, 1e-6));
    expect(after.y, closeTo(before.y, 1e-6));
    expect(zoomed.viewport(fit).scale, closeTo(fit * 3, 1e-9));
  });
}
