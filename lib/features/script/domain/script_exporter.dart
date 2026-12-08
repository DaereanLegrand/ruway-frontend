import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import '../../speech/domain/custom_voice.dart';
import 'script_model.dart';

/// Renders a [Play] or a slice of it to portable files.
///
/// Two shapes, both plain files a user can open or send:
///  * `.ruway.json` — the full project, re-importable (same schema as the
///    on-device play files, so it round-trips).
///  * `.txt` — a readable script, one paragraph per block, with act/scene
///    headings, exactly the format the parser consumes.
///
/// A voices bundle is a `.zip` of the user's reference WAVs, so they travel
/// with the project when cloned voices are involved.
class ScriptExporter {
  ScriptExporter({Future<Directory> Function()? root})
    : _rootOverride = root;

  final Future<Directory> Function()? _rootOverride;

  Future<Directory> _outDir() async {
    final root = _rootOverride != null
        ? await _rootOverride()
        : await getTemporaryDirectory();
    final dir = Directory('${root.path}/exports');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// The whole play as a re-importable JSON project file.
  Future<File> exportProjectJson(Play play) async {
    final dir = await _outDir();
    final file = File('${dir.path}/${_slug(play.title)}.ruway.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(play.toJson()),
      flush: true,
    );
    return file;
  }

  /// The whole play as a readable, re-parsable script.
  Future<File> exportText(Play play) async {
    final dir = await _outDir();
    final file = File('${dir.path}/${_slug(play.title)}.txt');
    await file.writeAsString(renderText(play), flush: true);
    return file;
  }

  /// One scene as a readable, re-parsable script.
  ///
  /// The output is a valid Ruway script fragment: `ACTO <n>` + `ESCENA <n>.`
  /// + the scene's blocks, so it can be re-imported on its own.
  Future<File> exportScene(Play play, Act act, Scene scene) async {
    final dir = await _outDir();
    final file = File(
      '${dir.path}/${_slug(play.title)}-acto${act.number}-escena${scene.number}.txt',
    );
    await file.writeAsString(renderScene(act, scene), flush: true);
    return file;
  }

  /// The user's cloned voices as a zip of their reference WAVs + a manifest.
  Future<File?> exportVoices(List<CustomVoice> voices) async {
    if (voices.isEmpty) return null;
    final dir = await _outDir();
    final file = File('${dir.path}/voces-ruway.zip');
    final archive = Archive();
    for (final voice in voices) {
      final wav = File(voice.file);
      if (!await wav.exists()) continue;
      final bytes = await wav.readAsBytes();
      archive.addFile(
        ArchiveFile('${voice.id}-${_slug(voice.name)}.wav', bytes.length, bytes),
      );
    }
    final manifest = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(
        voices.map((v) => v.toJson()).toList(),
      ),
    );
    archive.addFile(
      ArchiveFile('voces.json', manifest.length, manifest),
    );
    final zipped = ZipEncoder().encode(archive);
    await file.writeAsBytes(zipped, flush: true);
    return file;
  }

  /// Human-readable script in the parser's own format.
  String renderText(Play play) {
    final out = StringBuffer()..writeln(play.title)..writeln();
    for (final act in play.acts) {
      out.writeln('ACTO ${_roman(act.number)}${_title(act.title)}');
      out.writeln();
      for (final scene in act.scenes) {
        out.write(renderScene(act, scene));
        out.writeln();
      }
    }
    return '${out.toString().trimRight()}\n';
  }

  /// One scene rendered as a script fragment.
  String renderScene(Act act, Scene scene) {
    final out = StringBuffer()
      ..writeln('ACTO ${_roman(act.number)}${_title(act.title)}')
      ..writeln()
      ..writeln('ESCENA ${scene.number}${_title(scene.title)}')
      ..writeln();
    for (final block in scene.blocks) {
      switch (block) {
        case ScriptLine(:final speakerId, :final text):
          final name = speakerId.toUpperCase();
          out.writeln('$name: $text');
          out.writeln();
        case StageDirection(:final text):
          out.writeln(text);
          out.writeln();
        case ScriptHeader():
          break;
      }
    }
    return '${out.toString().trimRight()}\n';
  }

  static String _title(String title) => title.trim().isEmpty
      ? ''
      : ' · ${title.trim()}';

  /// A filesystem-safe slug from a title.
  static String _slug(String input) {
    final folded = input
        .toLowerCase()
        .replaceAll(RegExp(r'[áàäâ]'), 'a')
        .replaceAll(RegExp(r'[éèëê]'), 'e')
        .replaceAll(RegExp(r'[íìïî]'), 'i')
        .replaceAll(RegExp(r'[óòöô]'), 'o')
        .replaceAll(RegExp(r'[úùüû]'), 'u')
        .replaceAll(RegExp(r'ñ'), 'n')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return folded.isEmpty ? 'obra' : folded;
  }
}

/// 1 -> "I" ... 12 -> "XII".
String _roman(int value) {
  const table = [
    (1000, 'M'),
    (900, 'CM'),
    (500, 'D'),
    (400, 'CD'),
    (100, 'C'),
    (90, 'XC'),
    (50, 'L'),
    (40, 'XL'),
    (10, 'X'),
    (9, 'IX'),
    (5, 'V'),
    (4, 'IV'),
    (1, 'I'),
  ];
  var remaining = value;
  final out = StringBuffer();
  for (final (size, glyph) in table) {
    while (remaining >= size) {
      out.write(glyph);
      remaining -= size;
    }
  }
  return out.toString();
}
