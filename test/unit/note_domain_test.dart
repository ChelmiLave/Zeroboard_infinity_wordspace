import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/notes/domain/note.dart';

Note _note(NoteDraft d) => Note(
      id: 'n',
      draft: d,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      localRevision: 1,
    );

void main() {
  group('normalizeTags / parseTags', () {
    test('trims, strips #, lower-cases and dedupes keeping order', () {
      expect(parseTags(' #Examen, mates,EXAMEN , ,##Mates '), ['examen', 'mates']);
    });

    test('enforces count and length limits', () {
      final many = List.generate(25, (i) => 't$i');
      expect(normalizeTags(many), hasLength(maxNoteTags));
      expect(normalizeTags(['a' * 99]).single, hasLength(maxTagLength));
    });

    test('empty input yields no tags', () {
      expect(parseTags('  , ,'), isEmpty);
    });
  });

  group('Note.matches', () {
    final note = _note(const NoteDraft(
      title: 'Fotosíntesis',
      content: 'La planta convierte luz en energía',
      tags: ['biologia', 'examen'],
    ));

    test('matches title, body and tags case-insensitively', () {
      expect(note.matches('FOTOSÍNTESIS'), isTrue);
      expect(note.matches('energía'), isTrue);
      expect(note.matches('#exam'), isTrue);
      expect(note.matches('exam'), isTrue);
    });

    test('empty query matches all, unknown text does not', () {
      expect(note.matches('   '), isTrue);
      expect(note.matches('quimica'), isFalse);
    });
  });

  test('NoteDraft equality compares tags by value; isBlank ignores color', () {
    expect(const NoteDraft(tags: ['a']), const NoteDraft(tags: ['a']));
    expect(const NoteDraft(color: NoteColor.pink).isBlank, isTrue);
    expect(const NoteDraft(content: 'x').isBlank, isFalse);
  });
}
