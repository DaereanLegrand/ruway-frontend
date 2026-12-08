import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/speech/domain/custom_voice.dart';
import 'package:ruway/features/speech/wav_writer.dart';

void main() {
  late Directory root;
  late CustomVoiceRepository repo;
  setUp(() {
    root = Directory.systemTemp.createTempSync('ruway_voices_');
    repo = CustomVoiceRepository(root: () async => root);
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  List<int> buildClip() => WavWriter.encode(
    samples: Float32List.fromList(List.filled(2400, 0.1)),
    sampleRate: 24000,
  );

  test('adds, lists and deletes a cloned voice', () async {
    expect(await repo.loadAll(), isEmpty);
    final voice = await repo.add(
      name: 'Mi voz',
      gender: 'f',
      wavBytes: buildClip(),
      durationMs: 100,
    );
    expect(voice.name, 'Mi voz');
    expect(File(voice.file).existsSync(), isTrue);

    final all = await repo.loadAll();
    expect(all, hasLength(1));
    expect(all.first.id, voice.id);

    // The cast-sheet form points at the absolute WAV path.
    final option = voice.toOption();
    expect(option.absolute, isTrue);
    expect(option.reference, voice.file);
    expect(option.label, 'Mi voz');

    await repo.delete(voice);
    expect(await repo.loadAll(), isEmpty);
    expect(File(voice.file).existsSync(), isFalse);
  });

  test('the registry survives a fresh repository (persistence)', () async {
    await repo.add(
      name: 'A',
      gender: 'm',
      wavBytes: buildClip(),
      durationMs: 100,
    );
    final reopened = CustomVoiceRepository(root: () async => root);
    final all = await reopened.loadAll();
    expect(all, hasLength(1));
    expect(all.first.gender, 'm');
  });

  test('a corrupt registry does not throw', () async {
    final dir = Directory('${root.path}/voices')..createSync(recursive: true);
    File('${dir.path}/voices.json').writeAsStringSync('not json');
    expect(await repo.loadAll(), isEmpty);
  });
}
