/// Pure classification of a mistake by the code stored with it (`rule_type`): a tajweed rule or a plain pronunciation
/// error (wrong letter / vowel / missing or repeated word). The recitation screen shades the first kind yellow in
/// silence and marks the second red with a sound; the "سجل أخطائي" page groups by the same rule.
const Set<String> kTajweedKinds = <String>{
  'madd',
  'ghunna',
  'ghunna_ikhfa',
  'nasal_plain',
  'iqlab_shafawi',
  'ghunna_shadda',
  'shadda_idgham',
  'qalqala',
  'waqf_vowel',
  'tafkheem',
};

/// [kind] is an engine event kind or a note class ('vowel', 'letter', …).
bool isTajweedKind(String? kind) => kind != null && kTajweedKinds.contains(kind);

/// Which of the two groups a stored code belongs to.
enum MistakeGroup { pronunciation, tajweed }

MistakeGroup groupOfRuleType(String ruleType) => isTajweedKind(ruleType) ? MistakeGroup.tajweed : MistakeGroup.pronunciation;

const Map<String, String> _labels = <String, String>{
  'madd': 'المدّ',
  'ghunna': 'الغنّة',
  'ghunna_ikhfa': 'الإخفاء والغنّة',
  'nasal_plain': 'الإظهار',
  'iqlab_shafawi': 'الإقلاب والإخفاء الشفوي',
  'ghunna_shadda': 'غنّة النون والميم المشدّدتين',
  'shadda_idgham': 'التشديد والإدغام',
  'qalqala': 'القلقلة',
  'waqf_vowel': 'الوقف بالسكون',
  'tafkheem': 'التفخيم والترقيق',
  'wasl_vowel': 'حركة آخر الكلمة عند الوصل',
  'sukun': 'السكون',
  'vowel': 'الحركة',
  'word_missing': 'كلمة لم تُقرأ',
  'repeat': 'تكرار كلمة',
  'letter': 'الحرف',
  'word': 'نطق الكلمة',
  'pronunciation': 'نطق الكلمة',
};

/// Arabic label of a stored code (unknown codes are shown as they are; nothing is invented).
String mistakeLabel(String ruleType) => _labels[ruleType] ?? ruleType;
