import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../domain/custom_voice.dart';
import '../voice_cloner.dart';

final customVoiceRepositoryProvider = Provider<CustomVoiceRepository>(
  (ref) => CustomVoiceRepository(),
);

final voiceClonerProvider = Provider<VoiceCloner>((ref) {
  final cloner = VoiceCloner();
  ref.onDispose(cloner.dispose);
  return cloner;
});

/// User-cloned voices, newest first.
final customVoicesProvider =
    AsyncNotifierProvider<CustomVoicesNotifier, List<CustomVoice>>(
      CustomVoicesNotifier.new,
    );

class CustomVoicesNotifier extends AsyncNotifier<List<CustomVoice>> {
  @override
  Future<List<CustomVoice>> build() async {
    return ref.read(customVoiceRepositoryProvider).loadAll();
  }

  Future<CustomVoice> add({
    required String name,
    required String gender,
    required List<int> wavBytes,
    required int durationMs,
  }) async {
    final voice = await ref
        .read(customVoiceRepositoryProvider)
        .add(name: name, gender: gender, wavBytes: wavBytes, durationMs: durationMs);
    state = AsyncData([voice, ...state.value ?? const []]);
    return voice;
  }

  Future<void> delete(CustomVoice voice) async {
    await ref.read(customVoiceRepositoryProvider).delete(voice);
    state = AsyncData(
      (state.value ?? const []).where((v) => v.id != voice.id).toList(),
    );
  }
}

/// Every voice the cast sheet offers: the bundled presets first, then the
/// user-cloned voices. This is the single list the UI and the assignment logic
/// read, so a custom voice is selectable exactly like a bundled one.
final voiceLibraryProvider = Provider<List<VoiceOption>>((ref) {
  final pack = ref.watch(modelManifestProvider).value?.byKind(ModelKind.tts);
  final bundled = pack?.voices ?? const <VoiceOption>[];
  final custom = ref.watch(customVoicesProvider).value ?? const <CustomVoice>[];
  return [...bundled, for (final v in custom) v.toOption()];
});
