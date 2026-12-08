import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/models/model_manifest.dart';

void main() {
  test('parses the shipped pocket-es pack', () {
    final raw = File('assets/models/manifest.json').readAsStringSync();
    final manifest = ModelManifest.fromJson(
      jsonDecode(raw) as Map<String, Object?>,
    );
    final pack = manifest.byKind(ModelKind.tts);
    expect(pack, isNotNull);
    expect(pack!.engine, 'pocket');
    expect(pack.bundled, isTrue);
    expect(pack.provider, isNotEmpty);
    expect(pack.pocket, isNotNull);
    expect(pack.pocket!.lmFlow, endsWith('.onnx'));
    expect(pack.voices.length, 20);
    // Voices are reference clips, not speaker ids.
    expect(pack.voices.every((v) => v.reference != null), isTrue);
    expect(pack.voices.map((v) => v.id).toSet().length, 20);
    // Both genders are offered (the Personajes sheet splits on this).
    expect(pack.voices.any((v) => v.gender == 'f'), isTrue);
    expect(pack.voices.any((v) => v.gender == 'm'), isTrue);
  });

  test('round-trips a pack through toJson/fromJson', () {
    final raw = File('assets/models/manifest.json').readAsStringSync();
    final manifest = ModelManifest.fromJson(
      jsonDecode(raw) as Map<String, Object?>,
    );
    final pack = manifest.byKind(ModelKind.tts)!;
    final again = ModelPack.fromJson(pack.toJson());
    expect(again.id, pack.id);
    expect(again.engine, pack.engine);
    expect(again.bundled, pack.bundled);
    expect(again.pocket!.lmMain, pack.pocket!.lmMain);
    expect(again.voices.first.reference, pack.voices.first.reference);
  });
}
