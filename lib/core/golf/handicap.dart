/// Handicap Index input and display.
///
/// Golfers better than scratch have a "plus" handicap, written `+4.3`. It is
/// stored as a negative number (-4.3) so that lower always means better when
/// profiles are filtered or sorted.
library;

final RegExp _handicapPattern = RegExp(r'^([+-]?)\s*(\d+(?:\.\d*)?|\.\d+)$');

/// Converts typed text to the stored value: `12.5` → 12.5, `+4.3` → -4.3.
///
/// `-4.3` is also read as a plus handicap, since that is how it is stored.
/// Returns null when the text is empty or not a handicap.
double? parseHandicapInput(String text) {
  final match = _handicapPattern.firstMatch(text.trim().replaceAll(',', '.'));
  if (match == null) return null;
  final value = double.tryParse(match.group(2)!);
  if (value == null || value == 0) return value;
  return match.group(1)!.isEmpty ? value : -value;
}

/// Formats a stored value for display: 12.5 → `12.5`, -4.3 → `+4.3`.
String formatHandicap(double value) {
  final text = value.abs().toStringAsFixed(1);
  return value < 0 && text != '0.0' ? '+$text' : text;
}
