import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/notes/domain/note_repository.dart';


export 'package:zeroboard/core/utilities/save_status.dart';

/// State of one open note editor.
final class NoteEditorState {
  /// Creates the state.
  const NoteEditorState({
    required this.note,
    required this.draft,
    required this.status,
  });

  /// Persisted note; null when it no longer exists.
  final Note? note;

  /// Current editable content.
  final NoteDraft draft;

  /// Autosave state.
  final SaveStatus status;

  /// Returns a modified copy.
  NoteEditorState copyWith({NoteDraft? draft, SaveStatus? status}) =>
      NoteEditorState(
        note: note,
        draft: draft ?? this.draft,
        status: status ?? this.status,
      );
}

/// Autosaving editor for one note. Edits are debounced; closing the editor
/// (dispose) and [flush] persist pending text so nothing typed is lost.
class NoteEditorNotifier extends AsyncNotifier<NoteEditorState> {
  /// Creates the notifier for [noteId].
  NoteEditorNotifier(this.noteId);

  /// Identity from the route path.
  final String noteId;

  /// Quiet period after the last keystroke before saving.
  static const debounce = Duration(milliseconds: 600);

  // Repository captured in build so the final save can still run after the
  // provider is disposed.
  late NoteRepository _repo;
  NoteDraft _draft = NoteDraft.empty;
  bool _dirty = false;
  bool _closed = false;
  bool _disposed = false;
  Timer? _timer;
  Future<void> _queue = Future<void>.value();

  @override
  Future<NoteEditorState> build() async {
    _repo = ref.read(noteRepositoryProvider);
    ref.onDispose(_onDispose);
    final note = await _repo.getById(noteId);
    _draft = note?.draft ?? NoteDraft.empty;
    if (note == null) _closed = true;
    return NoteEditorState(
      note: note,
      draft: _draft,
      status: SaveStatus.saved,
    );
  }

  /// Applies [change] to the draft and schedules an autosave.
  void edit(NoteDraft Function(NoteDraft current) change) {
    final current = state.value;
    if (current == null || _closed) return;
    final next = change(_draft);
    if (next == _draft) return;
    _draft = next;
    _dirty = true;
    state = AsyncData(current.copyWith(draft: next, status: SaveStatus.dirty));
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(flush()));
  }

  /// Persists pending edits now (also used to retry after an error).
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    _queue = _queue.then((_) => _persist());
    return _queue;
  }

  /// Deletes the note; no further autosave happens.
  Future<Result<void>> deleteNote() async {
    _closed = true;
    _timer?.cancel();
    await _queue;
    return _repo.delete(noteId);
  }

  Future<void> _persist() async {
    if (!_dirty || _closed) return;
    final draft = _draft;
    _dirty = false;
    _setStatus(SaveStatus.saving);
    final result = await _repo.save(noteId, draft);
    switch (result) {
      case Ok():
        _setStatus(_dirty ? SaveStatus.dirty : SaveStatus.saved);
      case Err():
        _dirty = true;
        _setStatus(SaveStatus.error);
    }
  }

  void _setStatus(SaveStatus status) {
    if (_disposed) return;
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(status: status));
  }

  void _onDispose() {
    _disposed = true;
    _timer?.cancel();
    if (_closed) return;
    if (_draft.isBlank) {
      // A note the user never wrote anything in is discarded.
      unawaited(_queue.then((_) => _repo.delete(noteId)));
    } else if (_dirty) {
      unawaited(_queue.then((_) => _repo.save(noteId, _draft)));
    }
  }
}

/// Editor provider, keyed by note id.
final noteEditorProvider = AsyncNotifierProvider.autoDispose
    .family<NoteEditorNotifier, NoteEditorState, String>(
  NoteEditorNotifier.new,
  // Unreadable content does not heal by itself: the screen offers a manual retry.
  retry: (_, _) => null,
);
