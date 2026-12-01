/// What a canvas needs to draw a referenced note. Built from the live note, so
/// edits to the note show up in every canvas that references it.
final class NotePreview {
  /// Creates a preview.
  const NotePreview({required this.title, required this.content, this.colorArgb});

  /// Note title (may be empty).
  final String title;

  /// Note body.
  final String content;

  /// Note color as ARGB, or null for none.
  final int? colorArgb;
}
