/// Heuristic language detection for an imported script.
///
/// Ruway ships Spanish and English voices; anything else must be named to the
/// user instead of being read by a Spanish voice that mangles it.
library;

/// A language decision with the evidence that produced it.
class ScriptLanguage {
  const ScriptLanguage({
    required this.code,
    required this.confidence,
    required this.supported,
    this.reason,
  });

  /// ISO-639-1 code we believe the script is written in.
  final String code;

  /// 0…1; below ~0.4 the guess is weak.
  final double confidence;

  /// True when an installed voice can read it.
  final bool supported;

  /// Human explanation when unsupported.
  final String? reason;
}

abstract final class LanguageDetector {
  /// Spanish and English function words, weighted by how distinctive they are.
  static const Map<String, Map<String, int>> _markers = {
    'es': {
      'el': 3,
      'la': 3,
      'los': 3,
      'las': 3,
      'de': 3,
      'que': 3,
      'y': 3,
      'en': 2,
      'un': 2,
      'una': 2,
      'es': 2,
      'por': 2,
      'para': 2,
      'con': 2,
      'no': 2,
      'se': 2,
      'su': 2,
      'más': 2,
      'pero': 2,
      'como': 2,
      'este': 2,
      'esta': 2,
      'todo': 2,
      'muy': 2,
      'ya': 2,
      'hay': 2,
      'ser': 2,
      'tiene': 2,
      '¿': 4,
      '¡': 4,
      'ñ': 4,
      'á': 2,
      'é': 2,
      'í': 2,
      'ó': 2,
      'ú': 2,
      'usted': 3,
      'señor': 3,
      'señora': 3,
    },
    'en': {
      'the': 3,
      'and': 3,
      'of': 3,
      'to': 3,
      'is': 3,
      'you': 3,
      'it': 2,
      'that': 2,
      'in': 2,
      'for': 2,
      'with': 2,
      'not': 2,
      'this': 2,
      'have': 2,
      'are': 2,
      'was': 2,
      'but': 2,
      'they': 2,
      'what': 2,
      'will': 2,
      'i': 1,
      'a': 1,
      'my': 2,
      'your': 2,
    },
    'fr': {
      'le': 3,
      'la': 2,
      'les': 3,
      'des': 3,
      'et': 3,
      'est': 3,
      'que': 3,
      'un': 2,
      'une': 3,
      'pour': 3,
      'avec': 3,
      'pas': 2,
      'vous': 3,
      'je': 2,
      'ce': 2,
      'sur': 2,
      'dans': 2,
      'qui': 2,
      'au': 2,
      'aux': 3,
      'du': 3,
    },
    'de': {
      'der': 3,
      'die': 3,
      'das': 3,
      'und': 3,
      'ist': 3,
      'nicht': 3,
      'ich': 3,
      'sie': 2,
      'mit': 3,
      'für': 3,
      'auf': 2,
      'ein': 2,
      'eine': 3,
      'zu': 2,
      'den': 2,
      'dem': 3,
      'des': 2,
      'auch': 3,
      'wir': 2,
    },
    'it': {
      'il': 3,
      'la': 2,
      'gli': 3,
      'di': 3,
      'che': 3,
      'e': 2,
      'non': 2,
      'per': 3,
      'con': 2,
      'una': 2,
      'sono': 3,
      'del': 3,
      'della': 3,
      'mi': 2,
    },
    'pt': {
      'o': 1,
      'os': 3,
      'as': 2,
      'de': 2,
      'que': 3,
      'e': 2,
      'não': 3,
      'uma': 3,
      'para': 2,
      'com': 2,
      'você': 3,
      'muito': 3,
      'isso': 3,
    },
  };

  /// Detects the dominant language of [text].
  ///
  /// Returns the best-scoring code. When nothing scores, Spanish is assumed
  /// (the app's primary audience) but confidence is 0 and [supported] is
  /// derived from the shipped voice languages.
  static ScriptLanguage detect(
    String text, {
    Set<String> voices = const {'es', 'en'},
  }) {
    final lower = text.toLowerCase();
    // Only the speech body matters; headers and ornament are short.
    final words = lower
        .replaceAll(RegExp(r'[.,;:!?()\[\]{}«»"“”…—–-]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) {
      return const ScriptLanguage(code: 'es', confidence: 0, supported: true);
    }
    final scores = <String, int>{};
    for (final entry in _markers.entries) {
      var score = 0;
      for (final word in words) {
        final weight = entry.value[word];
        if (weight != null) score += weight;
      }
      // Accent/shape markers that survive tokenisation.
      if (entry.key == 'es') {
        if (lower.contains('¿')) score += 6;
        if (lower.contains('¡')) score += 6;
        if (lower.contains('ñ')) score += 5;
      }
      scores[entry.key] = score;
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.first;
    final total = scores.values.fold(0, (sum, v) => sum + v);
    final confidence = total == 0 ? 0.0 : best.value / total;

    if (best.value == 0) {
      return ScriptLanguage(
        code: 'es',
        confidence: 0,
        supported: voices.contains('es'),
      );
    }

    final supported = voices.contains(best.key);
    return ScriptLanguage(
      code: best.key,
      confidence: confidence,
      supported: supported,
      reason: supported
          ? null
          : 'Este guion parece estar en ${_name(best.key)}. Solo hay voces en español e inglés.',
    );
  }

  static String _name(String code) => switch (code) {
    'es' => 'español',
    'en' => 'inglés',
    'fr' => 'francés',
    'de' => 'alemán',
    'it' => 'italiano',
    'pt' => 'portugués',
    _ => code,
  };
}
