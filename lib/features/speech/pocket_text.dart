/// Text preparation for the Pocket TTS model.
///
/// Sherpa-onnx 2.0.3 (the shipped native library) does NOT include upstream PR
/// #4292 ("PocketTTS: capitalize each chunk and end it with a period"). Without
/// it the model frequently garbles or DROPS the last word of a line (and
/// sometimes the first). The fix is to feed each line the way the reference
/// implementation does: trimmed, first letter capitalized, and a final period
/// when the text ends in a letter or digit.
///
/// This mirrors `PreparePocketTtsText()` from sherpa-onnx's `text-utils.cc`.
/// It is applied in Dart so it works with the released 2.0.3 binaries.
String preparePocketTtsText(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return trimmed;
  final runes = trimmed.runes.toList();
  if (runes.isEmpty) return trimmed;

  final needsPeriod = _isLetterOrDigit(runes.last);
  final first = String.fromCharCode(runes.first);
  final upperFirst = first.toUpperCase();
  final head = upperFirst == first
      ? trimmed
      : '$upperFirst${String.fromCharCodes(runes.skip(1))}';
  return needsPeriod ? '$head.' : head;
}

/// Latin letters and decimal digits — the categories Pocket TTS needs a final
/// period after. Deliberately covers the Spanish alphabet; punctuation and
/// closing quotes are left untouched.
bool _isLetterOrDigit(int rune) {
  if (rune >= 0x30 && rune <= 0x39) return true; // 0-9
  if (rune >= 0x41 && rune <= 0x5A) return true; // A-Z
  if (rune >= 0x61 && rune <= 0x7A) return true; // a-z
  if (rune >= 0x00C0 && rune <= 0x00FF) return true; // Latin-1 letters
  if (rune >= 0x0100 && rune <= 0x024F) return true; // Latin Extended-A/B
  if (rune >= 0x1E00 && rune <= 0x1EFF) {
    return true; // Latin Extended Additional
  }
  return false;
}
