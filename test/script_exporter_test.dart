import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/script/domain/script_exporter.dart';
import 'package:ruway/features/script/domain/script_model.dart';

Play _play() {
  // Minimal hand-built play so the test does not depend on the parser.
  return const Play(
    id: 'p',
    title: 'Obra de prueba',
    cast: [],
    acts: [
      Act(
        id: 'a1',
        number: 1,
        title: 'La noche',
        scenes: [
          Scene(
            id: 'a1s1',
            number: 1,
            title: 'El principio',
            blocks: [
              ScriptLine(id: 'l1', speakerId: 'ana', text: 'Hola.'),
              StageDirection(id: 'd1', text: 'Silencio.'),
            ],
          ),
        ],
      ),
    ],
  );
}

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ruway_export_'));
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('renders a re-parsable text script', () {
    final text = ScriptExporter(root: () async => root).renderText(_play());
    expect(text, contains('ACTO I'));
    expect(text, contains('ESCENA 1'));
    expect(text, contains('ANA: Hola.'));
    expect(text, contains('Silencio.'));
  });

  test('exports a readable .txt file', () async {
    final file = await ScriptExporter(
      root: () async => root,
    ).exportText(_play());
    expect(file.path, endsWith('.txt'));
    expect(await file.exists(), isTrue);
    expect(await file.readAsString(), contains('ANA: Hola.'));
  });

  test('exports the project as re-importable JSON', () async {
    final file = await ScriptExporter(
      root: () async => root,
    ).exportProjectJson(_play());
    expect(file.path, endsWith('.ruway.json'));
    final decoded =
        jsonDecode(await file.readAsString()) as Map<String, Object?>;
    final restored = Play.fromJson(decoded);
    expect(restored.id, 'p');
    expect(restored.allLines.first.text, 'Hola.');
  });

  test('exports a single scene as a fragment', () async {
    final play = _play();
    final file = await ScriptExporter(root: () async => root).exportScene(
      play,
      play.acts.first,
      play.acts.first.scenes.first,
    );
    expect(file.path, contains('acto1-escena1'));
    expect(await file.readAsString(), contains('ESCENA 1'));
  });
}
