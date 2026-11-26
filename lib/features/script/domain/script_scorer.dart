/// Word-level comparison between a scripted line and what the microphone heard.
///
/// The rehearsal score is intentionally forgiving about punctuation, spacing
/// and accents, because a recognizer's transcription is not a transcript of
/// the actor's intention. What the actor must get right is the words.
library;

/// One aligned word position.
enum WordVerdict { hit, wrong, missed, extra }

class WordMatch {
  const WordMatch({required this.verdict, this.expected, this.actual});

  final WordVerdict verdict;

  /// The scripted word, when there was one at this position.
  final String? expected;

  /// The recognized word, when the recognizer produced one.
  final String? actual;
}

class RehearsalScore {
  const RehearsalScore({
    required this.accuracy,
    required this.accentInsensitiveAccuracy,
    required this.matches,
    required this.expectedWordCount,
    required this.spokenWordCount,
  });

  /// 1 − (word edit distance / expected words). 0…1.
  final double accuracy;

  /// Same, but with accents and case folded away entirely.
  final double accentInsensitiveAccuracy;

  final List<WordMatch> matches;
  final int expectedWordCount;
  final int spokenWordCount;

  bool get isEmpty => expectedWordCount == 0;

  /// Percentage for display, rounded.
  int get percent => (accuracy * 100).round();

  /// The lines the actor should look at again: scripted words that were
  /// missed or delivered as a different word.
  List<String> get troubleWords => [
    for (final m in matches)
      if (m.verdict == WordVerdict.missed || m.verdict == WordVerdict.wrong)
        ?m.expected,
  ];
}

abstract final class ScriptScorer {
  /// The cue an actor actually needs: the last [words] words of the line, which
  /// is how a prompter feeds a line ("…insoportable.").
  ///
  /// Used by "solo la entrada" mode instead of blanking the text, because a
  /// block of dots tells an actor nothing and reads as a broken screen.
  static String cue(String text, {int words = 4}) {
    final tokens = text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return text;
    if (tokens.length <= words) return tokens.join(' ');
    return '… ${tokens.sublist(tokens.length - words).join(' ')}';
  }

  /// Compares [expected] (the scripted line) with [actual] (ASR output).
  static RehearsalScore score(String expected, String actual) {
    final expectedWords = tokenize(expected);
    final actualWords = tokenize(actual);
    if (expectedWords.isEmpty) {
      return RehearsalScore(
        accuracy: actualWords.isEmpty ? 1 : 0,
        accentInsensitiveAccuracy: actualWords.isEmpty ? 1 : 0,
        matches: [
          for (final word in actualWords)
            WordMatch(verdict: WordVerdict.extra, actual: word),
        ],
        expectedWordCount: 0,
        spokenWordCount: actualWords.length,
      );
    }
    final matches = _align(expectedWords, actualWords);
    final hits = matches.where((m) => m.verdict == WordVerdict.hit).length;
    final accuracy = hits / expectedWords.length;

    final folded = _align(
      expectedWords.map(_foldAll).toList(),
      actualWords.map(_foldAll).toList(),
    );
    final foldedHits = folded.where((m) => m.verdict == WordVerdict.hit).length;

    return RehearsalScore(
      accuracy: accuracy.clamp(0.0, 1.0),
      accentInsensitiveAccuracy: (foldedHits / expectedWords.length).clamp(
        0.0,
        1.0,
      ),
      matches: matches,
      expectedWordCount: expectedWords.length,
      spokenWordCount: actualWords.length,
    );
  }

  /// Lowercase word tokens with punctuation removed. Accents are preserved so
  /// a "sí"/"si" mix-up can be reported separately.
  static List<String> tokenize(String text) {
    final cleaned = text
        .replaceAll(RegExp(r'[«»"“”„¿¡…]'), ' ')
        .replaceAll(RegExp(r'[.,;:!?()\[\]{}—–-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    if (cleaned.isEmpty) return const [];
    return cleaned.split(' ').where((w) => w.isNotEmpty).toList();
  }

  /// Drops diacritics and case, for the forgiving second score.
  static String _foldAll(String word) {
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
    for (final rune in word.toLowerCase().runes) {
      final char = String.fromCharCode(rune);
      buffer.write(map[char] ?? char);
    }
    return buffer.toString();
  }

  /// Levenshtein alignment (insert / delete / substitute = cost 1) that also
  /// returns the operations, via a backtrace over the DP matrix.
  static List<WordMatch> _align(List<String> expected, List<String> actual) {
    final n = expected.length;
    final m = actual.length;
    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = 0; i <= n; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= m; j++) {
      dp[0][j] = j;
    }
    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        final cost = expected[i - 1] == actual[j - 1] ? 0 : 1;
        dp[i][j] = _min3(
          dp[i - 1][j] + 1,
          dp[i][j - 1] + 1,
          dp[i - 1][j - 1] + cost,
        );
      }
    }

    final reversed = <WordMatch>[];
    var i = n;
    var j = m;
    while (i > 0 || j > 0) {
      if (i > 0 &&
          j > 0 &&
          dp[i][j] ==
              dp[i - 1][j - 1] + (expected[i - 1] == actual[j - 1] ? 0 : 1)) {
        final same = expected[i - 1] == actual[j - 1];
        reversed.add(
          WordMatch(
            verdict: same ? WordVerdict.hit : WordVerdict.wrong,
            expected: expected[i - 1],
            actual: actual[j - 1],
          ),
        );
        i--;
        j--;
      } else if (i > 0 && dp[i][j] == dp[i - 1][j] + 1) {
        reversed.add(
          WordMatch(verdict: WordVerdict.missed, expected: expected[i - 1]),
        );
        i--;
      } else {
        reversed.add(
          WordMatch(verdict: WordVerdict.extra, actual: actual[j - 1]),
        );
        j--;
      }
    }
    return reversed.reversed.toList(growable: false);
  }

  static int _min3(int a, int b, int c) {
    var result = a;
    if (b < result) result = b;
    if (c < result) result = c;
    return result;
  }
}
