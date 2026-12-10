/// A parsed play: acts of scenes of blocks.
///
/// The model is deliberately flat-ish: a [Play] owns its acts, an act owns its
/// scenes, and a scene owns an ordered list of [ScriptBlock]s. A block is
/// either a spoken [ScriptLine] or a [StageDirection]. Ids are stable within a
/// parse so a voice map can key on them.
library;

/// One character in the cast.
class Character {
  const Character({
    required this.id,
    required this.name,
    this.voiceId,
    this.isNarrator = false,
    this.gender,
  });

  /// Lowercase, accent-folded key derived from the script ("beatriz").
  final String id;

  /// Name as written in the cast list ("Beatriz"), for display.
  final String name;

  /// Chosen voice id from the model manifest; null until cast.
  final String? voiceId;

  /// True when this is the narrator (stage directions) rather than a player.
  final bool isNarrator;

  /// "f" or "m"; null means "not chosen yet". Stored so a male character stops
  /// defaulting to a female timbre on every fresh assignment.
  final String? gender;

  Character copyWith({
    String? name,
    String? voiceId,
    bool? isNarrator,
    String? gender,
  }) {
    return Character(
      id: id,
      name: name ?? this.name,
      voiceId: voiceId ?? this.voiceId,
      isNarrator: isNarrator ?? this.isNarrator,
      gender: gender ?? this.gender,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (voiceId != null) 'voiceId': voiceId,
    'isNarrator': isNarrator,
    if (gender != null) 'gender': gender,
  };

  factory Character.fromJson(Map<String, Object?> json) => Character(
    id: json['id']! as String,
    name: json['name']! as String,
    voiceId: json['voiceId'] as String?,
    isNarrator: json['isNarrator'] as bool? ?? false,
    gender: json['gender'] as String?,
  );
}

sealed class ScriptBlock {
  const ScriptBlock();

  Map<String, Object?> toJson();

  static ScriptBlock fromJson(Map<String, Object?> json) {
    return switch (json['type']) {
      'line' => ScriptLine.fromJson(json),
      'direction' => StageDirection.fromJson(json),
      'header' => ScriptHeader.fromJson(json),
      _ => throw FormatException('Unknown block type ${json['type']}'),
    };
  }
}

/// A view-only divider: `ACTO I` or `ESCENA 2 · TITLE`.
///
/// Not part of the parsed script (acts and scenes are structure, not blocks);
/// the chat's cue list synthesises these so the reader sees the same headers a
/// printed script has.
class ScriptHeader extends ScriptBlock {
  const ScriptHeader({
    required this.id,
    required this.kind,
    required this.label,
    required this.title,
    this.actNumber = 0,
    this.sceneNumber = 0,
  });

  final String id;

  /// "act" or "scene".
  final String kind;

  /// "ACTO I" / "ESCENA 2".
  final String label;

  /// The words after the number, possibly empty.
  final String title;

  final int actNumber;
  final int sceneNumber;

  bool get isAct => kind == 'act';

  @override
  Map<String, Object?> toJson() => {
    'type': 'header',
    'id': id,
    'kind': kind,
    'label': label,
    'title': title,
    'actNumber': actNumber,
    'sceneNumber': sceneNumber,
  };

  factory ScriptHeader.fromJson(Map<String, Object?> json) => ScriptHeader(
    id: json['id']! as String,
    kind: json['kind']! as String,
    label: json['label']! as String,
    title: json['title']! as String,
    actNumber: json['actNumber'] as int? ?? 0,
    sceneNumber: json['sceneNumber'] as int? ?? 0,
  );
}

/// A spoken line: `12. CLAUDIO: text`.
class ScriptLine extends ScriptBlock {
  const ScriptLine({
    required this.id,
    required this.speakerId,
    required this.text,
    this.number,
    this.speed,
  });

  /// Unique within the play ("c1:l12").
  final String id;

  /// Matches [Character.id].
  final String speakerId;

  /// The speech, verbatim, without the `N. NAME:` prefix.
  final String text;

  /// The ordinal the script printed, when present.
  final int? number;

  /// Per-message speed override. Null means "use the play's speed".
  final double? speed;

  ScriptLine copyWith({String? text, double? speed, bool clearSpeed = false}) =>
      ScriptLine(
        id: id,
        speakerId: speakerId,
        text: text ?? this.text,
        number: number,
        speed: clearSpeed ? null : (speed ?? this.speed),
      );

  @override
  Map<String, Object?> toJson() => {
    'type': 'line',
    'id': id,
    'speakerId': speakerId,
    'text': text,
    if (number != null) 'number': number,
    if (speed != null) 'speed': speed,
  };

  factory ScriptLine.fromJson(Map<String, Object?> json) => ScriptLine(
    id: json['id']! as String,
    speakerId: json['speakerId']! as String,
    text: json['text']! as String,
    number: json['number'] as int?,
    speed: (json['speed'] as num?)?.toDouble(),
  );
}

/// Anything that is not spoken: `Entran DON PEDRO, CLAUDIO…`, `OSCURO.`,
/// `(silencio)`.
class StageDirection extends ScriptBlock {
  const StageDirection({required this.id, required this.text});

  final String id;
  final String text;

  @override
  Map<String, Object?> toJson() => {
    'type': 'direction',
    'id': id,
    'text': text,
  };

  factory StageDirection.fromJson(Map<String, Object?> json) =>
      StageDirection(id: json['id']! as String, text: json['text']! as String);
}

class Scene {
  const Scene({
    required this.id,
    required this.number,
    required this.title,
    required this.blocks,
  });

  final String id;

  /// 1-based scene number as printed ("ESCENA 1").
  final int number;

  /// The words after the number ("EL REGRESO A MESINA"); empty when absent.
  final String title;

  final List<ScriptBlock> blocks;

  Iterable<ScriptLine> get lines => blocks.whereType<ScriptLine>();

  /// The ids of the characters who actually speak in this scene, in order of
  /// first appearance.
  List<String> get speakerIds {
    final seen = <String>[];
    for (final line in lines) {
      if (!seen.contains(line.speakerId)) seen.add(line.speakerId);
    }
    return seen;
  }

  Scene copyWith({int? number, String? title, List<ScriptBlock>? blocks}) =>
      Scene(
        id: id,
        number: number ?? this.number,
        title: title ?? this.title,
        blocks: blocks ?? this.blocks,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'number': number,
    'title': title,
    'blocks': blocks.map((b) => b.toJson()).toList(),
  };

  factory Scene.fromJson(Map<String, Object?> json) => Scene(
    id: json['id']! as String,
    number: json['number']! as int,
    title: json['title']! as String,
    blocks: (json['blocks']! as List<Object?>)
        .map((b) => ScriptBlock.fromJson(b! as Map<String, Object?>))
        .toList(),
  );
}

class Act {
  const Act({
    required this.id,
    required this.number,
    required this.title,
    required this.scenes,
  });

  final String id;

  /// 1-based act number as printed ("ACTO I" -> 1).
  final int number;

  /// Words after the act number; empty when absent.
  final String title;

  final List<Scene> scenes;

  Iterable<ScriptLine> get lines => scenes.expand((s) => s.lines);

  Act copyWith({int? number, String? title, List<Scene>? scenes}) => Act(
    id: id,
    number: number ?? this.number,
    title: title ?? this.title,
    scenes: scenes ?? this.scenes,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'number': number,
    'title': title,
    'scenes': scenes.map((s) => s.toJson()).toList(),
  };

  factory Act.fromJson(Map<String, Object?> json) => Act(
    id: json['id']! as String,
    number: json['number']! as int,
    title: json['title']! as String,
    scenes: (json['scenes']! as List<Object?>)
        .map((s) => Scene.fromJson(s! as Map<String, Object?>))
        .toList(),
  );
}

class Play {
  const Play({
    required this.id,
    required this.title,
    required this.cast,
    required this.acts,
    this.sourceName,
    this.createdAt,
    this.speed = 1.0,
    this.myRoleId,
    this.settingsJson,
    this.lastCueId,
    this.narratorVoiceId,
  });

  const Play._({
    required this.id,
    required this.title,
    required this.cast,
    required this.acts,
    required this.speed,
    this.sourceName,
    this.createdAt,
    this.myRoleId,
    this.settingsJson,
    this.lastCueId,
    this.narratorVoiceId,
  });

  final String id;
  final String title;
  final List<Character> cast;
  final List<Act> acts;

  /// Original file name, for the library subtitle.
  final String? sourceName;

  final DateTime? createdAt;

  /// The speed the script itself asks for (a `Velocidad: 0.9` header), or 1.0.
  /// Every line inherits it; each message may override it.
  final double speed;

  /// The role this actor chose last time, so a session resumes.
  final String? myRoleId;

  /// The cog settings as JSON (kept untyped here so the domain model does not
  /// depend on the settings class).
  final Map<String, Object?>? settingsJson;

  /// The cue the actor was on, so "resume" lands on the right line.
  final String? lastCueId;

  /// The chosen narrator voice id, or null for the pack default (last voice).
  final String? narratorVoiceId;

  List<ScriptLine> get allLines => [for (final act in acts) ...act.lines];

  int get lineCount => allLines.length;

  int get scenes => acts.fold(0, (sum, act) => sum + act.scenes.length);

  int get directionCount => acts
      .expand((a) => a.scenes)
      .expand((s) => s.blocks)
      .whereType<StageDirection>()
      .length;

  /// The cast that actually speaks, in order of first appearance.
  List<Character> get speakingCast =>
      cast.where((c) => !c.isNarrator).toList(growable: false);

  Character? characterById(String id) {
    for (final c in cast) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Returns a copy with every character's voice replaced from [byCharacterId].
  Play withVoices(Map<String, String> byCharacterId) => copyWith(
    cast: [
      for (final c in cast)
        if (byCharacterId[c.id] != null)
          c.copyWith(voiceId: byCharacterId[c.id])
        else
          c,
    ],
  );

  /// True when every speaking character already has a voice stored. Used to
  /// decide whether to ask for a cast before pre-rendering the script.
  bool get hasCompleteCast => speakingCast.every((c) => c.voiceId != null);

  /// Returns a copy with one character's gender set.
  Play withGender(String characterId, String gender) => copyWith(
    cast: [
      for (final c in cast)
        if (c.id == characterId) c.copyWith(gender: gender) else c,
    ],
  );

  /// Returns a copy with the play's title changed.
  Play withTitle(String newTitle) => copyWith(title: newTitle);

  /// Returns a copy with the narrator's voice set (or reset with null).
  Play withNarratorVoice(String? voiceId) =>
      copyWith(narratorVoiceId: voiceId, clearNarratorVoice: voiceId == null);

  /// Returns a copy with the actor's chosen role set (or cleared when null).
  Play withMyRole(String? characterId) => Play._(
    id: id,
    title: title,
    cast: cast,
    acts: acts,
    sourceName: sourceName,
    createdAt: createdAt,
    speed: speed,
    myRoleId: characterId,
    settingsJson: settingsJson,
    lastCueId: lastCueId,
    narratorVoiceId: narratorVoiceId,
  );

  /// Replaces the scene matching [sceneId] with the result of [edit], then
  /// re-sorts acts and scenes by number. Acts left with no scenes are dropped.
  Play withSceneEdited(
    String sceneId,
    Scene Function(Scene scene) edit,
    Act Function(Act act) editAct,
  ) {
    final nextActs = <Act>[];
    for (final act in acts) {
      var touched = false;
      final scenes = [
        for (final scene in act.scenes)
          if (scene.id == sceneId) (touched = true, edit(scene)).$2 else scene,
      ];
      var nextAct = act;
      if (touched) {
        nextAct = editAct(act.copyWith(scenes: scenes));
        scenes.sort((a, b) => a.number.compareTo(b.number));
        nextAct = nextAct.copyWith(scenes: scenes);
      }
      if (nextAct.scenes.isNotEmpty) nextActs.add(nextAct);
    }
    nextActs.sort((a, b) => a.number.compareTo(b.number));
    return copyWith(acts: nextActs);
  }

  /// Returns a copy with the scene [sceneId] removed and empty acts dropped.
  Play withSceneRemoved(String sceneId) {
    final nextActs = <Act>[];
    for (final act in acts) {
      final scenes = act.scenes.where((s) => s.id != sceneId).toList();
      if (scenes.isNotEmpty) nextActs.add(act.copyWith(scenes: scenes));
    }
    return copyWith(acts: nextActs);
  }

  Play copyWith({
    String? title,
    List<Character>? cast,
    List<Act>? acts,
    double? speed,
    String? myRoleId,
    Map<String, Object?>? settingsJson,
    String? lastCueId,
    String? narratorVoiceId,
    bool clearNarratorVoice = false,
    bool clearResume = false,
  }) {
    return Play._(
      id: id,
      title: title ?? this.title,
      cast: cast ?? this.cast,
      acts: acts ?? this.acts,
      sourceName: sourceName,
      createdAt: createdAt,
      speed: speed ?? this.speed,
      myRoleId: myRoleId ?? this.myRoleId,
      settingsJson: settingsJson ?? this.settingsJson,
      lastCueId: clearResume ? null : (lastCueId ?? this.lastCueId),
      narratorVoiceId: clearNarratorVoice
          ? null
          : (narratorVoiceId ?? this.narratorVoiceId),
    );
  }

  /// Records the rehearsal setup so leaving the screen does not lose it.
  Play withRehearsal({
    required String? myRoleId,
    required Map<String, Object?> settingsJson,
    String? lastCueId,
  }) => copyWith(
    myRoleId: myRoleId,
    settingsJson: settingsJson,
    lastCueId: lastCueId,
  );

  /// Returns a copy with [lineId]'s own speed set (or cleared with null).
  Play withLineSpeed(String lineId, double? speed) {
    return copyWith(
      acts: [
        for (final act in acts)
          act.copyWith(
            scenes: [
              for (final scene in act.scenes)
                scene.copyWith(
                  blocks: [
                    for (final block in scene.blocks)
                      if (block is ScriptLine && block.id == lineId)
                        block.copyWith(speed: speed, clearSpeed: speed == null)
                      else
                        block,
                  ],
                ),
            ],
          ),
      ],
    );
  }

  /// Returns a copy with [lineId]'s spoken text replaced.
  Play withLineText(String lineId, String text) {
    return copyWith(
      acts: [
        for (final act in acts)
          act.copyWith(
            scenes: [
              for (final scene in act.scenes)
                scene.copyWith(
                  blocks: [
                    for (final block in scene.blocks)
                      if (block is ScriptLine && block.id == lineId)
                        block.copyWith(text: text)
                      else
                        block,
                  ],
                ),
            ],
          ),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'version': 1,
    'id': id,
    'title': title,
    'sourceName': sourceName,
    'createdAt': createdAt?.toIso8601String(),
    'speed': speed,
    if (myRoleId != null) 'myRoleId': myRoleId,
    if (settingsJson != null) 'settings': settingsJson,
    if (lastCueId != null) 'lastCueId': lastCueId,
    if (narratorVoiceId != null) 'narratorVoiceId': narratorVoiceId,
    'cast': cast.map((c) => c.toJson()).toList(),
    'acts': acts.map((a) => a.toJson()).toList(),
  };

  factory Play.fromJson(Map<String, Object?> json) => Play(
    id: json['id']! as String,
    title: json['title']! as String,
    sourceName: json['sourceName'] as String?,
    createdAt: json['createdAt'] == null
        ? null
        : DateTime.tryParse(json['createdAt']! as String),
    speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
    myRoleId: json['myRoleId'] as String?,
    settingsJson: json['settings'] as Map<String, Object?>?,
    lastCueId: json['lastCueId'] as String?,
    narratorVoiceId: json['narratorVoiceId'] as String?,
    cast: (json['cast']! as List<Object?>)
        .map((c) => Character.fromJson(c! as Map<String, Object?>))
        .toList(),
    acts: (json['acts']! as List<Object?>)
        .map((a) => Act.fromJson(a! as Map<String, Object?>))
        .toList(),
  );
}
