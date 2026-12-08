/// Model pack manifest — what Ruway can ship or download, and how to verify it.
library;

enum ModelKind { tts }

/// One voice a pack exposes.
///
/// Pocket TTS selects a voice by a short **reference recording**, not by an
/// integer speaker id: [reference] is the bundled asset path (relative to the
/// pack's asset dir) of that recording. `sid` is kept only as a fallback for
/// engines that address speakers by index (none ship today).
class VoiceOption {
  const VoiceOption({
    required this.id,
    required this.label,
    required this.gender,
    this.hint,
    this.reference,
    this.sid = 0,
    this.absolute = false,
  });

  final String id;
  final String label;

  /// "f" or "m".
  final String gender;

  /// An optional short character note ("cálida", "teatral"). Omitted when the
  /// pack has no truthful note for the voice — never fabricate one.
  final String? hint;

  /// Reference WAV for cloning-style engines (pocket). Relative to the pack
  /// directory for a bundled voice; an absolute path for a user-cloned voice
  /// (see [absolute]). Null when the engine addresses voices by [sid].
  final String? reference;

  /// True when [reference] is a full path (a user voice), not a pack-relative
  /// one. Such voices live outside the pack and are never re-materialized.
  final bool absolute;

  /// Engine speaker id for index-based engines. Unused by pocket voices.
  final int sid;

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'gender': gender,
    if (hint != null) 'hint': hint,
    if (reference != null) 'ref': reference,
    if (absolute) 'absolute': true,
    if (sid != 0) 'sid': sid,
  };

  factory VoiceOption.fromJson(Map<String, Object?> json) => VoiceOption(
    id: json['id']! as String,
    label: json['label']! as String,
    gender: json['gender']! as String,
    hint: json['hint'] as String?,
    reference: json['ref'] as String?,
    absolute: (json['absolute'] as bool?) ?? false,
    sid: (json['sid'] as int?) ?? 0,
  );
}

class ModelFile {
  const ModelFile({required this.name, required this.bytes});

  final String name;
  final int bytes;

  Map<String, Object?> toJson() => {'name': name, 'bytes': bytes};

  factory ModelFile.fromJson(Map<String, Object?> json) => ModelFile(
    name: json['name']! as String,
    bytes: json['bytes']! as int,
  );
}

/// The five ONNX graphs plus the tokenizer files that make a Pocket TTS engine.
/// Paths are file names inside the pack directory.
class PocketModelFiles {
  const PocketModelFiles({
    required this.lmFlow,
    required this.lmMain,
    required this.encoder,
    required this.decoder,
    required this.textConditioner,
    required this.vocabJson,
    required this.tokenScoresJson,
  });

  final String lmFlow;
  final String lmMain;
  final String encoder;
  final String decoder;
  final String textConditioner;
  final String vocabJson;
  final String tokenScoresJson;

  Map<String, Object?> toJson() => {
    'lmFlow': lmFlow,
    'lmMain': lmMain,
    'encoder': encoder,
    'decoder': decoder,
    'textConditioner': textConditioner,
    'vocabJson': vocabJson,
    'tokenScoresJson': tokenScoresJson,
  };

  factory PocketModelFiles.fromJson(Map<String, Object?> json) =>
      PocketModelFiles(
        lmFlow: json['lmFlow']! as String,
        lmMain: json['lmMain']! as String,
        encoder: json['encoder']! as String,
        decoder: json['decoder']! as String,
        textConditioner: json['textConditioner']! as String,
        vocabJson: json['vocabJson']! as String,
        tokenScoresJson: json['tokenScoresJson']! as String,
      );
}

class ModelPack {
  const ModelPack({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.params,
    required this.languages,
    required this.license,
    required this.bytes,
    required this.engine,
    required this.files,
    this.pocket,
    this.assetDir,
    this.bundled = false,
    this.provider = 'cpu',
    this.voices = const [],
    this.numThreads = 2,
    this.numSteps = 1,
    this.sampleRate = 24000,
  });

  final String id;
  final ModelKind kind;
  final String title;
  final String subtitle;

  /// Human-readable parameter count ("≈99 M").
  final String params;

  final List<String> languages;
  final String license;

  /// Total size (bundled or downloaded).
  final int bytes;

  /// Engine key inside sherpa-onnx ("pocket", "supertonic", ...).
  final String engine;

  final List<ModelFile> files;

  /// Present when [engine] is `pocket`.
  final PocketModelFiles? pocket;

  /// The Flutter asset directory that holds this pack (bundled packs). Null when
  /// the pack is downloaded into ApplicationSupport.
  final String? assetDir;

  /// True when the pack files ship inside the app bundle (no network).
  final bool bundled;

  /// sherpa-onnx execution provider: "cpu", "coreml" or "nnapi".
  final String provider;

  final List<VoiceOption> voices;
  final int numThreads;
  final int numSteps;
  final int sampleRate;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'subtitle': subtitle,
    'params': params,
    'languages': languages,
    'license': license,
    'bytes': bytes,
    'engine': engine,
    if (pocket != null) 'pocket': pocket!.toJson(),
    if (assetDir != null) 'assetDir': assetDir,
    'bundled': bundled,
    'provider': provider,
    'numThreads': numThreads,
    'numSteps': numSteps,
    'sampleRate': sampleRate,
    'voices': voices.map((v) => v.toJson()).toList(),
    'files': files.map((f) => f.toJson()).toList(),
  };

  factory ModelPack.fromJson(Map<String, Object?> json) => ModelPack(
    id: json['id']! as String,
    kind: ModelKind.values.firstWhere((k) => k.name == json['kind']),
    title: json['title']! as String,
    subtitle: json['subtitle']! as String,
    params: json['params']! as String,
    languages: (json['languages']! as List<Object?>).cast<String>(),
    license: json['license']! as String,
    bytes: json['bytes']! as int,
    engine: json['engine']! as String,
    files: (json['files']! as List<Object?>)
        .map((f) => ModelFile.fromJson(f! as Map<String, Object?>))
        .toList(),
    pocket: json['pocket'] == null
        ? null
        : PocketModelFiles.fromJson(json['pocket']! as Map<String, Object?>),
    assetDir: json['assetDir'] as String?,
    bundled: (json['bundled'] as bool?) ?? false,
    provider: (json['provider'] as String?) ?? 'cpu',
    voices: ((json['voices'] as List<Object?>?) ?? const [])
        .map((v) => VoiceOption.fromJson(v! as Map<String, Object?>))
        .toList(),
    numThreads: (json['numThreads'] as int?) ?? 2,
    numSteps: (json['numSteps'] as int?) ?? 1,
    sampleRate: (json['sampleRate'] as int?) ?? 24000,
  );
}

class ModelManifest {
  const ModelManifest({required this.packs});

  final List<ModelPack> packs;

  ModelPack? byId(String id) {
    for (final pack in packs) {
      if (pack.id == id) return pack;
    }
    return null;
  }

  ModelPack? byKind(ModelKind kind) {
    for (final pack in packs) {
      if (pack.kind == kind) return pack;
    }
    return null;
  }

  factory ModelManifest.fromJson(Map<String, Object?> json) => ModelManifest(
    packs: (json['packs']! as List<Object?>)
        .map((p) => ModelPack.fromJson(p! as Map<String, Object?>))
        .toList(),
  );
}

/// Human-readable byte size (1.0 MB = 1e6 bytes, like the stores).
String formatBytes(int bytes) {
  if (bytes < 1000) return '$bytes B';
  final kb = bytes / 1000;
  if (kb < 1000) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1000;
  if (mb < 1000) return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
  return '${(mb / 1000).toStringAsFixed(2)} GB';
}


