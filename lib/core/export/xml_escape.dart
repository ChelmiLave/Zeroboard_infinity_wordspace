/// Escapes [s] for XML text/attributes and drops characters XML forbids.
String xmlEscape(String s) {
  final out = StringBuffer();
  for (final c in s.runes) {
    if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) continue;
    if (c == 0xFFFE || c == 0xFFFF || (c >= 0xD800 && c <= 0xDFFF)) continue;
    switch (c) {
      case 0x26:
        out.write('&amp;');
      case 0x3C:
        out.write('&lt;');
      case 0x3E:
        out.write('&gt;');
      case 0x22:
        out.write('&quot;');
      default:
        out.writeCharCode(c);
    }
  }
  return out.toString();
}
