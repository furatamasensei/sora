import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../l10n/app_localizations.dart';
import '../data/memory_repository.dart';

class InstructionsState extends Equatable {
  const InstructionsState({this.about = '', this.style = '', this.saved = true, this.message, this.messageId = 0});
  final String about;
  final String style;

  /// Whether what is shown is already on the account.
  final bool saved;
  final String? message;
  final int messageId;

  InstructionsState copyWith({String? about, String? style, bool? saved, String? message}) => InstructionsState(
    about: about ?? this.about,
    style: style ?? this.style,
    saved: saved ?? this.saved,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [about, style, saved, message, messageId];
}

/// The two custom instructions, saved a moment after the last keystroke (the account's own copy, used by every
/// device on the next message).
class InstructionsCubit extends Cubit<InstructionsState> {
  InstructionsCubit(this._repo, {AppLocalizations? l10n, this.saveDelay = const Duration(milliseconds: 600)})
    : _l10n = l10n ?? lookupAppLocalizations(const Locale('id')),
      super(
        _repo.prefs == null
            ? const InstructionsState()
            : InstructionsState(about: _repo.prefs!.about, style: _repo.prefs!.style),
      );
  final MemoryRepository _repo;
  final AppLocalizations _l10n;
  final Duration saveDelay;
  Timer? _later;

  /// The page's opening read (the prefetch usually has it already).
  Future<void> load() async {
    if (await _repo.fetch() && !isClosed) {
      final p = _repo.prefs;
      if (p != null) emit(state.copyWith(about: p.about, style: p.style, saved: true));
    }
  }

  void setAbout(String value) => _change(state.copyWith(about: value, saved: false));

  void setStyle(String value) => _change(state.copyWith(style: value, saved: false));

  void _change(InstructionsState next) {
    emit(next);
    _later?.cancel();
    _later = Timer(saveDelay, saveNow);
  }

  Future<void> saveNow() async {
    _later?.cancel();
    final (about, style) = (state.about, state.style);
    final ok = await _repo.savePrefs(about: about, style: style);
    if (isClosed) return;
    emit(ok ? state.copyWith(saved: true) : state.copyWith(message: _l10n.memorySaveFailed));
  }

  @override
  Future<void> close() async {
    // a keystroke in the last moment is not lost when the page closes before the timer fires
    _later?.cancel();
    if (!state.saved) await _repo.savePrefs(about: state.about, style: state.style);
    return super.close();
  }
}
