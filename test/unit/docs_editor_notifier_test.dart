import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_range.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';

import '../support/fakes.dart';

void main() {
  late ProviderContainer container;
  late FakeDocsRepository repo;
  late FakeClock clock;
  late DocsEditorNotifier notifier;

  DocsEditorState state() => container.read(docsEditorProvider('p')).requireValue;
  List<String> texts() => [for (final b in state().doc.blocks) b.text];

  Future<void> open() async {
    container = ProviderContainer(overrides: [
      docsRepositoryProvider.overrideWithValue(repo),
      idGeneratorProvider.overrideWithValue(SequentialIds()),
      clockProvider.overrideWithValue(clock),
    ]);
    addTearDown(container.dispose);
    container.listen(docsEditorProvider('p'), (_, _) {});
    await container.read(docsEditorProvider('p').future);
    notifier = container.read(docsEditorProvider('p').notifier);
  }

  setUp(() async {
    repo = FakeDocsRepository();
    clock = FakeClock();
    await open();
  });

  test('a new document opens on one empty paragraph, saved', () {
    expect(state().doc.blocks, hasLength(1));
    expect(state().status, SaveStatus.saved);
    expect(state().canUndo, isFalse);
  });

  group('typing', () {
    test('typing in one block within a second is one undo step', () {
      notifier
        ..updateText('block-0', 'H', const [])
        ..updateText('block-0', 'Ho', const [])
        ..updateText('block-0', 'Hol', const []);
      expect(texts(), ['Hol']);
      notifier.undo();
      expect(texts(), ['']);
      expect(state().canUndo, isFalse);
      expect(state().canRedo, isTrue);
      notifier.redo();
      expect(texts(), ['Hol']);
    });

    test('a pause starts a new undo step', () {
      notifier.updateText('block-0', 'Hola', const []);
      clock.advance(docsTypingWindow + const Duration(milliseconds: 1));
      notifier.updateText('block-0', 'Hola mundo', const []);
      notifier.undo();
      expect(texts(), ['Hola']);
    });

    test('an unchanged text is not an edit', () {
      notifier.updateText('block-0', '', const []);
      expect(state().canUndo, isFalse);
      expect(state().status, SaveStatus.saved);
    });

    test('character styles are stored with the text', () {
      const runs = [StyleRun(0, 2, RunStyle(bold: true))];
      notifier.updateText('block-0', 'Hola', runs);
      expect(state().doc.blocks.single.runs, runs);
    });
  });

  group('line breaks', () {
    test('Enter splits the block and puts the caret in the new one', () {
      notifier.updateText('block-0', 'Hola', const []);
      notifier.splitAtNewlines('block-0', 'Ho\nla', const [], 3);
      expect(texts(), ['Ho', 'la']);
      final request = state().focusRequest!;
      expect(request.blockId, state().doc.blocks[1].id);
      expect(request.offset, 0);
      expect(state().focusedId, request.blockId);
    });

    test('a paste with several lines makes several blocks', () {
      notifier.splitAtNewlines('block-0', 'a\nb\nc', const [], 5);
      expect(texts(), ['a', 'b', 'c']);
      expect(state().focusRequest!.blockId, state().doc.blocks.last.id);
    });

    test('Enter on an empty list item ends the list', () {
      notifier
        ..setList('block-0', CanvasListStyle.bullet)
        ..splitAtNewlines('block-0', '\n', const [], 1);
      expect(state().doc.blocks, hasLength(1));
      expect(state().doc.blocks.single.list, CanvasListStyle.none);
    });

    test('Enter in a list item continues the list', () {
      notifier
        ..updateText('block-0', 'uno', const [])
        ..setList('block-0', CanvasListStyle.numbered)
        ..splitAtNewlines('block-0', 'uno\n', const [], 4);
      expect(state().doc.blocks.map((b) => b.list), everyElement(CanvasListStyle.numbered));
      expect(state().doc.blocks, hasLength(2));
    });

    test('a heading is followed by a paragraph', () {
      notifier
        ..updateText('block-0', 'Título', const [])
        ..setKind('block-0', DocBlockKind.heading1)
        ..splitAtNewlines('block-0', 'Título\n', const [], 7);
      expect(state().doc.blocks.map((b) => b.kind), [DocBlockKind.heading1, DocBlockKind.paragraph]);
    });
  });

  group('backspace at the start of a block', () {
    test('first drops the list marker, then the heading, then joins', () {
      notifier
        ..splitAtNewlines('block-0', 'uno\ndos', const [], 7)
        ..setKind('id-1', DocBlockKind.heading2)
        ..setList('id-1', CanvasListStyle.bullet);
      notifier.mergeWithPrevious('id-1');
      expect(state().doc.blocks[1].list, CanvasListStyle.none);
      expect(state().doc.blocks[1].kind, DocBlockKind.heading2);
      notifier.mergeWithPrevious('id-1');
      expect(state().doc.blocks[1].kind, DocBlockKind.paragraph);
      notifier.mergeWithPrevious('id-1');
      expect(texts(), ['unodos']);
      expect(state().focusRequest!.blockId, 'block-0');
      expect(state().focusRequest!.offset, 3);
    });

    test('the first block has nothing to join', () {
      notifier.updateText('block-0', 'x', const []);
      notifier.mergeWithPrevious('block-0');
      expect(texts(), ['x']);
    });

    test('before an image: an empty block is removed, a filled one selects the image', () {
      notifier.updateText('block-0', 'x', const []);
      notifier.focus('block-0');
      final image = notifier.insertImage('asset-1', 2)!;
      // blocks: x, image, (empty tail)
      final tail = state().doc.blocks.last.id;
      notifier.mergeWithPrevious(tail);
      expect(state().doc.blocks.map((b) => b.id), ['block-0', image]);
      expect(state().focusedId, image);

      notifier.insertImage('asset-2', 2);
      // blocks: x, image, image2, tail2 — fill the tail and press backspace.
      final tail2 = state().doc.blocks.last.id;
      notifier.updateText(tail2, 'abc', const []);
      notifier.mergeWithPrevious(tail2);
      expect(texts().last, 'abc');
      expect(state().focused!.isImage, isTrue);
    });
  });

  group('images', () {
    test('an image goes after the focused block, followed by a paragraph to type in', () {
      notifier
        ..updateText('block-0', 'uno', const [])
        ..focus('block-0');
      final id = notifier.insertImage('asset-1', 1.5)!;
      final blocks = state().doc.blocks;
      expect(blocks.map((b) => b.isImage), [false, true, false]);
      expect(blocks[1].id, id);
      expect(blocks[1].assetId, 'asset-1');
      expect(blocks[1].fraction, 0.6);
      expect(blocks[1].align, CanvasTextAlign.center);
      expect(state().focusRequest!.blockId, blocks[2].id);
    });

    test('an image in the middle reuses the paragraph that follows', () {
      notifier.splitAtNewlines('block-0', 'a\nb', const [], 3);
      notifier
        ..focus('block-0')
        ..insertImage('asset-1', 1);
      expect(state().doc.blocks.map((b) => b.isImage), [false, true, false]);
      expect(texts(), ['a', '', 'b']);
    });

    test('bad aspect ratios fall back and the size is clamped', () {
      final id = notifier.insertImage('asset-1', 0)!;
      expect(state().doc.blocks.firstWhere((b) => b.id == id).aspect, 1.5);
      notifier.setImageFraction(id, 5);
      expect(state().doc.blocks.firstWhere((b) => b.id == id).fraction, maxImageFraction);
      notifier.setImageFraction(id, 0);
      expect(state().doc.blocks.firstWhere((b) => b.id == id).fraction, minImageFraction);
    });

    test('an image cannot be turned into text', () {
      final id = notifier.insertImage('asset-1', 1)!;
      notifier.setKind(id, DocBlockKind.heading1);
      expect(state().doc.blocks.firstWhere((b) => b.id == id).isImage, isTrue);
    });

    test('deleting the only block leaves an empty paragraph', () {
      notifier.updateText('block-0', 'x', const []);
      notifier.deleteBlock('block-0');
      expect(state().doc.blocks, hasLength(1));
      expect(texts(), ['']);
    });

    test('deleting an image selects its neighbour', () {
      notifier.focus('block-0');
      final id = notifier.insertImage('asset-1', 1)!;
      notifier.deleteBlock(id);
      expect(state().doc.blocks.any((b) => b.isImage), isFalse);
      expect(state().focusedId, 'block-0');
    });

    test('focusEnd adds a paragraph after a trailing image', () {
      notifier
        ..focus('block-0')
        ..insertImage('asset-1', 1);
      final tail = state().doc.blocks.last.id;
      notifier.deleteBlock(tail);
      expect(state().doc.blocks.last.isImage, isTrue);
      notifier.focusEnd();
      expect(state().doc.blocks.last.isImage, isFalse);
      expect(state().focusRequest!.blockId, state().doc.blocks.last.id);
    });
  });

  group('block format', () {
    test('kind, alignment and list apply to the block and can be undone', () {
      notifier
        ..setKind('block-0', DocBlockKind.quote)
        ..setAlign('block-0', CanvasTextAlign.end)
        ..setList('block-0', CanvasListStyle.dash);
      final b = state().doc.blocks.single;
      expect([b.kind, b.align, b.list], [DocBlockKind.quote, CanvasTextAlign.end, CanvasListStyle.dash]);
      notifier.undo();
      expect(state().doc.blocks.single.list, CanvasListStyle.none);
    });

    test('an edit that changes nothing is not recorded', () {
      notifier.setKind('block-0', DocBlockKind.paragraph);
      expect(state().canUndo, isFalse);
    });
  });

  group('history', () {
    test('undo drops the focus of a block that is gone', () {
      notifier.splitAtNewlines('block-0', 'a\nb', const [], 3);
      final second = state().doc.blocks[1].id;
      expect(state().focusedId, second);
      notifier.undo();
      expect(state().doc.blocks, hasLength(1));
      expect(state().focusedId, isNull);
    });

    test('a new edit clears redo, history is bounded', () {
      notifier.setList('block-0', CanvasListStyle.bullet);
      notifier.undo();
      expect(state().canRedo, isTrue);
      notifier.setAlign('block-0', CanvasTextAlign.center);
      expect(state().canRedo, isFalse);
      for (var i = 0; i < docsHistoryLimit + 20; i++) {
        notifier.setAlign('block-0', i.isEven ? CanvasTextAlign.end : CanvasTextAlign.start);
      }
      var steps = 0;
      while (state().canUndo) {
        notifier.undo();
        steps++;
      }
      expect(steps, docsHistoryLimit);
    });
  });

  group('autosave', () {
    test('edits are saved after the debounce', () async {
      notifier.updateText('block-0', 'Hola', const []);
      expect(state().status, SaveStatus.dirty);
      await Future<void>.delayed(DocsEditorNotifier.debounce + const Duration(milliseconds: 200));
      expect(repo.docs['p']!.blocks.single.text, 'Hola');
      expect(state().status, SaveStatus.saved);
    });

    test('a failed save keeps the changes and can be retried', () async {
      repo.failSave = true;
      notifier.updateText('block-0', 'Hola', const []);
      await notifier.flush();
      expect(state().status, SaveStatus.error);
      expect(texts(), ['Hola']);
      repo.failSave = false;
      await notifier.flush();
      expect(state().status, SaveStatus.saved);
      expect(repo.docs['p']!.blocks.single.text, 'Hola');
    });

    test('closing the editor saves what is pending', () async {
      final own = FakeDocsRepository();
      final c = ProviderContainer(overrides: [
        docsRepositoryProvider.overrideWithValue(own),
        idGeneratorProvider.overrideWithValue(SequentialIds()),
        clockProvider.overrideWithValue(clock),
      ]);
      c.listen(docsEditorProvider('q'), (_, _) {});
      await c.read(docsEditorProvider('q').future);
      c.read(docsEditorProvider('q').notifier).updateText('block-0', 'Pendiente', const []);
      c.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(own.docs['q']!.blocks.single.text, 'Pendiente');
    });
  });

  test('unreadable content fails to open and is never overwritten', () async {
    final bad = FakeDocsRepository()..failLoad = const ContentFailure('content_corrupt');
    final c = ProviderContainer(overrides: [
      docsRepositoryProvider.overrideWithValue(bad),
      idGeneratorProvider.overrideWithValue(SequentialIds()),
      clockProvider.overrideWithValue(clock),
    ]);
    c.listen(docsEditorProvider('x'), (_, _) {});
    await expectLater(c.read(docsEditorProvider('x').future), throwsA(isA<DocsLoadError>()));
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bad.saveCount, 0);
  });

  group('page tools', () {
    test('a page break and a table of contents are inserted and undone', () {
      notifier
        ..insertPageBreak()
        ..insertToc('Contenido');
      final kinds = [for (final b in state().doc.blocks) b.kind];
      expect(kinds, contains(DocBlockKind.pageBreak));
      expect(kinds, contains(DocBlockKind.toc));
      expect(kinds.last, DocBlockKind.paragraph);
      notifier.undo();
      expect([for (final b in state().doc.blocks) b.kind], isNot(contains(DocBlockKind.toc)));
    });

    test('line spacing applies to one paragraph and can be cleared', () {
      notifier.setLineSpacing('block-0', 2);
      expect(state().doc.blocks.first.lineSpacing, 2);
      notifier.setLineSpacing('block-0', null);
      expect(state().doc.blocks.first.lineSpacing, isNull);
    });

    test('settings change as one undo step', () {
      notifier.setSettings(const DocSettings(paper: DocPaper.letter, header: 'H'));
      expect(state().doc.settings.paper, DocPaper.letter);
      expect(state().doc.settings.header, 'H');
      notifier.undo();
      expect(state().doc.settings, const DocSettings());
    });
  });

  group('selection across paragraphs', () {
    setUp(() {
      notifier
        ..updateText('block-0', 'Hola mundo', const [])
        ..splitAtNewlines('block-0', 'Hola mundo\nAdios', const [], 17);
    });

    String second() => state().doc.blocks[1].id;

    test('format applies to the whole selection and is one undo step', () {
      notifier
        ..selectRange(DocRange('block-0', 5, second(), 3))
        ..rangeToggleAttr(TextAttr.bold);
      expect(rangeAttrOn(state().doc.blocks, state().range!, TextAttr.bold), isTrue);
      notifier.rangeSetAlign(CanvasTextAlign.center);
      expect([for (final b in state().doc.blocks) b.align], everyElement(CanvasTextAlign.center));
      notifier.undo();
      expect([for (final b in state().doc.blocks) b.align], everyElement(CanvasTextAlign.start));
      // Undo ends the selection.
      expect(state().range, isNull);
    });

    test('copying gives the text and deleting joins the paragraphs', () {
      notifier.selectRange(DocRange('block-0', 5, second(), 3));
      expect(notifier.selectedText(), 'mundo\nAdi');
      notifier.deleteRange();
      expect(texts(), ['Hola os']);
      expect(state().range, isNull);
      expect(state().focusRequest?.offset, 5);
    });

    test('select all, then a tap puts the caret back and ends the selection', () {
      notifier.selectAll();
      expect(notifier.selectedText(), 'Hola mundo\nAdios');
      notifier.placeCaret('block-0', 4);
      expect(state().range, isNull);
      expect(state().focusedId, 'block-0');
      expect(state().focusRequest?.offset, 4);
    });

    test('focusing a block ends the selection', () {
      notifier.selectAll();
      notifier.focus('block-0');
      expect(state().range, isNull);
    });
  });
}
