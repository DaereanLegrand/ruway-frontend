import '../script/domain/script_model.dart';

/// Flattens a play into the sequence the player reads: every block, in order,
/// carrying its act and scene labels so the UI can render a change.
class ScriptCue {
  const ScriptCue({
    required this.actNumber,
    required this.actTitle,
    required this.sceneNumber,
    required this.sceneTitle,
    required this.block,
    this.isFirstOfScene = false,
    this.isFirstOfAct = false,
  });

  final int actNumber;
  final String actTitle;
  final int sceneNumber;
  final String sceneTitle;
  final ScriptBlock block;
  final bool isFirstOfScene;
  final bool isFirstOfAct;

  String? get speakerId => switch (block) {
    ScriptLine(:final speakerId) => speakerId,
    StageDirection() => 'narrator',
    ScriptHeader() => null,
  };

  String get text => switch (block) {
    ScriptLine(:final text) => text,
    StageDirection(:final text) => text,
    ScriptHeader(:final label, :final title) =>
      title.isEmpty ? label : '$label · $title',
  };
}

/// Stable id for a cue, used for cache keys and bubble keys.
String cueIdOf(ScriptCue cue) => cue.block.toJson()['id'] as String;

List<ScriptCue> flattenPlay(Play play) {
  final cues = <ScriptCue>[];
  for (final act in play.acts) {
    final actLabel = 'ACTO ${_roman(act.number)}';
    cues.add(
      ScriptCue(
        actNumber: act.number,
        actTitle: act.title,
        sceneNumber: 0,
        sceneTitle: '',
        block: ScriptHeader(
          id: 'a${act.number}-header',
          kind: 'act',
          label: actLabel,
          title: act.title,
          actNumber: act.number,
        ),
        isFirstOfAct: true,
      ),
    );
    for (var s = 0; s < act.scenes.length; s++) {
      final scene = act.scenes[s];
      cues.add(
        ScriptCue(
          actNumber: act.number,
          actTitle: act.title,
          sceneNumber: scene.number,
          sceneTitle: scene.title,
          block: ScriptHeader(
            id: 'a${act.number}s${scene.number}-header',
            kind: 'scene',
            label: 'ESCENA ${scene.number}',
            title: scene.title,
            actNumber: act.number,
            sceneNumber: scene.number,
          ),
          isFirstOfScene: true,
        ),
      );
      for (final block in scene.blocks) {
        cues.add(
          ScriptCue(
            actNumber: act.number,
            actTitle: act.title,
            sceneNumber: scene.number,
            sceneTitle: scene.title,
            block: block,
          ),
        );
      }
    }
  }
  return cues;
}

/// 1 -> "I" ... 12 -> "XII". Act labels read as roman numerals.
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
