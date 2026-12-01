/// Fixed palette keys for notes. The user's choice is content: it is never
/// inverted by the app theme.
enum NoteColor { none, yellow, mint, blue, pink, violet }

/// Maximum number of tags per note.
const int maxNoteTags = 10;

/// Maximum length of one tag.
const int maxTagLength = 30;

/// Maximum length of a category name.
const int maxCategoryNameLength = 40;

/// Normalizes tags: trims, strips `#`, lower-cases, drops empties and
/// duplicates, enforces limits. Total: never throws.
List<String> normalizeTags(Iterable<String> raw) {
  final seen = <String>{};
  final out = <String>[];
  for (final item in raw) {
    var t = item.trim();
    while (t.startsWith('#')) {
      t = t.substring(1);
    }
    t = t.trim().toLowerCase();
    if (t.isEmpty) continue;
    if (t.length > maxTagLength) t = t.substring(0, maxTagLength);
    if (seen.add(t)) out.add(t);
    if (out.length == maxNoteTags) break;
  }
  return out;
}

/// Splits user input such as `"mates, #examen"` into normalized tags.
List<String> parseTags(String input) => normalizeTags(input.split(','));

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Editable content of a note.
final class NoteDraft {
  /// Creates a draft; [tags] should already be normalized.
  const NoteDraft({
    this.title = '',
    this.content = '',
    this.color = NoteColor.none,
    this.categoryId,
    this.tags = const [],
  });

  /// An untouched, empty note.
  static const empty = NoteDraft();

  /// Title (may be empty).
  final String title;

  /// Body text.
  final String content;

  /// Palette key.
  final NoteColor color;

  /// Category id, or null for none.
  final String? categoryId;

  /// Normalized tags.
  final List<String> tags;

  /// Whether the draft has no user content at all.
  bool get isBlank =>
      title.trim().isEmpty && content.trim().isEmpty && tags.isEmpty;

  /// Returns a copy with the given fields replaced.
  NoteDraft copyWith({
    String? title,
    String? content,
    NoteColor? color,
    List<String>? tags,
  }) =>
      NoteDraft(
        title: title ?? this.title,
        content: content ?? this.content,
        color: color ?? this.color,
        categoryId: categoryId,
        tags: tags ?? this.tags,
      );

  /// Returns a copy with [id] as category (null clears it).
  NoteDraft withCategory(String? id) => NoteDraft(
        title: title,
        content: content,
        color: color,
        categoryId: id,
        tags: tags,
      );

  @override
  bool operator ==(Object other) =>
      other is NoteDraft &&
      other.title == title &&
      other.content == content &&
      other.color == color &&
      other.categoryId == categoryId &&
      _sameList(other.tags, tags);

  @override
  int get hashCode =>
      Object.hash(title, content, color, categoryId, Object.hashAll(tags));
}

/// A persisted note.
final class Note {
  /// Creates a note.
  const Note({
    required this.id,
    required this.draft,
    required this.createdAt,
    required this.updatedAt,
    required this.localRevision,
    this.deletedAt,
  });

  /// Stable UUID; Canvas references this id.
  final String id;

  /// Editable content.
  final NoteDraft draft;

  /// Creation instant (UTC).
  final DateTime createdAt;

  /// Last modification instant (UTC).
  final DateTime updatedAt;

  /// Tombstone instant, if deleted.
  final DateTime? deletedAt;

  /// Monotonic local revision.
  final int localRevision;

  /// Whether this note matches a search [query] in title, body or tags
  /// (case-insensitive). An empty query matches everything.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return draft.title.toLowerCase().contains(q) ||
        draft.content.toLowerCase().contains(q) ||
        draft.tags.any((t) => t.contains(q.startsWith('#') ? q.substring(1) : q));
  }

  @override
  bool operator ==(Object other) =>
      other is Note &&
      other.id == id &&
      other.draft == draft &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt &&
      other.localRevision == localRevision;

  @override
  int get hashCode =>
      Object.hash(id, draft, createdAt, updatedAt, deletedAt, localRevision);
}

/// A user-defined category.
final class NoteCategory {
  /// Creates a category.
  const NoteCategory({required this.id, required this.name});

  /// Stable UUID.
  final String id;

  /// Display name.
  final String name;

  @override
  bool operator ==(Object other) =>
      other is NoteCategory && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}
