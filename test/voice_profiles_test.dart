import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/library/widgets/voice_profiles.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/script/domain/script_model.dart';

ModelPack _pack() => const ModelPack(
  id: 'tts',
  kind: ModelKind.tts,
  title: 't',
  subtitle: 's',
  params: '1',
  languages: ['es'],
  license: 'x',
  bytes: 1,
  engine: 'supertonic',
  files: [],
  voices: [
    VoiceOption(id: 'F1', sid: 0, label: 'Alba', gender: 'f', hint: 'cálida'),
    VoiceOption(id: 'F2', sid: 1, label: 'Coral', gender: 'f', hint: 'clara'),
    VoiceOption(id: 'M1', sid: 2, label: 'Bruno', gender: 'm', hint: 'serena'),
    VoiceOption(id: 'M2', sid: 3, label: 'Telmo', gender: 'm', hint: 'joven'),
  ],
);

Play _play(List<Character> cast) =>
    Play(id: 'p', title: 't', cast: cast, acts: const []);

void main() {
  test('reads gender from a Spanish honorific, never from a first name', () {
    expect(genderHintOf(const Character(id: 'a', name: 'Don Pedro')), 'm');
    expect(genderHintOf(const Character(id: 'a', name: 'Doña Ana')), 'f');
    // "Beatriz" has no honorific: no guess.
    expect(genderHintOf(const Character(id: 'a', name: 'Beatriz')), isNull);
  });

  test('a stored gender wins over the honorific', () {
    expect(
      genderHintOf(const Character(id: 'a', name: 'Don Pedro', gender: 'f')),
      'f',
    );
  });

  test('honorific characters get a voice of their gender', () {
    final play = _play(const [
      Character(id: 'pedro', name: 'Don Pedro'),
      Character(id: 'beatriz', name: 'Beatriz'),
    ]);
    final assignments = assignVoices(play, _pack().voices);
    final pack = _pack();
    final pedroVoice = pack.voices.firstWhere(
      (v) => v.id == assignments['pedro']!.voiceId,
    );
    expect(pedroVoice.gender, 'm');
  });

  test('every character gets a distinct voice', () {
    final play = _play(const [
      Character(id: 'a', name: 'Ana'),
      Character(id: 'b', name: 'Bruno'),
      Character(id: 'c', name: 'Carla'),
      Character(id: 'd', name: 'Diego'),
    ]);
    final assignments = assignVoices(play, _pack().voices);
    final ids = {
      'a',
      'b',
      'c',
      'd',
    }.map((role) => assignments[role]!.voiceId).toSet();
    expect(ids, hasLength(4));
  });
}
