import '../../models/model_manifest.dart';
import '../../script/domain/script_model.dart';

/// A character's effective voice, resolved from the play's choice and the
/// manifest default.
///
/// The [option] carries the reference recording (pocket) or sid (index engine);
/// [voiceId] is its stable id, which is what the cache key and the saved play
/// store.
class VoiceAssignment {
  const VoiceAssignment({
    required this.characterId,
    required this.voiceId,
    required this.option,
    required this.speed,
  });

  final String characterId;
  final String voiceId;
  final VoiceOption option;
  final double speed;
}

/// Assigns each character a distinct voice from [voices].
///
/// Characters keep the voice stored on the play when it still exists in the
/// pool; the rest are handed out in order so two characters never share a
/// timbre unless the cast is larger than the voice pool.
Map<String, VoiceAssignment> assignVoices(Play play, List<VoiceOption> voices) {
  final result = <String, VoiceAssignment>{};
  if (voices.isEmpty) return result;

  final used = <String>{};
  final actors = play.speakingCast;

  VoiceAssignment assignmentFor(Character c, VoiceOption voice) =>
      VoiceAssignment(
        characterId: c.id,
        voiceId: voice.id,
        option: voice,
        speed: voiceSpeedFor(c.id),
      );

  // Pass 1: honour stored choices.
  for (final character in actors) {
    final stored = character.voiceId;
    if (stored == null) continue;
    final voice = voices.where((v) => v.id == stored).firstOrNull;
    if (voice == null || used.contains(voice.id)) continue;
    used.add(voice.id);
    result[character.id] = assignmentFor(character, voice);
  }

  // Pass 1b: a character with a stored gender — or a name that states one
  // ("Don Pedro", "Doña Ana") — takes from that pool first, so a male part is
  // never read by a female timbre on the first automatic assignment.
  final genderPending = actors
      .where((c) => !result.containsKey(c.id) && genderHintOf(c) != null)
      .toList();
  for (final character in genderPending) {
    final gender = genderHintOf(character);
    final pool = voices.where((v) => v.gender == gender).toList();
    final voice = _nextUnused(pool, used);
    if (voice == null) continue;
    used.add(voice.id);
    result[character.id] = assignmentFor(character, voice);
  }

  // Pass 2: fill the rest by alternating between the female and male pools.
  //
  // The app cannot know a character's gender, and guessing wrong is worse than
  // being neutral, so the goal here is only that a cast never sounds like one
  // person and never reuses a timbre: alternate, then wrap with the remainder.
  final remaining = actors.where((c) => !result.containsKey(c.id)).toList();
  final femalePool = voices.where((v) => v.gender == 'f').toList();
  final malePool = voices.where((v) => v.gender == 'm').toList();
  for (var i = 0; i < remaining.length; i++) {
    final character = remaining[i];
    final preferFemale = i.isEven;
    final primary = preferFemale ? femalePool : malePool;
    final secondary = preferFemale ? malePool : femalePool;
    final primaryVoice = _nextUnused(primary, used);
    final voice =
        primaryVoice ??
        _nextUnused(secondary, used) ??
        voices[i % voices.length];
    used.add(voice.id);
    result[character.id] = assignmentFor(character, voice);
  }

  // Narrator: the actor's chosen voice, else the last one (distinct, slower).
  final narratorVoice =
      (play.narratorVoiceId == null
          ? null
          : voices.where((v) => v.id == play.narratorVoiceId).firstOrNull) ??
      voices.last;
  result['narrator'] = VoiceAssignment(
    characterId: 'narrator',
    voiceId: narratorVoice.id,
    option: narratorVoice,
    speed: 0.96,
  );

  return result;
}

/// The gender a character is known to have: stored, or read from a Spanish
/// honorific. Never guessed from a first name, which would be wrong as often as
/// right.
String? genderHintOf(Character character) {
  if (character.gender != null) return character.gender;
  final name = character.name.toLowerCase();
  if (name.startsWith('don ') || name.startsWith('san ')) return 'm';
  if (name.startsWith('doña ') ||
      name.startsWith('dona ') ||
      name.startsWith('santa ')) {
    return 'f';
  }
  return null;
}

/// The first voice of [pool] not yet in [used], or null when the pool is spent.
VoiceOption? _nextUnused(List<VoiceOption> pool, Set<String> used) {
  for (final voice in pool) {
    if (!used.contains(voice.id)) return voice;
  }
  return null;
}

/// A tiny, stable per-character tempo tilt so the cast sounds less uniform.
/// Deterministic by id: the same character always speaks at the same pace.
double voiceSpeedFor(String characterId) {
  var hash = 0;
  for (final unit in characterId.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  final tilt = (hash % 9) - 4; // -4…4
  return (1.0 + tilt * 0.012).clamp(0.9, 1.1);
}
