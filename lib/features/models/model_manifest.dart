/// Model pack manifest — what Ruway can download, and how to verify it.
library;

enum ModelKind { tts, asr }

/// One voice a pack exposes. `sid` is the engine's speaker id.
class VoiceOption {
  const VoiceOption({
    required this.id,
    required this.sid,
    required this.label,
    required this.gender,
    required this.hint,
  });

  final String id;
  final int sid;
  final String label;

  /// "f" or "m".
  final String gender;

  /// A short character note ("cálida", "teatral").
  final String hint;

  Map<String, Object?> toJson() => {
    'id': id,
    'sid': sid,
    'label': label,
    'gender': gender,
    'hint': hint,
  };

  factory VoiceOption.fromJson(Map<String, Object?> json) => VoiceOption(
    id: json['id']! as String,
    sid: json['sid']! as int,
    label: json['label']! as String,
    gender: json['gender']! as String,
    hint: json['hint']! as String,
  );
}

class ModelFile {
  const ModelFile({
    required this.name,
    required this.bytes,
    required this.sha256,
    required this.url,
  });

  final String name;
  final int bytes;
  final String sha256;
  final String url;

  Map<String, Object?> toJson() => {
    'name': name,
    'bytes': bytes,
    'sha256': sha256,
    'url': url,
  };

  factory ModelFile.fromJson(Map<String, Object?> json) => ModelFile(
    name: json['name']! as String,
    bytes: json['bytes']! as int,
    sha256: json['sha256']! as String,
    url: json['url']! as String,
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
    this.voices = const [],
    this.numThreads = 2,
    this.numSteps = 8,
    this.sampleRate = 16000,
    this.required = true,
  });

  final String id;
  final ModelKind kind;
  final String title;
  final String subtitle;

  /// Human-readable parameter count ("≈99 M").
  final String params;

  final List<String> languages;
  final String license;

  /// Total download size.
  final int bytes;

  /// Engine key inside sherpa-onnx ("supertonic", "nemo-ctc", "moonshine").
  final String engine;

  final List<ModelFile> files;
  final List<VoiceOption> voices;
  final int numThreads;
  final int numSteps;
  final int sampleRate;

  /// True for packs the app needs to read a play. Rehearsal needs an optional
  /// pack as well, which is why it is a separate download.
  final bool required;

  bool supportsLanguage(String code) =>
      languages.contains(code.toLowerCase().split('-').first);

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
    'numThreads': numThreads,
    'numSteps': numSteps,
    'sampleRate': sampleRate,
    'required': required,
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
    voices: ((json['voices'] as List<Object?>?) ?? const [])
        .map((v) => VoiceOption.fromJson(v! as Map<String, Object?>))
        .toList(),
    numThreads: (json['numThreads'] as int?) ?? 2,
    numSteps: (json['numSteps'] as int?) ?? 8,
    sampleRate: (json['sampleRate'] as int?) ?? 16000,
    required: (json['required'] as bool?) ?? true,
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

  int get totalBytes => packs.fold(0, (sum, pack) => sum + pack.bytes);

  /// Only the packs needed to open and read a play.
  int get requiredBytes => packs
      .where((pack) => pack.required)
      .fold(0, (sum, pack) => sum + pack.bytes);

  List<ModelPack> get requiredPacks =>
      packs.where((pack) => pack.required).toList(growable: false);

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

/// "2 min 10 s" / "45 s" — used by the download ring and its detail sheet.
String formatEta(Duration? eta) {
  if (eta == null || eta.isNegative || eta.inSeconds <= 0) return '—';
  if (eta.inHours > 0) {
    final minutes = eta.inMinutes % 60;
    return '${eta.inHours} h ${minutes.toString().padLeft(2, '0')} min';
  }
  if (eta.inMinutes > 0) {
    final seconds = eta.inSeconds % 60;
    return '${eta.inMinutes} min ${seconds.toString().padLeft(2, '0')} s';
  }
  return '${eta.inSeconds} s';
}
