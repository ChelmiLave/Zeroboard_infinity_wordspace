import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_range.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';
import 'package:zeroboard/features/docs/presentation/widgets/block_controller.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_image_block.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_object_blocks.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_selection.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_text_block.dart';

/// Border of the sheet, so its edges show against the pasteboard.
const Color _sheetEdge = Color(0xFFBDBDBD);

/// Gap left between two pages.
const double _pageGap = 14;

sealed class _Row {
  const _Row();
}

final class _Top extends _Row {
  const _Top(this.page, this.first);
  final int page;
  final bool first;
}

final class _Body extends _Row {
  const _Body(this.item);
  final DocItem item;
}

final class _Bottom extends _Row {
  const _Bottom(this.page, this.slack, this.last);
  final int page;
  final double slack;
  final bool last;
}

final class _Gap extends _Row {
  const _Gap(this.page);
  final int page;
}

/// The document as sheets of paper: the blocks one under the other, with
/// margins, a header and footer, page numbers and the gap between pages.
///
/// Writing is continuous: the whole sheet is one scrolling column, and the
/// space left at the end of each page and the page margins are rows of the
/// same list, so nothing is cut at page boundaries and a block that moves to
/// the next page while typing keeps its focus. Where pages break is worked out
/// by measuring the text (see [DocMeasurer]), which is close to, not exactly,
/// what a word processor would do with another font.
class DocPage extends ConsumerStatefulWidget {
  /// Creates the page view for the document of [projectId].
  const DocPage({
    required this.projectId,
    required this.images,
    required this.active,
    this.view = const DocView(),
    this.onOpenSettings,
    super.key,
  });

  /// Project being edited.
  final String projectId;

  /// Decoded images of the project.
  final CanvasImageCache images;

  /// Receives the controller of the text block that got the focus last.
  final ValueNotifier<BlockController?> active;

  /// How the sheet is drawn (fit to the screen, or true proportions).
  final DocView view;

  /// Called when a header or footer area is tapped.
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<DocPage> createState() => _DocPageState();
}

class _DocPageState extends ConsumerState<DocPage> {
  final DocSelectionRegistry _registry = DocSelectionRegistry();
  final ScrollController _scroll = ScrollController();

  /// Keeps the list (and its scroll position) alive when the select layer is
  /// put around it or taken off.
  final GlobalKey _listKey = GlobalKey();

  /// Where the selection being dragged started.
  DocTextHit? _anchor;

  Timer? _holdTimer;
  Offset? _downAt;
  Offset? _lastAt;
  bool _holding = false;

  /// Press and hold (about half a second, without moving) starts selecting
  /// across paragraphs; dragging then extends it.
  static const _holdDelay = Duration(milliseconds: 450);

  void _pointerDown(PointerDownEvent e) {
    _holdTimer?.cancel();
    _downAt = e.position;
    _lastAt = e.position;
    _holdTimer = Timer(_holdDelay, () => _beginHold(e.position));
  }

  void _pointerMove(PointerMoveEvent e) {
    _lastAt = e.position;
    final down = _downAt;
    if (!_holding) {
      if (down != null && (e.position - down).distance > 12) _holdTimer?.cancel();
      return;
    }
    final anchor = _anchor;
    if (anchor == null) return;
    _autoScroll(e.position.dy);
    final hit = _registry.hit(e.position, _lengthOf);
    if (hit == null) return;
    _notifier.selectRange(DocRange(anchor.id, anchor.offset, hit.id, hit.offset));
  }

  void _pointerEnd(PointerEvent e) {
    _holdTimer?.cancel();
    _downAt = null;
    if (_holding) setState(() => _holding = false);
  }

  void _beginHold(Offset at) {
    if (!mounted || ref.read(docsEditorProvider(widget.projectId)).value?.range != null) return;
    final blocks = ref.read(docsEditorProvider(widget.projectId)).value?.doc.blocks ?? const [];
    final text = blocks.where((b) => b.isText).toList();
    if (text.isEmpty) return;
    final id = ref.read(docsEditorProvider(widget.projectId)).value?.focusedId ?? text.first.id;
    _anchor = null;
    setState(() => _holding = true);
    _notifier.selectRange(DocRange(id, 0, id, 0));
    // The paragraphs turn into selectable text on the next frame; only then
    // can the finger position be mapped to a character.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_holding) return;
      final hit = _registry.hit(_lastAt ?? at, _lengthOf);
      if (hit == null) return;
      _anchor = hit;
      _notifier.selectRange(DocRange(hit.id, hit.offset, hit.id, hit.offset));
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  DocsEditorNotifier get _notifier => ref.read(docsEditorProvider(widget.projectId).notifier);

  int _lengthOf(String id) {
    final blocks = ref.read(docsEditorProvider(widget.projectId)).value?.doc.blocks ?? const [];
    for (final b in blocks) {
      if (b.id == id) return b.text.length;
    }
    return 0;
  }

  void _selectStart(LongPressStartDetails d) {
    final hit = _registry.hit(d.globalPosition, _lengthOf);
    if (hit == null) return;
    _anchor = hit;
    _notifier.selectRange(DocRange(hit.id, hit.offset, hit.id, hit.offset));
  }

  void _selectMove(LongPressMoveUpdateDetails d) {
    final anchor = _anchor;
    if (anchor == null) return;
    _autoScroll(d.globalPosition.dy);
    final hit = _registry.hit(d.globalPosition, _lengthOf);
    if (hit == null) return;
    _notifier.selectRange(DocRange(anchor.id, anchor.offset, hit.id, hit.offset));
  }

  /// Scrolls while the finger is near the top or bottom edge, so a selection
  /// can reach text that is not on screen yet.
  void _autoScroll(double y) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !_scroll.hasClients) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    const edge = 56.0;
    final position = _scroll.position;
    if (y < top + edge) {
      _scroll.jumpTo((position.pixels - 16).clamp(position.minScrollExtent, position.maxScrollExtent));
    } else if (y > bottom - edge) {
      _scroll.jumpTo((position.pixels + 16).clamp(position.minScrollExtent, position.maxScrollExtent));
    }
  }

  void _selectTap(TapUpDetails d) {
    final hit = _registry.hit(d.globalPosition, _lengthOf);
    if (hit == null) return;
    _notifier.placeCaret(hit.id, hit.offset);
  }

  DocMeasurer? _measurer;
  DocMetrics? _measurerMetrics;
  DocSettings? _measurerSettings;

  DocMeasurer _measurerFor(DocMetrics metrics, DocSettings settings, TextDirection dir) {
    final current = _measurer;
    if (current == null ||
        _measurerMetrics?.sheetWidth != metrics.sheetWidth ||
        _measurerMetrics?.textScale != metrics.textScale ||
        _measurerSettings?.lineSpacing != settings.lineSpacing ||
        current.direction != dir) {
      _measurer = DocMeasurer(metrics, settings, dir);
      _measurerMetrics = metrics;
      _measurerSettings = settings;
    }
    return _measurer!;
  }

  @override
  Widget build(BuildContext context) {
    final provider = docsEditorProvider(widget.projectId);
    final state = ref.watch(provider).value;
    if (state == null) return const SizedBox.shrink();
    final notifier = ref.read(provider.notifier);
    final blocks = state.doc.blocks;
    final settings = state.doc.settings;
    final direction = Directionality.of(context);
    final pasteboard = Theme.of(context).colorScheme.surfaceContainerHigh;
    return ColoredBox(
      color: pasteboard,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final metrics = DocMetrics.forView(settings, widget.view, constraints.maxWidth);
          final measurer = _measurerFor(metrics, settings, direction);
          final contentWidth = metrics.contentWidth(settings);
          final contentHeight = metrics.contentHeight(settings);
          final items = buildItems(
            blocks,
            contentWidth,
            (b, position, width) => measurer.height(b, position, width, blocks),
          );
          final pages = paginate(items, blocks, contentHeight);
          final rows = <_Row>[];
          for (var p = 0; p < pages.length; p++) {
            rows.add(_Top(p, p == 0));
            var used = 0.0;
            for (final item in pages[p]) {
              rows.add(_Body(item));
              used += item.height;
            }
            rows.add(_Bottom(p, (contentHeight - used).clamp(0, 1e9).toDouble(), p == pages.length - 1));
            if (p < pages.length - 1) rows.add(_Gap(p));
          }
          final pageOf = blockPages(pages);
          final range = state.range;
          final selecting = range != null;
          final pieces = {
            if (range != null)
              for (final p in rangePieces(blocks, range)) p.index: p,
          };
          final positions = listPositions(blocks);
          final onlyEmpty = blocks.length == 1 && blocks.first.isText && blocks.first.text.isEmpty;
          final indexOfKey = <String, int>{};
          String keyOf(_Row r) => switch (r) {
                _Top(:final page) => 'top-$page',
                _Body(:final item) => 'b-${blocks[item.first].id}',
                _Bottom(:final page) => 'bottom-$page',
                _Gap(:final page) => 'gap-$page',
              };
          for (var i = 0; i < rows.length; i++) {
            indexOfKey[keyOf(rows[i])] = i;
          }
          final total = pages.length;
          Widget strip(Widget child, {bool top = false, bool bottom = false}) => Center(
                child: Container(
                  width: metrics.sheetWidth,
                  padding: EdgeInsets.symmetric(horizontal: metrics.marginPx(settings)),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      left: const BorderSide(color: _sheetEdge),
                      right: const BorderSide(color: _sheetEdge),
                      top: top ? const BorderSide(color: _sheetEdge) : BorderSide.none,
                      bottom: bottom ? const BorderSide(color: _sheetEdge) : BorderSide.none,
                    ),
                  ),
                  child: child,
                ),
              );

          Widget textBlock(int i) {
            final b = blocks[i];
            final request = state.focusRequest;
            final piece = pieces[i];
            return DocTextBlock(
              key: ValueKey(b.id),
              registry: _registry,
              selecting: selecting,
              selection: piece == null ? null : (from: piece.from, to: piece.to),
              projectId: widget.projectId,
              block: b,
              position: positions[i],
              request: request != null && request.blockId == b.id ? request : null,
              active: widget.active,
              showHint: onlyEmpty,
              metrics: metrics,
              lineSpacing: b.lineSpacing ?? settings.lineSpacing,
            );
          }

          Widget imageBlock(DocBlock b, {required bool standalone}) => DocImageBlock(
                key: ValueKey(b.id),
                block: b,
                images: widget.images,
                selected: state.focusedId == b.id,
                width: docImageWidth(b, contentWidth),
                standalone: standalone,
                onTap: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  notifier.focus(b.id);
                },
              );

          Widget body(DocItem item) {
            final b = blocks[item.first];
            if (item.wrapped) {
              final column = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (var i = item.first + 1; i <= item.last; i++) textBlock(i)],
              );
              final image = imageBlock(b, standalone: false);
              const gap = SizedBox(width: docWrapGap);
              final imageFirst = b.align != CanvasTextAlign.end;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: imageFirst
                    ? [image, gap, Expanded(child: column)]
                    : [Expanded(child: column), gap, image],
              );
            }
            return switch (b.kind) {
              DocBlockKind.image => imageBlock(b, standalone: true),
              DocBlockKind.pageBreak => DocBreakBlock(
                  key: ValueKey(b.id),
                  block: b,
                  selected: state.focusedId == b.id,
                  onTap: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    notifier.focus(b.id);
                  },
                ),
              DocBlockKind.toc => DocTocBlock(
                  key: ValueKey(b.id),
                  block: b,
                  blocks: blocks,
                  metrics: metrics,
                  settings: settings,
                  pages: pageOf,
                  selected: state.focusedId == b.id,
                  onTap: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    notifier.focus(b.id);
                  },
                ),
              _ => textBlock(item.first),
            };
          }

          Widget runningLine(int page, {required bool header}) {
            final show = header ? settings.headerShows(page + 1) : settings.footerShows(page + 1);
            if (!show) return const SizedBox.shrink();
            final place = header ? DocPageNumber.header : DocPageNumber.footer;
            final hasNumber = settings.pageNumber == place;
            return DocRunningLine(
              text: header ? settings.header : settings.footer,
              textAlign: docTextAlign(header ? settings.headerAlign : settings.footerAlign),
              number: hasNumber ? docPageLabel(settings.numberStyle, page + 1, total) : null,
              numberAlign: docTextAlign(settings.numberAlign),
              metrics: metrics,
            );
          }

          Widget rowWidget(_Row r) {
            final margin = metrics.marginPx(settings);
            switch (r) {
              case _Top(:final page, :final first):
                return strip(
                  top: first,
                  GestureDetector(
                    key: Key('doc-header-$page'),
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: widget.onOpenSettings,
                    child: SizedBox(
                      height: margin,
                      child: Padding(
                        padding: EdgeInsets.only(top: margin * 0.4, bottom: margin * 0.2),
                        child: runningLine(page, header: true),
                      ),
                    ),
                  ),
                );
              case _Body(:final item):
                return strip(body(item));
              case _Bottom(:final page, :final slack, :final last):
                return strip(
                  bottom: true,
                  Column(
                    children: [
                      GestureDetector(
                        key: last ? const Key('doc-tail') : Key('doc-slack-$page'),
                        behavior: HitTestBehavior.opaque,
                        onTap: last ? notifier.focusEnd : null,
                        child: SizedBox(height: slack, width: double.infinity),
                      ),
                      GestureDetector(
                        key: Key('doc-footer-$page'),
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: widget.onOpenSettings,
                        child: SizedBox(
                          height: margin,
                          child: Padding(
                            padding: EdgeInsets.only(top: margin * 0.2, bottom: margin * 0.4),
                            child: runningLine(page, header: false),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              case _Gap():
                return const SizedBox(height: _pageGap);
            }
          }

          final list = ListView.builder(
            key: const Key('doc-page'),
            controller: _scroll,
            physics: _holding ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 96),
            itemCount: rows.length,
            findChildIndexCallback: (key) {
              if (key is! ValueKey<String>) return null;
              return indexOfKey[key.value];
            },
            itemBuilder: (context, i) => KeyedSubtree(
              key: ValueKey(keyOf(rows[i])),
              child: rowWidget(rows[i]),
            ),
          );
          // While selecting, press and hold then drag selects text across
          // paragraphs, and a tap goes back to typing at that point.
          final Widget surface = selecting
              ? GestureDetector(
                  key: const Key('doc-select-layer'),
                  behavior: HitTestBehavior.translucent,
                  onLongPressStart: _selectStart,
                  onLongPressMoveUpdate: _selectMove,
                  onTapUp: _selectTap,
                  child: KeyedSubtree(key: _listKey, child: list),
                )
              : KeyedSubtree(key: _listKey, child: list);
          final Widget held = Listener(
            key: const Key('doc-hold-listener'),
            behavior: HitTestBehavior.translucent,
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: _pointerEnd,
            onPointerCancel: _pointerEnd,
            child: surface,
          );
          final needsSideScroll = metrics.sheetWidth + 2 * sheetSideGap > constraints.maxWidth + 0.5;
          if (!needsSideScroll) return held;
          return SingleChildScrollView(
            key: const Key('doc-side-scroll'),
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: metrics.sheetWidth + 2 * sheetSideGap, child: held),
          );
        },
      ),
    );
  }
}
