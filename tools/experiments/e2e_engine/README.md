# اختبار المحرك الحقيقي (Isolates) على تسجيل طويل — بلا هاتف

يشغّل `muaalem_engine.dart` الفعلي (العاملان live وverify) ويحاكي منطق المتحكم (التدحرج بين الآيات) على تسجيل سورة كاملة.
مكتبة ONNX Runtime في Dart تُستبدل بـ `ort_stub` يحوّل كل تمريرة إلى خادم Python يشغّل النموذج الحقيقي.

```
python3 ortserver.py 5555 &                 # خادم ORT (النموذج models_src/tajweed_v2_hafs_int8.onnx)
# انسخ e2e_tpl.dart.txt باسم e2e.dart (امتداد .txt كي لا يحلله flutter analyze) في مشروع Dart فيه تبعية path على ort_stub، واستبدل ROOT بجذر المشروع، ثم:
dart compile exe e2e.dart -o e2e && ORT_PORT=5555 ./e2e 30 1.0 /path/audio.wav 1.0
```
المعاملات: عدد الآيات، عامل السرعة (1 = زمن حقيقي)، ملف wav 16k أحادي، مقياس حدود الآيات (ayah_bounds*.json من محاذاة قسرية).
`bench_mel_judge.dart.txt` يقيس زمن الواجهة الصوتية وزمن الحكم مقابل طول الآية.
