final _typePrefix = RegExp(
  r'^(?:[A-Za-z]*Exception|[A-Za-z]*Error|Bad state|Unsupported operation|'
  r'Invalid argument(?:\(s\))?(?: \([^)]*\))?)\s*:\s*',
);

/// Turns a thrown object into text fit for the screen.
///
/// Dart prints `StateError('x')` as "Bad state: x" and `ArgumentError('x')`
/// as "Invalid argument(s): x"; those prefixes mean nothing to a user, so
/// they are removed. Long messages are cut to [maxLength] characters.
String userFacingError(
  Object error, {
  String fallback = 'Something went wrong. Try again.',
  int maxLength = 300,
}) {
  var text = error.toString().trim();
  // Wrapped errors can carry two prefixes ("Exception: Bad state: x").
  for (var i = 0; i < 2; i++) {
    text = text.replaceFirst(_typePrefix, '').trim();
  }
  if (text.isEmpty) return fallback;
  return text.length <= maxLength
      ? text
      : '${text.substring(0, maxLength - 1)}…';
}
