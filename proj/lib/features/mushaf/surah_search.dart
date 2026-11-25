/// Text search over the surah list: Arabic name (diacritics, alef/hamza/ta-marbuta variants and the "ال" are ignored),
/// the transliterated English name, or the surah number (Arabic-Indic or Latin digits).
String normalizeSearch(String input) {
  final StringBuffer b = StringBuffer();
  for (final int c in input.runes) {
    if ((c >= 0x064B && c <= 0x065F) || c == 0x0670 || c == 0x0640 || (c >= 0x06D6 && c <= 0x06ED)) {
      continue; // harakat, dagger alef, tatweel, Quranic marks
    }
    if (c >= 0x0660 && c <= 0x0669) {
      b.writeCharCode(0x30 + c - 0x0660); // Arabic-Indic digits
      continue;
    }
    switch (c) {
      case 0x0622: // آ
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0671: // ٱ
        b.write('ا');
      case 0x0629: // ة
        b.write('ه');
      case 0x0649: // ى
        b.write('ي');
      case 0x0624: // ؤ
        b.write('و');
      case 0x0626: // ئ
        b.write('ي');
      case 0x0027: // '
      case 0x2019:
      case 0x002D: // -
        break;
      default:
        b.write(String.fromCharCode(c).toLowerCase());
    }
  }
  return b.toString().trim();
}

String _stripArticle(String n) {
  String s = n;
  if (s.startsWith('سوره ')) {
    s = s.substring(5);
  }
  if (s.startsWith('ال') && s.length > 3) {
    s = s.substring(2);
  }
  return s.trim();
}

/// true when the surah matches the query (an empty query matches everything).
bool surahMatches({required int id, required String nameAr, required String nameEn, required String query}) {
  final String q = normalizeSearch(query);
  if (q.isEmpty) {
    return true;
  }
  if (RegExp(r'^\d+$').hasMatch(q)) {
    return id.toString() == q || id.toString().startsWith(q);
  }
  final String qa = _stripArticle(q);
  final String ar = normalizeSearch(nameAr);
  final String en = normalizeSearch(nameEn);
  return ar.contains(qa) || en.contains(qa) || en.replaceAll(RegExp(r'^(al|an|ar|as|at|az|ad|ash|adh)'), '').contains(qa);
}
