/// Escapes an unquoted option value for FFmpeg's option and filter-graph
/// parsers. Argument arrays avoid shell parsing, but both FFmpeg parsers still
/// consume their own layer of escapes.
String escapeFfmpegFilterValue(String value) {
  String escape(String input, String special, {bool whitespace = false}) {
    final output = StringBuffer();
    for (final rune in input.runes) {
      final character = String.fromCharCode(rune);
      if (special.contains(character) || (whitespace && rune <= 32)) {
        output.write(r'\');
      }
      output.write(character);
    }
    return output.toString();
  }

  final option = escape(value, r"\':", whitespace: true);
  return escape(option, r"\'[],;");
}
