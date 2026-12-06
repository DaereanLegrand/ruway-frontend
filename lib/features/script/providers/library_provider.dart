import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../../../core/repositories/play_repository.dart';
import '../domain/script_model.dart';
import '../domain/script_parser.dart';

final playRepositoryProvider = Provider<PlayRepository>(
  (ref) => PlayRepository(),
);

const _parser = ScriptParser();

/// Every play on the device, newest first.
final libraryProvider = AsyncNotifierProvider<LibraryNotifier, List<Play>>(
  LibraryNotifier.new,
);

class LibraryNotifier extends AsyncNotifier<List<Play>> {
  @override
  Future<List<Play>> build() async {
    final t = dtimer('library.load');
    final plays = await ref.read(playRepositoryProvider).loadAll();
    t('loaded ${plays.length} play(s)');
    return plays;
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(
      () => ref.read(playRepositoryProvider).loadAll(),
    );
  }

  /// Creates an empty, named play. Its scenes are added later, one at a time.
  Future<Play> createEmpty(String title) async {
    final id = 'play-${DateTime.now().millisecondsSinceEpoch}';
    dlog('library.createEmpty', 'title="$title" id=$id');
    final play = Play(id: id, title: title, cast: const [], acts: const []);
    await ref.read(playRepositoryProvider).save(play);
    await refresh();
    dlog('library.createEmpty', 'saved + refreshed (${state.value?.length})');
    return play;
  }

  /// Adds one act/scene's worth of script to an existing play.
  ///
  /// The fragment is parsed on its own, then its blocks are merged into the
  /// play at [actNumber]/[sceneNumber]. New speakers are added to the cast, and
  /// every block id is re-keyed so it can never collide with the play's own.
  Future<Play> addScene({
    required String playId,
    required String source,
    required int actNumber,
    required int sceneNumber,
    String sceneTitle = '',
  }) async {
    Play? current;
    for (final p in state.value ?? const <Play>[]) {
      if (p.id == playId) current = p;
    }
    if (current == null) throw StateError('Obra no encontrada');

    // Parse the fragment. A fragment with no act/scene header is wrapped so the
    // parser captures its lines instead of dropping them as front matter.
    var parseSource = source;
    if (!ScriptParser.hasStructure(source)) {
      parseSource = 'ACTO $actNumber\n\nESCENA $sceneNumber. $sceneTitle\n\n$source';
    }
    final fragment = _parser.parse(parseSource, playId: playId);

    final blocks = <ScriptBlock>[
      for (final act in fragment.acts)
        for (final scene in act.scenes) ...scene.blocks,
    ];

    var ordinal = current.allLines.length;
    final reKeyed = <ScriptBlock>[];
    for (final block in blocks) {
      ordinal++;
      final id = 'a${actNumber}s${sceneNumber}b$ordinal';
      switch (block) {
        case ScriptLine(
          :final speakerId,
          :final text,
          :final number,
          :final expression,
          :final speed,
        ):
          reKeyed.add(
            ScriptLine(
              id: id,
              speakerId: speakerId,
              text: text,
              number: number,
              expression: expression,
              speed: speed,
            ),
          );
        case StageDirection(:final text):
          reKeyed.add(StageDirection(id: id, text: text));
        case ScriptHeader():
          break;
      }
    }

    final acts = [...current.acts];
    final actIndex = acts.indexWhere((a) => a.number == actNumber);
    final scene = Scene(
      id: 'a${actNumber}s$sceneNumber',
      number: sceneNumber,
      title: sceneTitle.trim(),
      blocks: List.unmodifiable(reKeyed),
    );
    if (actIndex < 0) {
      acts.add(
        Act(id: 'a$actNumber', number: actNumber, title: '', scenes: [scene]),
      );
    } else {
      final act = acts[actIndex];
      final scenes = [...act.scenes];
      final sceneIndex = scenes.indexWhere((s) => s.number == sceneNumber);
      if (sceneIndex < 0) {
        scenes.add(scene);
      } else {
        scenes[sceneIndex] = scene;
      }
      scenes.sort((a, b) => a.number.compareTo(b.number));
      acts[actIndex] = act.copyWith(scenes: scenes);
    }
    acts.sort((a, b) => a.number.compareTo(b.number));

    final cast = <Character>[...current.cast];
    for (final c in fragment.speakingCast) {
      if (!cast.any((existing) => existing.id == c.id)) cast.add(c);
    }
    if (!cast.any((c) => c.isNarrator)) {
      cast.add(
        const Character(id: 'narrator', name: 'Narración', isNarrator: true),
      );
    }

    final updated = current.copyWith(cast: cast, acts: acts);
    dlog(
      'library.addScene',
      'saving act=$actNumber scene=$sceneNumber blocks=${reKeyed.length} '
          'cast=${cast.length}',
    );
    await ref.read(playRepositoryProvider).save(updated);
    await refresh();
    dlog('library.addScene', 'saved + refreshed');
    return updated;
  }

  Future<void> save(Play play) async {
    await ref.read(playRepositoryProvider).save(play);
    await refresh();
  }

  /// Renames the play.
  Future<void> rename(String playId, String title) async {
    final play = _find(playId);
    if (play == null || title.trim().isEmpty) return;
    await save(play.withTitle(title.trim()));
  }

  /// Sets (or clears, with null) the actor's chosen character for the play.
  Future<void> setMyRole(String playId, String? characterId) async {
    final play = _find(playId);
    if (play == null) return;
    await save(play.withMyRole(characterId));
  }

  /// Edits a scene's act number/title and its own number/title.
  Future<void> editScene({
    required String playId,
    required String sceneId,
    required int actNumber,
    required String actTitle,
    required int sceneNumber,
    required String sceneTitle,
  }) async {
    final play = _find(playId);
    if (play == null) return;
    final updated = play.withSceneEdited(
      sceneId,
      (scene) => scene.copyWith(
        number: sceneNumber,
        title: sceneTitle.trim(),
      ),
      (act) => act.copyWith(number: actNumber, title: actTitle.trim()),
    );
    dlog('library.editScene', 'scene=$sceneId act=$actNumber sc=$sceneNumber');
    await save(updated);
  }

  /// Deletes a scene (and any act left empty).
  Future<void> deleteScene(String playId, String sceneId) async {
    final play = _find(playId);
    if (play == null) return;
    dlog('library.deleteScene', 'scene=$sceneId');
    await save(play.withSceneRemoved(sceneId));
  }

  Play? _find(String playId) {
    for (final p in state.value ?? const <Play>[]) {
      if (p.id == playId) return p;
    }
    return null;
  }

  Future<void> remove(String playId) async {
    await ref.read(playRepositoryProvider).delete(playId);
    await refresh();
  }
}

/// The play currently open, by id.
final playProvider = FutureProvider.family<Play?, String>((ref, playId) async {
  final plays = await ref.watch(libraryProvider.future);
  for (final play in plays) {
    if (play.id == playId) return play;
  }
  return null;
});
