import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  Future<List<Play>> build() => ref.read(playRepositoryProvider).loadAll();

  Future<void> refresh() async {
    state = await AsyncValue.guard(
      () => ref.read(playRepositoryProvider).loadAll(),
    );
  }

  Future<Play> addFromSource({
    required String source,
    required String playId,
    String? sourceName,
  }) async {
    final play = _parser.parse(
      source,
      playId: playId,
      sourceName: sourceName,
      createdAt: DateTime.now(),
    );
    await ref.read(playRepositoryProvider).save(play);
    await refresh();
    return play;
  }

  Future<Play> addSample() async {
    final source = await rootBundle.loadString(
      'assets/scripts/mucho_ruido.txt',
    );
    return addFromSource(
      source: source,
      playId: 'sample-mucho-ruido',
      sourceName: 'mucho_ruido.txt',
    );
  }

  Future<void> save(Play play) async {
    await ref.read(playRepositoryProvider).save(play);
    await refresh();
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
