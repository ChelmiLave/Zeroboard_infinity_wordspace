import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_view.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Full-screen presentation of a deck snapshot: swipe or tap the sides to
/// move, back to leave. Read-only, so nothing is saved from here.
class SlidePresentationScreen extends StatefulWidget {
  /// Creates the presentation starting at slide [initialIndex].
  const SlidePresentationScreen({
    required this.slides,
    required this.images,
    this.initialIndex = 0,
    super.key,
  });

  /// Slides to show, in order.
  final List<Slide> slides;

  /// Image cache.
  final CanvasImageCache images;

  /// First slide shown.
  final int initialIndex;

  @override
  State<SlidePresentationScreen> createState() => _SlidePresentationScreenState();
}

class _SlidePresentationScreenState extends State<SlidePresentationScreen> {
  late final PageController _pages;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.slides.length - 1);
    _pages = PageController(initialPage: _index);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky)
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _pages.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
        .catchError((Object _) {});
    super.dispose();
  }

  void _step(int delta) {
    final target = (_index + delta).clamp(0, widget.slides.length - 1);
    if (target == _index) return;
    _pages.animateToPage(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            key: const Key('presentation-pages'),
            controller: _pages,
            itemCount: widget.slides.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => Center(
              child: AspectRatio(
                aspectRatio: slideWidth / slideHeight,
                child: SlideView(slide: widget.slides[i], images: widget.images),
              ),
            ),
          ),
          // Tap zones on the sides; the middle stays free for swipes.
          Positioned.fill(
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: const Key('presentation-prev'),
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _step(-1),
                  ),
                ),
                const Spacer(),
                Expanded(
                  child: GestureDetector(
                    key: const Key('presentation-next'),
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _step(1),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                color: Colors.white70,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  l10n.slidesCounter(_index + 1, widget.slides.length),
                  key: const Key('presentation-counter'),
                  style: const TextStyle(color: Colors.white54),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
