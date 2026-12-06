import 'dart:convert';

import 'script_model.dart';

/// Parses the rehearsal-script format used by Ruway.
///
/// Expected shape (whitespace and blank lines are free-form):
///
/// ```
/// MUCHO RUIDO Y POCAS NUECES
///
/// ACTO I
///
/// ESCENA 1. EL REGRESO A MESINA
///
/// Personajes: Leonata, Hero, Beatriz, Don Pedro, Claudio, Benedicto y Don Juan.
///
/// Jardines de la residencia de LEONATA...
///
/// 1. LEONATA: Hoy es un día de alegría para Mesina...
/// ```
///
/// Rules, in the order they are applied to each paragraph:
/// 1. `ACTO <roman|arabic> [title]` opens an act.
/// 2. `ESCENA <roman|arabic>[.:] [title]` opens a scene.
///    Both headers may appear any number of times; the parser builds every act
///    and every scene it finds, so one play can hold many scripts.
/// 3. `Personajes: …` / `Reparto: …` declares the cast.
/// 4. `[N.] NAME: text` is a spoken line. NAME must be upper-case, or a name
///    already present in the cast (case-insensitive).
/// 5. `Velocidad: 0.9` / `Ritmo: 0.9` sets the play's reading speed, which
///    every line inherits (a single message may override it later).
/// 6. Everything else is a stage direction.
///
/// A paragraph's first physical line is classified by the rules above; any
/// further physical lines in the same paragraph are appended to that block, so
/// a speech that wraps across lines stays one speech.
class ScriptParser {
  const ScriptParser();

  /// Parses [source] into a [Play]. Never throws on odd input: unknown
  /// paragraphs become directions, and a missing cast list is derived from the
  /// speakers found.
  Play parse(
    String source, {
    required String playId,
    String? sourceName,
    DateTime? createdAt,
  }) {
    final paragraphs = _paragraphs(source);

    final cast = <String, Character>{};
    final castOrder = <String>[];
    final castAudit = <String, String>{};
    final acts = <Act>[];
    var title = '';
    var titleSeen = false;
    var titleEmitted = false;
    var playSpeed = 1.0;

    var actNumber = 0;
    var actTitle = '';
    var sceneNumber = 0;
    var sceneTitle = '';
    var blocks = <ScriptBlock>[];
    final scenes = <Scene>[];
    String? lastBlockId;
    var lineOrdinal = 0;

    // ── Pre-scan: title + cast, so line speakers can match either rule. ──
    // The cast list may sit above or below the ACTO/ESCENA headers, so this
    // pass reads every paragraph; only title detection stops at the first act.
    for (final paragraph in paragraphs) {
      final text = paragraph.text;
      if (paragraph.isBlank) continue;
      final beforeFirstAct = !titleSeen;
      final isAct = _actPattern.firstMatch(text) != null;
      final isScene = _scenePattern.firstMatch(text) != null;
      if (!titleSeen && isAct) {
        // No title paragraph at all — the act heading is the first content.
        titleSeen = true;
      }
      final speedMatch = _speedPattern.firstMatch(text.trim());
      if (speedMatch != null) {
        playSpeed =
            double.tryParse(speedMatch.group(1)!.replaceAll(',', '.')) ??
            playSpeed;
        continue;
      }
      final castNames = _castNames(text);
      if (castNames != null) {
        for (final name in castNames) {
          final id = normalizeName(name);
          if (id.isEmpty || cast.containsKey(id)) continue;
          cast[id] = Character(id: id, name: name);
          castOrder.add(id);
        }
        castAudit['castLine'] = text;
        continue;
      }
      if (beforeFirstAct &&
          !isAct &&
          !isScene &&
          !titleSeen &&
          _isTitle(text)) {
        title = text.trim();
        titleSeen = true;
      }
    }

    void flushScene() {
      if (blocks.isEmpty) return;
      sceneNumber = sceneNumber == 0 ? 1 : sceneNumber;
      scenes.add(
        Scene(
          id:
              'a$actNumber'
              's$sceneNumber',
          number: sceneNumber,
          title: sceneTitle,
          blocks: List.unmodifiable(blocks),
        ),
      );
      blocks = <ScriptBlock>[];
    }

    void flushAct() {
      flushScene();
      if (scenes.isEmpty) return;
      actNumber = actNumber == 0 ? 1 : actNumber;
      acts.add(
        Act(
          id: 'a$actNumber',
          number: actNumber,
          title: actTitle,
          scenes: List.unmodifiable(scenes),
        ),
      );
      scenes.clear();
    }

    for (final paragraph in paragraphs) {
      if (paragraph.isBlank) continue;
      final text = paragraph.text;
      final lines = paragraph.lines;

      final actMatch = _actPattern.firstMatch(text);
      if (actMatch != null) {
        flushAct();
        actNumber = parseNumeral(actMatch.group(1)!) ?? actNumber + 1;
        actTitle = _cleanTitle(actMatch.group(2) ?? '');
        sceneNumber = 0;
        sceneTitle = '';
        lastBlockId = null;
        continue;
      }

      final sceneMatch = _scenePattern.firstMatch(text);
      if (sceneMatch != null) {
        // A scene without an explicit ACTO belongs to Act I: a fragment that
        // starts at "ESCENA 8" must still keep its lines instead of being
        // dropped as front matter.
        if (actNumber == 0) actNumber = 1;
        flushScene();
        sceneNumber = parseNumeral(sceneMatch.group(1)!) ?? sceneNumber + 1;
        sceneTitle = _cleanTitle(sceneMatch.group(2) ?? '');
        lastBlockId = null;
        continue;
      }

      final speedMatch = _speedPattern.firstMatch(text.trim());
      if (speedMatch != null) continue;

      if (_castNames(text) != null) continue;

      if (!titleEmitted && text == title) {
        titleEmitted = true;
        continue;
      }

      if (actNumber == 0) {
        // Front matter (title, speed, epigraphs) belongs to no act; only the
        // act header creates one, so a preamble never becomes a phantom ACTO I.
        continue;
      }
      if (blocks.isEmpty) {
        // A direction before the first ESCENA still belongs somewhere.
        sceneNumber = sceneNumber == 0 ? 1 : sceneNumber;
      }

      final lineMatch = _linePattern.firstMatch(lines.first);
      if (lineMatch != null) {
        final rawSpeaker = lineMatch.group(2)!.trim();
        final speakerId = _resolveSpeaker(rawSpeaker, cast);
        if (speakerId != null) {
          lineOrdinal++;
          final body = StringBuffer(lineMatch.group(3)!.trim());
          for (final extra in lines.skip(1)) {
            final trimmed = extra.trim();
            if (trimmed.isEmpty) continue;
            if (_linePattern.firstMatch(trimmed) != null) break;
            body.write(body.isEmpty ? trimmed : ' $trimmed');
          }
          final id =
              'a${actNumber == 0 ? 1 : actNumber}'
              's${sceneNumber == 0 ? 1 : sceneNumber}'
              'b$lineOrdinal';
          blocks.add(
            ScriptLine(
              id: id,
              speakerId: speakerId,
              text: body.toString(),
              number: int.tryParse(lineMatch.group(1) ?? ''),
            ),
          );
          lastBlockId = id;
          continue;
        }
      }

      // Continuation of the previous block when the paragraph has no prefix.
      if (lastBlockId != null && _looksLikeContinuation(lines.first)) {
        blocks = _appendToBlock(blocks, lastBlockId, text.trim());
        continue;
      }

      lineOrdinal++;
      final id =
          'a${actNumber == 0 ? 1 : actNumber}'
          's${sceneNumber == 0 ? 1 : sceneNumber}'
          'b$lineOrdinal';
      blocks.add(StageDirection(id: id, text: text.trim()));
      lastBlockId = id;
    }

    flushAct();

    // Derive a cast from the speakers if the script had no cast line.
    final derived = <String, Character>{...cast};
    final derivedOrder = <String>[...castOrder];
    for (final act in acts) {
      for (final line in act.lines) {
        if (derived.containsKey(line.speakerId)) continue;
        derived[line.speakerId] = Character(
          id: line.speakerId,
          name: titleCaseName(line.speakerId),
        );
        derivedOrder.add(line.speakerId);
      }
    }

    if (acts.isEmpty) {
      return Play(
        id: playId,
        title: title.isEmpty ? 'Sin título' : title,
        cast: const [],
        acts: const [],
        sourceName: sourceName,
        createdAt: createdAt,
        speed: playSpeed,
      );
    }

    return Play(
      id: playId,
      title: title.isEmpty ? 'Sin título' : title,
      cast: [
        for (final id in derivedOrder) derived[id]!,
        // The narrator speaks the stage directions; always available.
        const Character(id: 'narrator', name: 'Narración', isNarrator: true),
      ],
      acts: acts,
      sourceName: sourceName,
      createdAt: createdAt,
      speed: playSpeed,
    );
  }

  // ── Patterns ───────────────────────────────────────────────────────────

  static final RegExp _actPattern = RegExp(
    r'^ACTO\s+([IVXLCDM]+|\d+)\b\s*[.:\-–—]?\s*(.*)$',
    caseSensitive: false,
  );

  static final RegExp _scenePattern = RegExp(
    r'^ESCENA\s+([IVXLCDM]+|\d+)\b\s*[.:\-–—]?\s*(.*)$',
    caseSensitive: false,
  );

  static final RegExp _speedPattern = RegExp(
    r'^(?:VELOCIDAD|RITMO|SPEED)\s*[.:]\s*([0-9]+(?:[.,][0-9]+)?)\s*[xX×]?\s*$',
    caseSensitive: false,
  );

  static final RegExp _castPattern = RegExp(
    r'^(?:PERSONAJES|REPARTO|ELENCO|CHARACTERS)\s*[.:]\s*(.*)$',
    caseSensitive: false,
  );

  static final RegExp _linePattern = RegExp(
    r'^(?:(\d+)\s*[.)\-–—]\s*)?([^\s:][^:]{0,60}?)\s*:\s*(.*)$',
  );

  /// Speaker tokens are upper-case names; this is the strict half of the rule.
  static final RegExp _upperName = RegExp(
    r"^[A-ZÁÉÍÓÚÀÈÌÒÙÂÊÎÔÛÄËÏÖÜÑÇ][A-ZÁÉÍÓÚÀÈÌÒÙÂÊÎÔÛÄËÏÖÜÑÇ\s.'\-–]*$",
  );

  /// A paragraph continues a wrapped speech only when it reads like the tail
  /// of one: it starts mid-sentence (lowercase or an opening punctuation).
  /// A new sentence that begins with a capital letter is its own block — which
  /// is exactly how stage directions are written.
  static bool _looksLikeContinuation(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return false;
    final first = String.fromCharCode(trimmed.runes.first);
    if ('¿¡«"‘“(['.contains(first)) return true;
    if (RegExp(r'[a-záéíóúüñç]').hasMatch(first)) return true;
    return false;
  }

  static List<ScriptBlock> _appendToBlock(
    List<ScriptBlock> blocks,
    String id,
    String extra,
  ) {
    return [
      for (final block in blocks)
        if (block is ScriptLine && block.id == id)
          ScriptLine(
            id: block.id,
            speakerId: block.speakerId,
            text: '${block.text} $extra',
            number: block.number,
          )
        else if (block is StageDirection && block.id == id)
          StageDirection(id: block.id, text: '${block.text} $extra')
        else
          block,
    ];
  }

  static List<String>? _castNames(String text) {
    final match = _castPattern.firstMatch(text.trim());
    if (match == null) return null;
    var body = match.group(1)!.trim();
    if (body.endsWith('.')) body = body.substring(0, body.length - 1);
    if (body.isEmpty) return const [];
    final parts = <String>[];
    for (final chunk in body.split(',')) {
      final trimmed = chunk.trim();
      if (trimmed.isEmpty) continue;
      // "…, Claudio, Benedicto y Don Juan" — split the final "y"/"e".
      final last = RegExp(
        r'\s+(?:y|e)\s+',
        caseSensitive: false,
      ).allMatches(trimmed).lastOrNull;
      if (last != null) {
        final head = trimmed.substring(0, last.start).trim();
        final tail = trimmed.substring(last.end).trim();
        if (head.isNotEmpty) parts.add(head);
        if (tail.isNotEmpty) parts.add(tail);
      } else {
        parts.add(trimmed);
      }
    }
    return parts;
  }

  /// Whether [source] contains an explicit ACTO/ESCENA header. A fragment with
  /// neither is merged into whatever act/scene the caller names.
  static bool hasStructure(String source) {
    for (final paragraph in _paragraphs(source)) {
      if (paragraph.isBlank) continue;
      final text = paragraph.text;
      if (_actPattern.firstMatch(text) != null) return true;
      if (_scenePattern.firstMatch(text) != null) return true;
    }
    return false;
  }

  /// Extracts the act and scene numbers a fragment declares, when it has both.
  static ({int? act, int? scene, String title}) structureOf(String source) {
    int? act;
    int? scene;
    var title = '';
    for (final paragraph in _paragraphs(source)) {
      if (paragraph.isBlank) continue;
      // Only the header's own physical line counts, so a title is never
      // polluted by the paragraph that follows it when they share a block.
      final text = paragraph.lines.isNotEmpty
          ? paragraph.lines.first.trim()
          : paragraph.text;
      final actMatch = _actPattern.firstMatch(text);
      if (actMatch != null) {
        act = parseNumeral(actMatch.group(1)!);
        continue;
      }
      final sceneMatch = _scenePattern.firstMatch(text);
      if (sceneMatch != null) {
        scene = parseNumeral(sceneMatch.group(1)!);
        title = _cleanTitle(sceneMatch.group(2) ?? '');
        continue;
      }
    }
    return (act: act, scene: scene, title: title);
  }

  /// The one sample script the app offers, for copying to the clipboard.
  static const String sampleFragment =
      'ACTO I\n\n'
      'ESCENA 1. LA PUERTA ABIERTA\n\n'
      'OSCURO.\n\n'
      'ANA: ¿Has oído eso?\n\n'
      'LUIS: Solo el viento contra la puerta.\n\n'
      'ANA: El viento no llama dos veces.\n\n'
      'LUIS: Entonces deja que entre y pregúntale.\n\n'
      '(La puerta se abre sola.)\n';

  static bool _isTitle(String text) {
    final trimmed = text.trim();
    if (trimmed.length < 3) return false;
    if (trimmed.contains(':')) return false;
    if (trimmed.endsWith('.')) return false;
    final letters = trimmed.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]'), '');
    if (letters.isEmpty) return false;
    return letters == letters.toUpperCase();
  }

  static String _cleanTitle(String raw) {
    var value = raw.trim();
    while (value.endsWith('.') || value.endsWith(':')) {
      value = value.substring(0, value.length - 1).trimRight();
    }
    return value;
  }

  /// Returns the matching cast id, or null when [raw] is not a known name.
  static String? _resolveSpeaker(String raw, Map<String, Character> cast) {
    final id = normalizeName(raw);
    if (id.isEmpty) return null;
    if (cast.containsKey(id)) return id;
    if (id == 'narrator' || id == 'narrador' || id == 'narración') {
      return 'narrator';
    }
    // Unknown name: accept only if it is written as an upper-case name, so a
    // stray prose line with a colon ("Nota: ...") is not read as a speaker.
    final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_upperName.hasMatch(collapsed)) return id;
    return null;
  }

  /// Accent-folds and lowercases a name into its stable id.
  static String normalizeName(String raw) {
    const map = {
      'á': 'a',
      'à': 'a',
      'ä': 'a',
      'â': 'a',
      'ã': 'a',
      'é': 'e',
      'è': 'e',
      'ë': 'e',
      'ê': 'e',
      'í': 'i',
      'ì': 'i',
      'ï': 'i',
      'î': 'i',
      'ó': 'o',
      'ò': 'o',
      'ö': 'o',
      'ô': 'o',
      'õ': 'o',
      'ú': 'u',
      'ù': 'u',
      'ü': 'u',
      'û': 'u',
      'ñ': 'n',
      'ç': 'c',
    };
    final buffer = StringBuffer();
    for (final rune in raw.toLowerCase().runes) {
      final char = String.fromCharCode(rune);
      final folded = map[char] ?? char;
      if (RegExp(r'[a-z0-9]').hasMatch(folded)) {
        buffer.write(folded);
      } else if (folded == ' ' ||
          folded == '-' ||
          folded == "'" ||
          folded == '’') {
        buffer.write('_');
      }
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
  }

  /// "don_pedro" -> "Don Pedro"; used when a script has no cast list.
  static String titleCaseName(String id) {
    final words = id.split('_').where((w) => w.isNotEmpty);
    if (words.isEmpty) return id;
    return words.map((w) => '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
  }

  /// Roman or arabic numeral to int, or null when unparseable.
  static int? parseNumeral(String raw) {
    final trimmed = raw.trim().toUpperCase();
    final arabic = int.tryParse(trimmed);
    if (arabic != null) return arabic;
    const values = {
      'I': 1,
      'V': 5,
      'X': 10,
      'L': 50,
      'C': 100,
      'D': 500,
      'M': 1000,
    };
    var total = 0;
    var previous = 0;
    for (var i = trimmed.length - 1; i >= 0; i--) {
      final value = values[trimmed[i]];
      if (value == null) return null;
      if (value < previous) {
        total -= value;
      } else {
        total += value;
        previous = value;
      }
    }
    return total == 0 ? null : total;
  }

  // ── Line handling ──────────────────────────────────────────────────────

  /// Splits [source] into paragraphs, preserving the physical lines of each so
  /// a wrapped speech can be re-joined.
  static List<_Paragraph> _paragraphs(String source) {
    final normalized = source
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        // Non-breaking spaces and soft hyphens sneak in from PDFs.
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u00AD', '');
    final result = <_Paragraph>[];
    final buffer = <String>[];
    void flush() {
      if (buffer.isEmpty) return;
      final lines = List<String>.from(buffer);
      buffer.clear();
      final text = lines.join(' ').replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (text.isEmpty) {
        result.add(const _Paragraph(blank: true));
      } else {
        result.add(_Paragraph(text: text, lines: lines));
      }
    }

    for (final line in normalized.split('\n')) {
      if (line.trim().isEmpty) {
        flush();
      } else {
        // A new `NOMBRE:` line starts its own paragraph even without a blank
        // line before it, so scripts typed one line after another (the in-app
        // editor's default) keep every speech instead of collapsing into the
        // first. Continuation lines of a wrapped speech have no such prefix.
        if (buffer.isNotEmpty && _startsSpeakerLine(line.trim())) {
          flush();
        }
        buffer.add(line.trim());
      }
    }
    flush();
    return result;
  }

  /// True when [line] begins a `NAME:` speaker line (optionally `N. NAME:`).
  static bool _startsSpeakerLine(String line) {
    final match = _linePattern.firstMatch(line);
    if (match == null) return false;
    final rawSpeaker = (match.group(2) ?? '').trim();
    if (rawSpeaker.isEmpty) return false;
    // Only split when it reads as a speaker (a known cast member or an
    // upper-case name), so prose with a colon ("Nota: ...") is left intact.
    if (rawSpeaker == rawSpeaker.toUpperCase() ||
        _upperName.hasMatch(rawSpeaker)) {
      return true;
    }
    // Lower-case but a multi-word proper speaker already seen is handled below
    // by the main loop; here we conservatively only split on upper-case names.
    return false;
  }
}

class _Paragraph {
  const _Paragraph({this.text = '', this.lines = const [], this.blank = false});

  final String text;
  final List<String> lines;
  final bool blank;

  bool get isBlank => blank;
}

/// Pretty-prints a parsed play (used by the benchmark and debug screens).
String describePlay(Play play) {
  final out = StringBuffer()
    ..writeln(
      '${play.title} (${play.lineCount} líneas, ${play.cast.length} personajes)',
    )
    ..writeln('Reparto: ${play.cast.map((c) => c.name).join(', ')}');
  for (final act in play.acts) {
    out.writeln(
      'ACTO ${act.number}${act.title.isEmpty ? '' : ' — ${act.title}'}',
    );
    for (final scene in act.scenes) {
      out.writeln(
        '  ESCENA ${scene.number}${scene.title.isEmpty ? '' : '. ${scene.title}'}',
      );
      for (final block in scene.blocks) {
        switch (block) {
          case ScriptLine(:final speakerId, :final text, :final number):
            out.writeln('    ${number ?? '-'}. $speakerId: $text');
          case StageDirection(:final text):
            out.writeln('    [$text]');
          case ScriptHeader(:final label, :final title):
            out.writeln('    == $label $title');
        }
      }
    }
  }
  return out.toString();
}

/// Round-trips a play through JSON; a cheap invariant the repository relies on.
String playToJson(Play play) => jsonEncode(play.toJson());
