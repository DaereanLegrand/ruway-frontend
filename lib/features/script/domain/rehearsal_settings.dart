import 'package:flutter/foundation.dart';

/// What the script shows while it plays.
///
/// Every mode the user asked for is one combination of these two axes, so the
/// app has no "screen per mode": it has a script, a voice, and a cog.
enum TextVisibility {
  /// Every line's text is readable.
  all,

  /// Every line except the selected character's is readable — memorisation.
  exceptMine,

  /// No line text at all; only who speaks (and stage directions, if enabled).
  none,
}

/// What the app does when the line is the actor's.
enum MyTurn {
  /// Speak my line too (a plain listen-through).
  spoken,

  /// Stop and wait for me, with no microphone: a silent cue.
  hold,

  /// Open the microphone, listen, score, then advance.
  listen,
}

@immutable
class RehearsalSettings {
  const RehearsalSettings({
    this.text = TextVisibility.all,
    this.showSpeakers = true,
    this.showDirections = true,
    this.myTurn = MyTurn.hold,
    this.speed,
  });

  /// Which lines show their text.
  final TextVisibility text;

  /// Show the character names. Off means text-only, with no attribution.
  final bool showSpeakers;

  /// Show / read the stage directions.
  final bool showDirections;

  /// What happens on my lines: spoken, held, or listened to.
  final MyTurn myTurn;

  /// Listen to the microphone on my lines (derived).
  bool get recognizeMine => myTurn == MyTurn.listen;

  /// Cog-level speed override. Null means "use the speed the script asks for",
  /// which is what most plays want; a message can still override either.
  final double? speed;

  /// Whether [lineId]'s text may be rendered.
  bool revealsTextOf({required String lineId, required String? myRoleId}) {
    return switch (text) {
      TextVisibility.all => true,
      TextVisibility.exceptMine => myRoleId == null || lineId != myRoleId,
      TextVisibility.none => false,
    };
  }

  RehearsalSettings copyWith({
    TextVisibility? text,
    bool? showSpeakers,
    bool? showDirections,
    MyTurn? myTurn,
    double? speed,
    bool clearSpeed = false,
  }) {
    return RehearsalSettings(
      text: text ?? this.text,
      showSpeakers: showSpeakers ?? this.showSpeakers,
      showDirections: showDirections ?? this.showDirections,
      myTurn: myTurn ?? this.myTurn,
      speed: clearSpeed ? null : (speed ?? this.speed),
    );
  }

  Map<String, Object?> toJson() => {
    'text': text.name,
    'showSpeakers': showSpeakers,
    'showDirections': showDirections,
    'myTurn': myTurn.name,
    'speed': speed,
  };

  factory RehearsalSettings.fromJson(Map<String, Object?> json) {
    return RehearsalSettings(
      text: TextVisibility.values.firstWhere(
        (v) => v.name == json['text'],
        orElse: () => TextVisibility.all,
      ),
      showSpeakers: json['showSpeakers'] as bool? ?? true,
      showDirections: json['showDirections'] as bool? ?? true,
      myTurn: MyTurn.values.firstWhere(
        (v) =>
            v.name == json['myTurn'] ||
            // Back-compat with the pre-`myTurn` boolean.
            (v == MyTurn.listen && json['recognizeMine'] == true),
        orElse: () => MyTurn.hold,
      ),
      speed: (json['speed'] as num?)?.toDouble(),
    );
  }

  /// Every preset is a point on the SAME axes; none is a separate mode.
  static const List<RehearsalPreset> presets = [
    RehearsalPreset(
      title: 'Leer',
      description:
          'El app lee todo, incluidas tus líneas. Puedes sentarte y escuchar.',
      settings: RehearsalSettings(myTurn: MyTurn.spoken),
    ),
    RehearsalPreset(
      title: 'Tu turno',
      description: 'El app lee lo de los demás y se calla en tus líneas.',
      settings: RehearsalSettings(myTurn: MyTurn.hold),
    ),
    RehearsalPreset(
      title: 'Memorizar',
      description:
          'Lo de los demás se lee; el texto de tus líneas queda oculto.',
      settings: RehearsalSettings(
        text: TextVisibility.exceptMine,
        myTurn: MyTurn.hold,
      ),
    ),
    RehearsalPreset(
      title: 'Con micrófono',
      description:
          'Dices tus líneas, se transcriben y se comparan con el guion.',
      settings: RehearsalSettings(myTurn: MyTurn.listen),
    ),
  ];
}

/// A named preset for the cog sheet, so a mode is one tap.
class RehearsalPreset {
  const RehearsalPreset({
    required this.title,
    required this.description,
    required this.settings,
  });

  final String title;
  final String description;
  final RehearsalSettings settings;

  static const List<RehearsalPreset> all = RehearsalSettings.presets;
}
