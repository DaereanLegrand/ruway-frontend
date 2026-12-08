import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../models/model_manifest.dart';

/// A voice the user created by cloning a short recording.
///
/// The engine clones from a reference clip, so a user voice is simply a named
/// WAV plus the metadata the cast sheet needs. Stored on device only.
class CustomVoice {
  const CustomVoice({
    required this.id,
    required this.name,
    required this.gender,
    required this.file,
    required this.durationMs,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String gender;

  /// Absolute path to the mono 16-bit PCM WAV reference clip.
  final String file;

  final int durationMs;
  final DateTime createdAt;

  /// The cast-sheet form: an [VoiceOption] whose reference is a full path.
  VoiceOption toOption() => VoiceOption(
    id: id,
    label: name,
    gender: gender,
    hint: 'tu voz',
    reference: file,
    absolute: true,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'gender': gender,
    'file': file,
    'durationMs': durationMs,
    'createdAt': createdAt.toIso8601String(),
  };

  factory CustomVoice.fromJson(Map<String, Object?> json) => CustomVoice(
    id: json['id']! as String,
    name: json['name']! as String,
    gender: (json['gender'] as String?) ?? 'f',
    file: json['file']! as String,
    durationMs: (json['durationMs'] as int?) ?? 0,
    createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
        DateTime.now(),
  );
}

/// Stores user-cloned voices under ApplicationSupport/voices.
///
/// One JSON registry (`voices.json`) plus one WAV per voice. Atomic writes, so
/// an interrupted save never corrupts the library — the same discipline as the
/// play repository.
class CustomVoiceRepository {
  CustomVoiceRepository({Future<Directory> Function()? root})
    : _rootOverride = root;

  final Future<Directory> Function()? _rootOverride;

  Future<Directory> _dir() async {
    final root = _rootOverride != null
        ? await _rootOverride()
        : await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/voices');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// All user voices, newest first.
  Future<List<CustomVoice>> loadAll() async {
    final dir = await _dir();
    final registry = File('${dir.path}/voices.json');
    if (!await registry.exists()) return const [];
    try {
      final raw = jsonDecode(await registry.readAsString()) as List<Object?>;
      final voices = [
        for (final v in raw)
          CustomVoice.fromJson(v! as Map<String, Object?>),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return voices;
    } on Object {
      return const [];
    }
  }

  /// Writes the clip and registers the voice in one step.
  Future<CustomVoice> add({
    required String name,
    required String gender,
    required List<int> wavBytes,
    required int durationMs,
  }) async {
    final dir = await _dir();
    final id = 'uv-${DateTime.now().millisecondsSinceEpoch}';
    final wav = File('${dir.path}/$id.wav');
    await wav.writeAsBytes(wavBytes, flush: true);
    final voice = CustomVoice(
      id: id,
      name: name,
      gender: gender,
      file: wav.path,
      durationMs: durationMs,
      createdAt: DateTime.now(),
    );
    final all = [...await loadAll(), voice];
    await _writeRegistry(dir, all);
    return voice;
  }

  Future<void> delete(CustomVoice voice) async {
    final dir = await _dir();
    final all = (await loadAll()).where((v) => v.id != voice.id).toList();
    await _writeRegistry(dir, all);
    final file = File(voice.file);
    if (await file.exists()) await file.delete();
  }

  Future<void> _writeRegistry(
    Directory dir,
    List<CustomVoice> voices,
  ) async {
    final registry = File('${dir.path}/voices.json');
    final temp = File('${registry.path}.tmp');
    await temp.writeAsString(
      jsonEncode(voices.map((v) => v.toJson()).toList()),
      flush: true,
    );
    await temp.rename(registry.path);
  }
}
