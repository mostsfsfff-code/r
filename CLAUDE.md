# CLAUDE.md — دليل العمل على مشروع رَفِيق

## طريقة العمل (Workflow)

1. Claude **لا يشغّل أوامر `flutter`** في بيئته. ينشئ الملفات برمجياً (Python) ويضغطها في `rafiq_app_stepN.zip`.
2. المستخدم يفك الضغط ويرفع المحتوى إلى **جذر** مستودع GitHub على فرع `main` (يجب أن يظهر `.github/` و`pubspec.yaml` و`lib/` و`scripts/` في الجذر).
3. GitHub Actions (`.github/workflows/main.yml`) ينفّذ: تنزيل Muaalem-mini q8 والتحقق من SHA-256 وتقسيمه وتضمينه، توليد Android، ترقيع Manifest/Gradle، `flutter pub get`، `dart format`، `flutter analyze`، `flutter test`، ثم APKs منفصلة لـ ARM64 وARM32. لا تعتبر البناء ناجحًا إن لم تُضمّن مجموعة النموذج كاملة.
4. عند فشل البناء يلصق المستخدم سجل الخطأ ونصلحه بأصغر تعديل ممكن.
5. نموذج Muaalem-mini يُحمَّل علنًا بلا توكن (`scripts/fetch_muaalem.py`).

## قواعد صارمة

- لا أكواد وهمية: يجب تشغيل `flutter analyze` و`flutter test` بعد كل تعديل في بيئة SDK فعلية؛ لا تصف ملفات Dart بأنها سليمة نحويًا قبل تشغيل أدوات التحقق.
- مجلد `android/` **يُولَّد في CI** ولا يُرفق. أي تعديل على الـ Manifest أو Gradle يتم في `scripts/patch_android.py` (يرفع `minSdk` إلى 24 على الأقل و`compileSdk` إلى 35 على الأقل دون خفضهما، ويضيف صلاحيات الميكروفون و`largeHeap`).
- ملفات النموذج (`assets/models/muaalem_q8.part*` و`model_pack.json`) **لا تُرفع إلى Git**؛ يولّدها CI ويتحقق من SHA-256.
- التعديل على ملف موجود: أصغر تعديل ممكن، دون لمس ما لا يخصه.
- الواجهة عربية RTL. لا صلاحية إنترنت ولا تتبّع.
- أي نص قرآني جديد يوضع في `quran_seed.dart` ويُدقَّق على المصحف المطبوع.

## الهوية والإشعارات

- الأيقونات جاهزة في `scripts/android_res/` وتُنسخ في CI؛ لا تُعدَّل `android/` يدوياً.
- `flutter_local_notifications` مثبّتة على `^17.2.2` عمداً: واجهة `zonedSchedule` فيها تتطلب `uiLocalNotificationDateInterpretation` (أُزيل في 18+). الترقية تعني تعديل `reminder_service.dart`.
- المكتبة تتطلب core library desugaring، ويفعّله `patch_android.py`.
- جدولة الإشعارات تستعمل `TZDateTime.utc` من لحظة مطلقة محسوبة بالتوقيت المحلي، فلا حاجة لـ `flutter_timezone`.
- الملف الشخصي في `profile.json` (لا في SQLite) عبر `ProfileRepository`.

## المحرك الصوتي (0.7.0 — Muaalem-mini)

- النموذج Muaalem-mini q8 (QPS، 43 فئة، 25 إطارًا/ث) **مضمَّن في الـ APK** كأجزاء 16 ميغابايت (`scripts/split_model.py` يقسّمه في CI بعد `fetch_muaalem.py` الذي يتحقق من SHA-256). `ModelInstaller` يفكّه عند أول تشغيل ويتحقق من البصمة؛ لا استيراد ولا إنترنت. لا تُعِد أي واجهة استيراد (يحرسها `test/test_install_wiring.py`).
- `MuaalemEngine` (`lib/core/audio_engine/muaalem/muaalem_engine.dart`) يعمل في Isolate واحد: واجهة SeamlessM4T (`frontend/seamless_fbank.dart`) ← ONNX (`muaalem_model.dart`) ← الحكم (`scoring/`). لا تستدعِ ONNX من الخيط الرئيسي.
- الحكم: `scoring/scoring_engine.dart` مرآة حرفية لـ `tools/scoring_ref/scoring.py`؛ غيّر الاثنين معًا ثم `gen_scoring_golden.py`. العتبات `GOLD5_V2` ضُبطت على 5 تسجيلات صحيحة مؤكَّدة + اختبارات تغيير المرجع (tools/gold)؛ العيّنة صغيرة فلا تدّعِ دقة أعلى من المقاس.
- الحي (عاملان متوازيان، Isolate لكل منهما نسخة من النموذج): **live** يشغّل التمريرات على آخر 4 ثوانٍ فقط (تكلفة ثابتة؛ `stitch.py` ↔ `inferWindow`، يحرسه `test_stitch.py`) فيحرّك المؤشر ويُظهر الأخضر فورًا (الحكم السريع لا يقول إلا «صحيح»)؛ **verify** يشغّل تمريرات **سياق كامل** متتابعة على أحدث صوت بلا طابور (`_pump`)، وهو المرجع الوحيد للشك/الخطأ ويُعرض حكمه فورًا (`verified`) ويحسم الحكم النهائي (يعيد استعمال آخر تمريرة إن كان ما لم يُسمع صمتًا). كلمة تُحكم حين ينتقل القارئ للتالية أو حين تكتمل ويصمت النموذج ~0.4 ث (`wordDone`/`trailing`). إن فشل تشغيل verify يكمل live وحده (يحسم الشك عند الوقفة ثم عند الإيقاف). الواجهة تدمج المجريين: المؤشر لا يرجع للخلف، وحكم verify لا يغيّره حكم live لاحق. حدّ الآية 30 ثانية. ذاكرة ~2× النموذج.
- نافذة قصيرة لا تُستعمل لقول «خطأ/شك»: على النموذج الحقيقي (`tools/experiments/{sliding_window,segment_judging,online_cmvn,live_pipeline}_real_model.py`) النافذة متحفظة (تُعلّم أحيانًا كلمة سليمة بسبب هشاشة المحاذاة عند حدود الكلمات، ولم تُجِز كلمة خاطئة في التسجيلين). تكلفة النموذج خطية ~70 مللي ثانية لكل ثانية صوت (x86، خيطان)؛ القياس الفعلي على الهاتف مطلوب (`inferMsMax`, `judgeMsMax`, `workerRtf` في ورقة الدقة).
- «أين وصل القارئ» يُحدَّد بمحاذاة تبدأ من أول الآية (`prefixEnd` ↔ `prefix_end` في scoring.py؛ ذهبي `prefix`) لا بمحاذاة شاملة (كانت تبعثر القليل المسموع وتولّد حمرًا كاذبة). كلمات لم تُسمع تبقى بلا حكم ولا تُلوَّن أخضر. اختبار `test/test_live_prefix.py` يحاكي الحي على التسجيلين.
- بوابة صمت مبدئية (RMS < 0.002) ومهلة 25 ث لردّ المحرك وكشف تعطّل الـ Isolate.
- المرجع `assets/qps_reference.bin` (من `build_qps_reference.py`)؛ عدد كلماته يطابق `quran_seed.dart` (يحرسه الاختبار).
- كل كود Dart هنا لم يُشغَّل في بيئة Claude؛ التحقق الفعلي في CI وعلى الهاتف.
- قفل `engine_init.lock` يمنع حلقة الانهيار؛ لا يُحذف خارج `ModelPrepNotifier`.
- `record` 6.x: `AudioRecorder().startStream(RecordConfig(encoder: pcm16bits, sampleRate: 16000, numChannels: 1))`، والصوت إلى المحرك Float32 في -1..1 (الواجهة تضرب بـ 32768 داخليًا).
- لا ONNX ثانية ولا نموذج بديل صامت.

## التصميم والحركة (0.7.0 — Royal Emerald & Illuminated Gold)
- ثيم واحد داكن فقط (لا وضع فاتح). كل الألوان من `lib/core/theme/rafiq_colors.dart` (قيم مقفلة بالمواصفة؛ يحرسها `test/test_design_tokens.py`): لا `Color(0x…)` ولا `Colors.*` خارج مجلد الثيم.
- ثلاثة خطوط مضمَّنة (OFL، لا تحميل من الإنترنت): AmiriQuran للآيات، Amiri Bold للعناوين، Tajawal للواجهة. عبر `RafiqText` في `rafiq_typography.dart` فقط.
- الوحدات: `RafiqBackground` (زخرفة ذهبية خافتة تُرسم مرة داخل `RepaintBoundary`)، `IslamicGoldDivider`، `RafiqPrimaryButton` (56 dp، سطر واحد، تدرج ذهبي)، `RafiqLogoCard`، `TechnicalDetails` (التفاصيل التقنية LTR أحادية العرض في صندوق قابل للطي).
- قاعدة BiDi: لا نص إنجليزي ولا استثناء خام (`$e`) داخل نص عربي؛ التفاصيل التقنية فقط في `TechnicalDetails`. «كتاب\u00A0الله» لا يُكسر.
- الحركة عبر `app_motion.dart` وتحترم «إزالة الحركة» (`reduceMotion`).
- لا نص قرآني زخرفي خارج `quran_seed.dart`.
- لم يُرَ التصميم بصريًا في بيئة Claude (لا Flutter)؛ راجعه على الهاتف.


## نسختان من الـ APK (التطوير السريع)
- CI يبني **FULL** (فيه النموذج؛ تُثبَّت مرة واحدة) و**LIGHT** (بلا أجزاء النموذج، ~30 ميغابايت؛ للتحديثات اليومية). LIGHT يُثبَّت فوق FULL فيستعمل النموذج المفكوك سابقًا في تخزين التطبيق (يبقى عبر التحديثات).
- شرط التحديث فوق النسخة السابقة: نفس مفتاح التوقيع ورقم بناء أكبر. إن غابت أسرار `RELEASE_*` يستعمل CI مفتاح تطوير مثبَّتًا في `scripts/dev_signing/` (لتجارب الجانبية فقط، وهو علني فلا يصلح لتوزيع عام؛ أضف أسرارك للإصدار الرسمي). رقم البناء = 1000 + رقم تشغيل CI.
- النموذج يتغيّر نادرًا؛ عند تغييره (بصمة جديدة) ثبّت FULL من جديد.

## Tajweed judge v2 (event-based, Hafs)
scoring.py `_tajweed_events` ↔ scoring_engine.dart `_tajweedEvents`: local likelihood-ratio tests per event (qalqala, ghunna/ikhfa, iqlab/ikhfa shafawi,
nasal izhar, ghunna on shadda, shadda/idgham (doubt-only), sukun-pronounced-with-vowel) + madd by TIMING ratio vs the clip's own 2-count tempo.
Thresholds (EVENT_TAU, vowel/consonant tau) come from tools/gold (5 certified-correct clips). Keep Python and Dart in sync (test_tajweed_v2.py).

## الواجهة والجلسة (مصحف السورة + تدحرج الآيات)
`RecitationSessionController` يحتفظ بحالة كل آية (`AyahProgress`)؛ حين تظهر نتيجة كل كلمات الآية تبدأ جلسة الآية التالية فورًا والميكروفون مفتوح (`_rollOver`، مع ذيل صوتي 0.4 ث). الشاشة تعرض السورة كلها (`ListView.builder` + `WidgetSpan`) وتتبع الكلمة الجارية. لم يُشغَّل Dart: راجعه على الهاتف.

## 0.7.1 — الحدر (انظر HADR_FIX_0_7_1_AR.md)
- آخر كلمة في الآية تُحكم حين يدخل القارئ الآية التالية (`_lookWords` = 3 كلمات تُلحق بـ exp/wmap في `_Worker.begin`)، لا بانتظار صمت 0.4 ث. `nextStartSample` يصل المتحكم فيغذّي جلسة الآية التالية من بدايتها (`_rollOver`). لا تُرجع الاعتماد على الصمت.
- `WhisperMel.rawFrame` FFT 16×25 مطابق للـ DFT المباشر (اختبار `whisper_mel_fft_test.dart`)؛ لا تعد إلى DFT مباشر.
- 0.7.2: تطبيع السرعة في المحرك (`_calibrateTempo`/`_applyTempo`/`_featurize`: إبطاء log-mel حين المعدل >13 صوتًا/ث). لا تلمس `cur`/`curFrames`/`rawS` دون مراجعة المرآة `tools/frontend_ref/tempo.py`. كل إطار بعد التمديد في «زمن ممدد»؛ التحويل لعينات حقيقية بضرب `tempo` (`_nextAyahStart`).

## 0.7.3 — الوقف بحركة (waqf vowel)
- الثغرة: آخر كلمة في الآية مرجعها بلا حركة أخيرة (وقف بالسكون)، و`edit_align` كان يحسب الحروف الزائدة (`ins`) ولا يُحكَم عليها، فالوقف بالضمّة/الفتحة/الكسرة يمرّ صحيحًا.
- الحل: `_waqf_vowel` (Python) ↔ `_waqfVowel` (Dart): خطأ إن ظهرت حركة بعد آخر حرف في الفكّ الجشع أو إن رجّح النموذج «المرجع+حركة» (هامش NLL > 0). على 46 مقطعًا صحيحًا لم يتجاوز الهامش −4.3؛ وتسجيل المالك 103:3 rec_b بلغ −2.92.
- حدود: الإيجابيات في الاختبار مصنَّعة (إدخال إطارين ضمّة حقيقيين)؛ لا تسجيل حقيقي للخطأ بعد. الوقف على كلمة وسط الآية غير مغطّى (المحرك يفترض الوقف في آخر الآية فقط).
- الاختبار: `test/test_waqf_vowel.py`. الرسالة: `_eventIssue` حالة `waqf_vowel` في المتحكم.

## 0.7.4 — لا لون أخضر مبكر + نافذة أوسع
- الكلمة تُلوَّن فقط بقرار السياق الكامل (verified/final). حكم «صحيح» السريع يُحفظ صامتًا في `AyahProgress.quickOk` ليتيح الانتقال للآية التالية (`_everyWordDecided`) ويُثبَّت لحظة الانتقال فقط، فلا يتغيّر بعدها.
- نافذة التسميع: هوامش 12→4، حشوة 14→6، الخط 30→33.

## 0.8.0 — ضبط السرعة على الجهاز (هدف: realme C51 / Unisoc T612 = 2×A75 + 6×A55)
- الإعداد الثابت (3 خيوط للمحقق و2 للحي) يخمّن؛ على T612 الخيط الثالث يقع على نواة A55 البطيئة فيتأخر التمرير كله.
- `MuaalemModel.openTuned`: أول تشغيل يقيس 1..N خيطًا (4 ث نافذة، وسيط 5 تمريرات) ويوقف عند أول تباطؤ >8%، ثم يجرّب XNNPACK بنفس عدد الخيوط ويقبله فقط إن طابق المخرجات (<0.05) وكان أسرع ≥7%. النتيجة تُحفظ في ملف مؤقت (مفتاحها: الدور+حجم النموذج+عدد الأنوية) وأي فشل يعود للقاعدة القديمة.
- أول تشغيل: الحي يُضبط وحده ثم المحقق (حتى لا يقيس كل منهما حمل الآخر)؛ بعدها يبدآن متوازيين.
- نافذة حية 3 ث بدل 4 ث إن كان rho المقاس > 0.25 (الحي فقط). على r65: 3/4/5 ث لا فرق منهجي في الدقة (28.6/30.0/26.5% ضمن الضجيج، n=12 آية) — القياس الحاسم على الهاتف.
- RAFIQ_NO_TUNE=1 يعطّل الضبط في منصات الاختبار (ORT stub).
- يظهر في «عن دقة التصحيح»: خيوط النموذج، XNNPACK، النافذة الحية.

## 0.8.1 — إصلاح خطأ تحليل (CI)
- `recitation_session_controller.dart` كان يقرأ `n.eventAlt` وهو غير موجود في `EvidenceNote` (الحركة تُنقل في `eventDetail`، العنصر 9 من سجل الملاحظة) ⇒ `undefined_getter` أفشل `flutter analyze`. صُحّح إلى `eventDetail`.
- حُذف الثابت غير المستخدم `_vowelDelE`.
- تنبيه للتسليم: الحزمة الكاملة تُفكّ **في جذر المستودع** (لا داخل مجلد `proj/`)، وإلا يحلل CI كل ملف مرتين.

## 0.8.2 — تصحيح عتبة الوقف بالحركة
- فشل `scoring_golden_test` في CI: كلمة 103:3 الأخيرة (rec_b) صارت «شكّ» لأن عتبة الشك (−3) كانت ضيقة (هامش −2.92). أُلغيت درجة الشك لهذا الفحص كليًا: خطأ فقط عند هامش > 0 أو حركة مسموعة، وإلا لا شيء (ينسجم مع «لا غير حاسم»).
- حارس: `test_owner_recordings_103_3_untouched`. تحقق Dart: مطابق للملف الذهبي في rec_a/rec_b على كل المستويات، وحالات الحقن الـ10 خطأ في Dart وPython بنفس الهامش.
- الدرس: عتبة معايَرة على المقاطع الذهبية وحدها لا تكفي؛ تُشغَّل دائمًا على `scoring_golden.json` وتسجيلات المالك قبل التسليم.

## 0.8.3 — الوصل مقابل الوقف في آخر الآية + مربع رصد التجويد
- **المشكلة:** المرجع يعطي آخر كلمة في كل آية بصيغة الوقف دائمًا، والمحرك لا يعرف هل وصلتَ بالآية التالية. فإن وصلتَ ونطقتَ حركة الحرف الأخير (الصحيح) كان فحص 0.7.3 يخطّئها.
- **الحل:** `judgeAyah(..., ayahEnd, continues, tajweed)` (Dart) ↔ `judge_ayah(...)` (Python):
  - `continues` = وصلتَ بالآية التالية (Live: `lastWord >= nw`، النهائي: `reachedF >= nw`). `ayahEnd` = آخر كلمة هي آخر كلمة في الآية (لا يُطبَّق على البادئة الحية).
  - وقف (`continues=false`): حركة بعد آخر حرف = خطأ `waqf_vowel` (كما 0.7.3، بلا درجة شك).
  - وصل: الحركة الصحيحة مقبولة؛ خطأ `wasl_vowel` فقط إن رُجّحت حركة **مختلفة** عن حركة الرسم (هامش > 0 مقابل الأفضل بين «لا شيء» و«الصحيحة»). معايرة: 90 حدّ آية في قراءتين متواصلتين صحيحتين، أعلى هامش −4.35.
  - `continue_form`/`continueForm`: صيغة آخر كلمة عند الوصل: يُحذف ألف التنوين بالفتح (902 آية، مع فاصل المدّ)، وتُقرأ التاء المربوطة تاءً (122 آية). `final_vowel`/`finalVowel` تستخرج حركة الحرف الأخير (التنوين → حركته). تطابق Dart/Python على 6236 آية.
  - حدود: الكلمة المنوّنة بالفتح/التاء المربوطة بعد التحويل تنتهي بحركة أصلًا فتُحكم بالمقارنة العادية لا بفحص `wasl_vowel`. صِلة هاء الضمير ونقص المدّ العارض عند الوصل لم تُعالَج (حروف زائدة لا تُحكم). **لا تسجيل حقيقي بعد لوصل بحركة خاطئة أو وقف بحركة** (الاختبارات مصنَّعة).
- **المربع «رصد أحكام التجويد»** (`_TajweedToggle` في شاشة التسميع، `TajweedSetting` ملف `tajweed_enabled.txt`): مفعّل (افتراضي) = كل شيء كما كان؛ متوقف = الحروف والحركات فقط (لا أحداث مدّ/غنة/قلقلة/إدغام… ولا فحص وقف/وصل). يسري فورًا حتى أثناء التلاوة (`MuaalemEngine.tajweedEnabled` ← رسالة `tajweed` إلى العاملين).
- اختبارات: `test/test_wasl_vowel.py`، `test/wasl_form_test.dart` + `test/fixtures/wasl_form_golden.json`.
- تنبيه: e2e على r55 1× (آيات 1–10) يعطي 50% غير صحيح بتفعيل التجويد وبدونه (صعوبة قائمة في تسجيل الترتيل البطيء، ليست من هذا التغيير)؛ r65: 18.8% (مفعّل) مقابل 21.3% (متوقف).

## 0.8.4 — أخطاء مالك التطبيق بسرعة الحدر (6 تسجيلات متعمَّدة)
- رُفض «الشك = صحيح»: `decisive` موجود في `judge_ayah`/`judgeAyah` (افتراضي False) والمحرّك لا يمرّره.
- ثلاث ثغرات حقيقية أُغلقت، وعُوينت على gold الصحيح (a/b) بلا أي خطأ كاذب جديد، وعلى r65 الحقيقي (Dart e2e: 0 أخطاء صلبة):
  1. **تكرار الكلمة** (`_repeated_words`/`_repeatedWords`): هيكل الحروف الساكنة في فكّ CTC يحوي هيكل كلمة مرتين متتاليتين (W W أو W ء W أو W[:-1]+W) ولا يوجد النمط في النص. الاستدلال بالمحاذاة فشل (تمتصّ النسخة كاستبدالات). استثناء: كلمات من حرفين فيها م/ن (ضجيج فكّ في مستوى a). كلمات مُستثناة طبيعيًا مثل «الله … إله» عبر فحص النمط في النص.
  2. **مدّ منعدم** (ما→مَ): لا رمز ألف في نافذة المدّ **وقمّة احتمال الألف < 0.05** (المالك 0.000؛ «إلّا» صحيحة ترتيل 0.301). ألف فقط (صلة ۥ ۦ تُحذف طبيعيًا).
  3. **مدّ مطوَّل**: n>=4 في مدّ حركتين غير وقفي = خطأ للألف (كان شكًّا)؛ للصلة يبقى شكًّا. في gold الصحيح بلغ 4 مرة واحدة من ~200 (مدّ صلة، مستوى a).
- الاختبارات: test/test_owner_hadr_errors.py (تسجيلات في test/fixtures/owner)، تعديل test_count_evidence.
- **لم يُحَلّ بعد**: ~22% من كلمات r65 الصحيح السريع تبقى «شكوك» (غنّة/إدغام/أحكام)، وإخفاء ن في «يكن له» لم يُرصد: النموذج سمعه إدغامًا (فكّ «يَكُللَهُ» = المتوقع حرفيًا). إمّا أن التسجيل لم يُظهر النون فعلًا، أو أن حدّ النموذج. يلزم سماعه.

### 0.8.4 (تتمة) — تسجيلات «مصحف الحدر» (الشيخ أحمد ديب) للسور 98/99/101/104
- هذه التسجيلات صحيحة لكنها بسرعة 28–38 صوتًا/ث (تسجيلات المالك 5–12، حدّ المحرّك للتطبيع ~20 بعد `_tempoMin=0.55`). النموذج يسقط مدودًا وحركات فيها، والمحرّك لا يلحق (في e2e: 13–19 من 33–94 كلمة فقط).
- قاعدة «المدّ المنعدم» كانت تعطي 9–20 خطأً كاذبًا لكل سورة فيها ⇒ مُقيَّدة بسرعة القارئ الفعلية: `MADD_ZERO_MAX_RATE=14` (`speech_rate` في بايثون، `rate` داخل `judgeAyah` بمعامل `tempo` الجديد يمرّره العاملان).
- بقي خطأ كاذب واحد في e2e على 101 (مدّ منعدم) وآخر `wasl_vowel` (ت): السرعة المحلية في ذلك المقطع ≤14، يلزم سماعه. السجلات في /tmp وليست مدمجة في اختبارات.
- القياس بقيود مماثلة للهاتف: `taskset -c 0,1` + خيط ORT واحد لكل اتصال. **لا يمثّل T612**: أنوية المنصة أسرع. أرقام lag (~40–55 ms) لا تُعتمد للهاتف.

### 0.8.4 (تتمة 2) — حدّ النموذج عند الحدر الشديد (قياس، لا إصلاح)
- أداة جديدة: `tools/scoring_ref/bench_speed_ter.py` (نسبة خطأ الرموز مقابل عامل تمديد المل).
- القياس: تسجيلات المالك (5–12 صوت/ث) TER 9–20%؛ مصحف الحدر للشيخ (28–38 صوت/ث) TER 55–68% بلا تمديد، 42–52% عند تمديد 0.5. رأس 50 fps أفضل قليلًا من 25 fps (0.55 مقابل 0.60). التمديد لا يعيد الدقّة لأن الحدر الشديد فيه اختزال صوتي حقيقي لا يزيله تمديد الزمن.
- النتيجة: لا قاعدة تقييم تُصلح هذا. الحلّ الموثَّق في الأبحاث = ضبط النموذج (fine-tune) بإثراء بسرعات 0.5–2× (speed perturbation / FrameAugment) مع تسجيلات حدر حقيقية موسومة، وربما ميزات بمعدّل إطارات أعلى (arXiv 1907.01957). يحتاج GPU وبيانات، غير متوفّرين في الصندوق. النموذج مفتوح المصدر (obadx/quran-muaalem، arXiv 2509.00094).

## 0.8.5 — وضع الحدر = مربع «حدر» بيد المستخدم
- مربع «حدر» في شاشة التلاوة (افتراضيًا متوقف، يُحفظ في `hadr_enabled.txt`). مفعّل ⇒ رأس 50fps، يُحكَم على الحروف والكلمات كاملة فقط (حذف/تكرار/إبدال)؛ لا حركات ولا مد ولا غنة ولا تجويد ولا وقف/وصل. متوقف ⇒ الوضع العادي الكامل. لا تفعيل تلقائي (جُرّب مقياس نبضات الطاقة وأُزيل: نوافذ 2ث لا تفصل الحدر عن العادي، فكانت أول ثانيتين تُحكَم بالوضع الكامل وتُنتج أخطاء حركات كاذبة).
- المحرك: `MuaalemEngine.hadrEnabled` → رسالة 'hadr' للعاملَين → `worker.hadr` → `fastMode` قبل كل حكم. سرعة القراءة تُقاس للعرض فقط (ورقة الدقة).
- محاكاة (ليست T612) والمربع مفعّل: سور الشيخ 99/101/104 أخطاء قاطعة 0 على القراءة الصحيحة؛ r65 بالوضع العادي 0 أخطاء قاطعة (~21% شكوك كما كان).
- حدود: استرجاع أخطاء الحدر الحقيقية غير مُتحقَّق؛ تأخر المحرك 3–5ث على حدر شديد؛ «يكن له» إظهار لا يُرصد.

## 0.8.5 — واجهة المصحف (إعادة تصميم)
- كل السور الـ114: `assets/quran_text.json` (مولَّد من مرجع QPS نفسه، فنص العرض = نص الحكم). قاعدة البيانات v2 تزرع surahs+ayahs فقط؛ كلمات كل سورة (phonemes/rules) تُبنى عند أول فتح للتلاوة (`_ensureWords`). التقدّم يبقى عبر الترقية.
- تبويب المصحف: بحث نصي (اسم عربي بلا تشكيل/همزات/«ال»، أو الاسم اللاتيني، أو الرقم) + بطاقة «تابع القراءة» (`LastRead`).
- القارئ: `PageView` يقلّب بين السور مثل صفحات المصحف (سحب)، أيقونة فهرس السور تفتح ورقة بحث، نص متصل مع علامات نهاية الآية، تكبير/تصغير الخط. ليس تقسيم ٦٠٤ صفحة (لا بيانات صفحات).
- التلاوة: لون الكلمة نفسها (أخضر 2FE08A / أحمر FF4B4B / كهرماني للشك) بلا خلفية ولا خط تحتي.
- فُحص بناء ملفات الواجهة بمحلّل Dart مع مصدر Flutter (بحزم riverpod/sqflite مُبدَّلة بمحاكيات)؛ لم يُبنَ APK ولم يُختبر على جهاز.
- golden `counts` (test/fixtures/scoring_golden.json): wrong#15 (سورة 110:1، مدّ مقصور متعمَّد) صار `error` بدل `doubt` بعد قاعدة المد الصفري؛ أُعيد توليد tiers من Python الحالي، وDart يطابقه.

## 0.9.1 — شاشة التلاوة بمظهر المصحف
- مرجع المستخدم: صفحة رقّ كريمية، ترويسة زمردية بحافة منحنية فيها لافتة اسم السورة و«الآية x من y»، سطر بسملة/اسم السورة أعلى الصفحة، شريط سفلي زمردي بميكروفون ذهبي وكبسولتين («الرصد نشط»، «يستمع الآن»).
- `widgets/mushaf_chrome.dart`: `MushafPalette` (ألوان الكلمة مختارة للتباين على الرقّ: أخضر 0B9B50 / أحمر D42727 / برتقالي D9730D للشك / أزرق مخضر للكلمة الحالية)، `MushafHeader`, `MushafPaper`, `MushafPageHeader`, `MushafDock`, `showRecitationSettings` (مفتاحا التجويد والحدر انتقلا من وجه الصفحة إلى ورقة إعدادات بأيقونة tune).
- `WordChip(paper: true)` يلوّن الكلمة نفسها فقط. أُزيلت الصناديق/أشرطة التقدم القديمة.
- لا رقم صفحة مطبوع (لا بيانات صفحات). فُحص بمحلّل Dart؛ لم يُبنَ APK ولم يُرَ على جهاز.

## 0.9.2 — صفحات مصحف المدينة + بحث نص الآيات + فهرس بالرق
- `assets/mushaf_pages.json` مولَّد بـ `tools/gen_mushaf_pages.py` من `tools/data/quran-data.xml` (Tanzil): بداية كل صفحة (604) وكل جزء (30) كما هي بلا تقدير. تحقق (`test_mushaf_pages.py`): 6236 آية كل واحدة في صفحة واحدة، الصفحة ٢٠٢ = 9:94–99، الكهف ٢٩٣، يس ٤٤٠، الرحمن ٥٣١، الملك ٥٦٢، آية الكرسي ٤٢.
- `MushafPages` (core/data): `pageOf(surah, ayah)` بحث ثنائي، `startId/endIdExclusive`، `juzOfPage`. القارئ `SurahScreen(initialPage)`: `PageView` من ٦٠٤ صفحة، كل صفحة = آياتها المطبوعة بالضبط (ids بين بداية الصفحة والتالية) مع لافتة السورة والبسملة عند بدايتها ورقم الصفحة أسفلها والجزء في الترويسة. تلاوة/حفظ من الصفحة تبدأ من أول آية فيها.
- البحث (`ayah_search.dart`): نص كل الآيات مُطبَّع (تشكيل/همزات/ألف/ياء/تاء مربوطة/تطويل) كجزء من الكلمة؛ كل كلمة مكتوبة يجب أن تظهر، والمتجاورة بالترتيب تتقدم؛ أول ١٢٠ نتيجة + العدد الكلي. النتيجة تفتح الصفحة وتظلّل الآية. لم يُنفَّذ: الانتقال بصيغة «٢:٢٥٥».
- الفهرس وبطاقة «تابع القراءة» (الآن تحفظ رقم الصفحة) بنفس الرق. السطور تتدفق حسب عرض الشاشة، وليست مطابقة لتقسيم السطور المطبوع (لا بيانات سطور، ولا خط QCF).
- شاشة التلاوة تعرض «صفحة x» تلقائيًا لآية التلاوة الحالية.

### 0.9.3 المصادر والتراخيص والخطوط
- خطوط Amiri/AmiriQuran 1.003 (من الأرشيف الرسمي). كان `AmiriQuran-OFL.txt` يحمل حقوق مشروع Cairo خطأً فاستُبدل بنص OFL الصحيح لـ Amiri. كل رموز النص (62 رمزًا) موجودة في AmiriQuran؛ لا `letterSpacing` في أي نص.
- `assets/licenses/`: Tanzil-NOTICE.txt (حرفيًا)، Amiri-OFL.txt، Tajawal-OFL.txt. الصفحة `lib/features/settings/licenses_screen.dart` من «حسابي». الإشعارات لا تظهر خارجها (`test_licenses.py`).

### 0.9.4 الأصوات وسجل الأخطاء والبدء/الانتهاء الحر
- أصوات أصلية مولَّدة بـ `tools/gen_sfx.py` (لا مواد خارجية) في `assets/sfx/`: `mic_on` (نغمتان صاعدتان) و`mic_off` (هابطتان) و`error` (نغمتان منخفضتان). التشغيل أصلي عبر SoundPool: `MainActivity` يُستبدل في `scripts/patch_android.py` (قناة `rafiq/sfx`)، بلا مكتبة جديدة ولا audio focus. `SfxService` يتجاهل الغياب بصمت. مفتاح «أصوات التطبيق» في إعدادات التلاوة (`sfx_enabled.txt`، افتراضيًا مفعّل).
- صوت الميكروفون يُشغَّل قبل فتح التسجيل وينتظر 230 مللي ثانية كي لا يسمعه النموذج؛ `mic_off` بعد `capture.stop()`. صوت الخطأ مرة واحدة لكل دفعة أحكام (≥400 مللي ثانية بين صوتين) ولا يصدر إلا لكلمة صارت `incorrect`.
- `WordStatus.tajweed`: الحكم `error` وكل نتائجه القاطعة من أحكام التجويد (`kTajweedKinds` في `core/tajweed/mistake_kinds.dart`: مدّ، غنّة، إخفاء، إظهار، إقلاب/إخفاء شفوي، غنّة مشدّدة، تشديد/إدغام، قلقلة، وقف بالسكون) ⇒ تظليل أصفر خلف الكلمة وبلا صوت. باقي الأخطاء (حرف، حركة، سكون، وصل، حذف، تكرار) أحمر بصوت. الشك `uncertain` كما كان.
- «سجل أخطائي» (`features/mistakes/`): كل (آية، كلمة، حكم) مع العدد وآخر مرة، مرتبة بالسورة ثم الصفحة، مرشّحات الكل/النطق/التجويد، والضغط يفتح صفحة المصحف مع تظليل الآية. أيقونة في ترويسة الفهرس والتلاوة. يُسجَّل الأحمر والأصفر، وكذلك كلمات آية توقّف القارئ في وسطها.
- البدء من أي آية: لمس رقم الآية. الانتهاء عند أي آية: ضغط مطوّل على رقمها (علم ذهبي)، فتتوقف التلاوة وحدها بعد إتمامها (`endAyahIndex`). البدء من كلمة وسط الآية غير مدعوم: المحرك يحاذي الآية من أولها.

### 0.9.5 هيا نحفظ معاً + أخطائي هنا
- `features/memorize_guide/memorize_flow.dart`: خطة الحفظ كآلة حالات نقية (اختبارها `test/memorize_flow_test.dart`). كل جزء k: قراءة والنص ظاهر × عدد التكرارات ← تسميع الجزء من الحفظ ← (إن k>1) تسميع الأجزاء 1..k معًا. تسميع غير نظيف ⇒ قراءتان إضافيتان والنص ظاهر ثم يُتابع (الجزء يُسجَّل ضعيفًا ويُذكر في الملخص). القسمة: آيات في كل جزء (الأخير يأخذ الباقي) أو عدد الأجزاء (الفرق ≤ 1، الأطول أولًا).
- التنفيذ بتمريرات موجَّهة: `RecitationSessionController.beginPass(from,to,record)` + `passDone` + `passClean` (لا خطأ قاطع ولا كلمة غير مسموعة؛ الأصفر والمشكوك لا يُسقطان التسميع). القراءات ذات النص الظاهر تسجّل الأخطاء ولا تحرّك الإتقان (`recordResults=false`). الاستماع يبدأ تلقائيًا بعد كل خطوة (إيقاف مؤقت من الترويسة). بلا نموذج صوتي: أزرار «حفظتُه/لم أحفظه» و«أتممتُ المرة».
- «أخطائي هنا» (`mistakes/mistakes_here.dart`): كل ما سُجّل سابقًا في آية/مقطع، من التلاوة والحفظ معًا (سجل واحد). زر في التلاوة وفي ورقة الآية وفي شاشة الحفظ.
- «لنحفظ معاً» في المصحف وفي ورقة الآية وأيقونة الفهرس صارت تفتح إعداد الخطة؛ وضع الكلمات المخفية السابق ما زال في `RecitationScreen` (EvaluationMode.memorize) لكن بلا زر يفتحه.

## تخطيط المصحف (أسطر الصفحة الحقيقية)
- النص لا يُرسَم كفقرة حرة. كل صفحة = **١٥ سطرًا مطبوعًا** كما في مصحف المدينة (صفحتا ١ و٢: ٨ أسطر). مصدر الأسطر `assets/mushaf_lines.json` ويولّده `tools/build_mushaf_lines.py` من بيانات QPC (هندسة فقط: أي كلمات في أي سطر)؛ النص المعروض هو نص التطبيق نفسه وكلماته هي كلمات المحرك نفسها (`splitAyahWords`). يحرسه `test/test_mushaf_lines.py` (كل كلمة مرة واحدة بالترتيب، ١٥ سطرًا، عناوين السور ١..١١٤).
- عنوان السورة قد يكون في آخر سطر من الصفحة السابقة والبسملة في أول التالية (هكذا في المصحف المطبوع)؛ السكربت يعيد ترقيم العناوين ويكمل الناقص (التكوير ٥٨٦، البروج ٥٩٠، يونس ٢٠٨...).
- العرض: `lib/features/mushaf/mushaf_page_layout.dart` (`MushafPageLayout`). كل سطر `Row` RTL تُوزَّع كلماته بالتساوي على عرض الصفحة (ضبط الأسطر)، والسطر الختامي القصير يبقى متوسّطًا. حجم الخط = الأكبر الذي يتسع فيه أعرض سطر بالعرض والصفحة كلها بالارتفاع (قياس عرض الكلمات بـ `TextPainter` ثم تخزين مؤقت). لا `WidgetSpan` ولا `TextAlign.justify` (كانا سبب التبعثر).
- شاشة القراءة (`surah_screen.dart`) وشاشة التسميع (`recitation_screen.dart`) تستعملان الويدجت نفسه؛ التسميع `PageView` على صفحات السورة ويتبع الآية الجارية. آيات سورة مجاورة على نفس الصفحة تظهر باهتة غير تفاعلية.
- لم يُشغَّل Flutter في بيئة Claude: راجع على الهاتف.

## 0.9.6 — إطار القارئ الموحّد (صفحة كاملة + شريطان رفيعان + ضغطة واحدة)
- شاشتا القراءة (`surah_screen.dart`) والتلاوة والتصحيح (`recitation_screen.dart`) تستعملان الآن **`MushafReaderFrame`** (`lib/features/mushaf/mushaf_reader_frame.dart`) ولا شيء آخر حول الصفحة. اختفى `MushafHeader` الطويل و`AnimatedSize` وبانر الحالة تحت الصفحة (كانت تُصغّر الصفحة فيتغيّر الخط وتنظيم الأسطر عن وضع القراءة).
- سبب الاختلاف القديم: `MushafPageLayout` يختار الخط من `min(byWidth, byHeight)`؛ ارتفاع الصندوق كان يختلف بين الشاشتين فيختلف الخط وتُقرَّر «المحاذاة» (سطر قصير لا يُضبط). الآن **ارتفاعا الشريطين ثابتان مشتركان** (`kReaderTopBar=48`, `kReaderBottomBar=62`) فصندوق الصفحة واحد في الشاشتين، والتخطيط لا يعتمد إلا على الصندوق و`fontScale` (لا `MediaQuery` داخل `MushafPageLayout`؛ يحرسه `test/test_reader_frame.py`).
- **ضغطة واحدة قصيرة** (`GestureDetector.onTap`، لا ضغط مطوّل) على أي مكان في الصفحة تُخفي الشريطين (وشريط الحالة والملاحة عبر `immersiveSticky`) وتعيدهما. لذلك: في القراءة الكلمة بلا `onTap` (الضغط المطوّل يفتح قائمة الآية، ورقم الآية ما زال يُفتح بنقرة)، وفي التلاوة لا تأخذ النقرة إلا كلمة ملوّنة (سبب الخطأ) أو رقم آية.
- الشريط العلوي: رجوع + عنوان السورة وسطر «الجزء • صفحة» + زر «حجم الخط» + أيقونات قليلة؛ في التلاوة: «إعادة الآية» و«⋮» تضمّ (إعدادات التلاوة، أخطائي هنا، سجل أخطائي، عن دقة التصحيح، وتلميح أول حرف في الحفظ). السفلي: الزران في القراءة، والميكروفون (`MushafMiniDock`) في التلاوة.
- ملاحظات التلاوة (تلميح / خطأ / إتمام) تطفو فوق أسفل الصفحة (مكان رقم الصفحة) بلا تغيير حجم الصفحة.
- **حجم الخط**: `ReaderPrefs.fontScale` (0.8–1.6، يُحفظ في `reader_font_scale.txt`) مشترك بين الشاشتين. 1.0 = الأسطر المطبوعة الخمسة عشر مضبوطة على العرض؛ أقل منه يصغّر الأسطر نفسها؛ **أكثر منه يعيد صبّ الكلمات في أسطر أكثر** (`_reflowRows`، ورقم الآية يبقى مع كلمته) وتصبح الصفحة قابلة للتمرير.
- لم يُشغَّل Flutter هنا (تم فقط تحليل صياغة Dart بـ `dart format` واختبارات Python)؛ راجع على الهاتف: سلاسة إخفاء الشريطين، وتحريك الخط عند التبديل، وتقاطع التشكيل بين الأسطر عند التكبير.
- 0.9.6 (تتمة): «هيا نحفظ معاً» (`memorize_guide_screen.dart`) انتقلت إلى الإطار نفسه وإلى تخطيط الصفحة المطبوعة نفسه (`MushafPageLayout` عبر `PageView` على صفحات السورة)، فاختفى النص السائل (`WidgetSpan`) وشريط الأجزاء وبانر الخطوة. كلمات الخطوة الحالية فقط حيّة (تلوين/إخفاء)، وبقية آيات الصفحة باهتة، ومموّهة (`maskWord`) أثناء التسميع من الحفظ حتى لا تُكشف. تعليمة الخطوة («اقرأ الجزء ٢ • المرة ١ من ٣») ورسائل «أحسنت» والخطأ والإيقاف المؤقت تطفو فوق أسفل الصفحة. زر الإيقاف المؤقت في الشريط العلوي، وتلميح أول حرف وأخطائي هنا في «⋮». شاشة الإتمام (`_Summary`) بقيت بالترويسة القديمة. شاشة الإعداد (`memorize_setup_screen`) لم تُمَسّ.


## 0.9.2 — حسم الشك + رسائل «المطلوب/المسموع» (انظر REPORT_0_9_2_AR.md)
- `kDecisiveDoubts` (muaalem_engine.dart): في الأحكام ذات السياق الكامل لا يُعرض شك؛ الشك → صحيح، والخطأ المؤكَّد كما هو. النافذة السريعة لم تتغيّر. `resolve_doubts`/`resolveDoubts` مرآتان؛ لا تغيّر أحدهما دون الآخر (`test_decisive_tokens.py`).
- نص الرسالة في `issue_builder.dart` فقط، ويُبنى من `alt` (لا من `decoded`) للحركة. لا تكتب «سُمع» دون دليل يسمّي المسموع. الحرف الحامل `carrier` ينتقل في السلك (العنصر 9).
- كلمة فيها خطأ مؤكَّد لا تعرض ملاحظات مشكوكًا فيها، وتُدمج الملاحظات المتطابقة.


## 2026-11-28 — hadr removed, tajweed switch redefined, night mode
- The "حدر" (fast-reading) mode is gone from the app, the engine, the scoring (Dart and tools/scoring_ref/scoring.py) and the tests.
- The "tajweed" checkbox now drops ONLY the rules of tajweed (madd lengths, ghunna, ikhfa / idgham / iqlab, qalqala, nasal rules). Letters, harakat,
  the WRITTEN shadda, a vowel on a sukun letter, a madd letter that vanished, the final vowel (waqf / wasl) and repeated words stay judged.
- Night mode: lib/core/theme/dark_mode.dart. The paper-side palette tokens are GETTERS (AppDarkMode.pick(light, dark)); a getter is not a
  compile-time constant, so no `const` may contain one: tools/dark_const_check.py (run by test_dark_mode.py) finds any. When adding a colour to a
  `const` widget, use a non-const widget if the colour comes from MushafPalette / RafiqColors / AppColors.

## 2026-11-29 — "why this verdict?" + objections (lib/features/feedback/)
- Tap ANY word on the recitation / memorize pages: word_sheet.dart shows the verdict, WHY in plain Arabic (word_explainer.dart, built only from the judge's
  evidence), the raw evidence for the developer, and: اعترض / نسخ كل شيء / سجل الاعتراضات.
- The engine now sends every token of every word with its evidence (TokenDiag, 23 fields, muaalem_engine.dart `_diagOf` <-> `TokenDiag.fromWire`) and the
  ayah's free decode + expected sounds (perf['expected']). Frames are 25/s from the start of the ayah's audio.
- The controller keeps the recording of each ayah (16-bit, <= 24 MB) so a word can be objected to later (controller.audioOf / snapshotOf).
- An objection = two files in <documents>/rafiq_feedback, named by the app: <yyyymmdd-hhmmss>_S<surah>A<ayah>W<word>_<missed|false|other>.json/.wav.
  The centre (feedback_center_screen.dart) can copy one / all, delete one / all, and send everything as ONE zip (README + index.json + pairs) via share_plus.

## 2026-11-30 — colour hysteresis (no red that turns green)
- recitation_session_controller.dart `_mayShow`: a full-context verdict changes a word's colour only if two such verdicts in a row agree; a first red / yellow
  (or green->red) also needs the reader to be past the word (or it is the ayah's last word). A first "correct" is shown at once; the final verdict is authoritative.
  Ported and exercised in test/test_colour_hysteresis.py.

## 2026-11-30 — focused passages typeset like print, animated loader, warmer motion
- mushaf_page_layout.dart `focus` mode (لنحفظ معًا): `_wrapBalanced` (least-raggedness line breaking, lone word penalised) + `_focusFont` (largest size <= 40 where the
  passage fits AND no line has a lone word) + short lines centred (maxStretch 1.9) instead of stretched. Ported in test/test_focus_typesetting.py.
- core/theme/rafiq_loader.dart: the loading mark (two octagrams turning, breathing heart, orbiting beads) with rotating hadith / ayah / encouragement lines. Ayat are
  copied from assets/quran_text.json (test_loader_and_motion.py checks). `staggerIn` (app_motion.dart) makes lists arrive one after another. Home greets by time of day.

## 2026-12-11 — 0.9.7 tafkheem / tarqeeq decided by order (six objection records of 2026-12-10)
- Root causes (measured, see REPORT_0_9_7_AR.md): (1) `_rollOver` finalises a quick-window "correct" word without any full-context tafkheem decision (3 of the 6 records had
  decided_by_full_context_pass=false, all last words of their ayah); (2) the shipped qps_reference.bin had NO `tk` labels (ra / lam / alif need them) - now merged in the repo
  (72702 / 77433 words, 6236 ayat, 0 label errors; the rest judged by the letter rule); (3) window maxima let the NEXT unit's spike cancel a unit's evidence;
  (4) heavy letter read light is heard by the PHONEME head as its partner (ط->ت ...) with NO tafkheem spike, and `resolve_doubts` threw it away; (5) a single 0.60 threshold
  (ghain at 0.61).
- scoring.py `_tafkheem_notes` rewritten (mirror: scoring_engine.dart `_tafkheemNotes`, `_tkUnits`, `_tkAssign`): head spikes (greedy peaks >= TK_SPIKE_MIN) are ASSIGNED to the
  expected units in order (edit-distance DP, TK_PAD / TK_MAX_GAP / TK_C_MISS / TK_C_EXTRA); a unit is judged by the spike it owns. ERROR = wrong class >= TK_STRONG (0.80), or
  >= TK_CORR (0.50) with the partner letter heard (TK_PARTNER), or no spike + the light partner heard INSTEAD of the heavy letter. DOUBT (token tier) = >= TK_HOLD (0.35):
  a quick pass keeps such a word from being finalised (it waits for the verify worker); a decisive (full-context) pass resolves it to ok.
- Limits: the older «صِرَٰطَ» take (note: رققت الصاد) is heard HEAVY by both heads - no verdict (test_the_old_sirat_take_is_a_documented_limit). Ghain: the head says light in 4 of 5
  takes of 1:7. A missing head spike is NOT evidence (19 of 96 heavy units have none). F2 of the vowel was tried as extra evidence: no separation on this data (not used).
- Dart NOT compiled here: flutter analyze / flutter test in CI. Tests: test/test_tafkheem_order.py (+ r1210_* fixtures), test_tafkheem_notes.py (label-free guards strip `tk`),
  test_tafkheem_dart_mirror.py (constants + text guards).

- 2026-12-11 follow-up (six more objection records, made on build 2026-11-29 = the OLD app): TK_STRONG_LIGHT 0.60 (light letter read heavy) vs TK_STRONG 0.80; only a spike INSIDE the
  unit's padded span convicts (TK_ERR_GAP 0), farther = doubt; surplus spikes inside a unit are evidence unless a sure (>= TK_RIGHT_OK) spike of the required class stands beside;
  TK_C_CLASS 0.25 class tie-breaker + TK_MAX_GAP 20 in the DP (the head bunches spikes after a long madd: «الله» M M R); the "explained" gate yields to a sure own spike for a heavy
  letter (TK_SURE_OWN 0.90: «ختم», kha heard as fa). Limits: «كفروا» thick kaf/fa (head says light), غ in 1:7.
- 2026-12-12 (0.9.8) two points of the 12-11 report: (1) «الرحيم» false wasl_vowel: the stash handed to the final judge runs ON into the next ayah, the CTC alignment pinned the last letter on a
  LATER identical letter (meem of «مالك») and its fatha was judged. Root fix = `ayah_tail_cut` (scoring.py) / `_ayahTailCut` + `ctcPrefixNlls` (Dart): the cost of exp over the first t frames
  falls only where a sound is explained, is flat through the pause and rises with foreign sounds; cut after the plateau that follows the LAST drop (TAIL_DROP 3.0 read on exp alone; the last
  letter's own vowel may extend it if exp+harakah gains >= TAIL_VOWEL_GAIN and no other consonant is decoded in between). A global minimum was tried first and broke 109:2 (audio starts with the
  previous ayah); a repeated last word (gold item 18) is judged on the UNCUT audio (`_repeated_words`). 96 runs: 3 verdicts change (1:3 x2, 8:3 waqf), all in the reader's favour.
  (2) «كفروا» thick kaf/fa: the head says light for both (R 0.64 / R 0.96 + M 0.51): no proof. Every plain light letter is now judged for thickening (TK_LIGHT_CHECKED; letters outside TK_LIGHT_CORE need
  TK_STRONG_EXT 0.90 and right < 0.5: 114:1 «الناس» ن M 0.78 / R 0.66), so the fa now carries an ADVISORY (M 0.51), not an accusation.
- 2026-12-12: `tools/tafkheem_calibrate.py` (per-record head evidence + verdict from the feedback zips) and START_HERE_AR.md (first build, for an owner who never built). Measured: lowering TK_STRONG / TK_STRONG_LIGHT / TK_CORR / TK_HOLD
  (0.60/0.45/0.40 and 0.50/0.40/0.35/0.30) recovers 0 of the 5 missed targets (29/34 stays) and adds a ghain on a word the reader said was right - the misses have no head evidence to convict on.
- 2026-12-12 workflow: "No space left on device" in the post-job cache save (runner disk full) -> step "Free disk space" after checkout (dotnet/ghc/boost/CodeQL/docker images) + an `if: always()` cleanup of build/ dist/ assets/models before the caches are saved. New `workflow_dispatch` input `kind` (light | full | both, default light; push events = light) replaces `build_light`: FULL only for the first install, LIGHT for every update (same committed dev keystore + build number 1000+run => LIGHT installs over FULL). Repository must stay private (the dev keystore is committed).
- 2026-12-12: `kind` default is now `both` (a push built only LIGHT and the owner, who had never installed FULL, had nothing to install). New step "Installability check" (aapt2 + apksigner: one application id, one signing certificate, LIGHT versionCode >= FULL) fails the build before publishing; simulated with fake aapt2/apksigner (same cert -> OK, different cert -> exit 1).
- 2026-12-12 (0.9.10) PARTNER rule (scoring.py `_partner_confusion` / Dart `_partnerConfusion`): the owner's observation (the letter that SHOULD be flagged is the least confident one in the log). A consonant whose best alternative is its emphatic/plain partner (س/ص ت/ط د/ض ذ/ظ; ك/ق left out) with gop <= TK_PARTNER_GOP 7.5 is a tafkheem/tarqeeq error - phoneme head only, works in the quick window. Measured: 20 of 26 owner error units (thick sin of «المستقيم» 4.8/5.2/7.1/7.1); false flags 8 of 168 partner units on 20 expert clips x 2 chunk settings (budget pinned in test_new_gold). legacy_q8 tests switch it off (old model). The head-based thresholds were NOT lowered: 0 of the 5 head-misses has evidence (see 12-12 entry).
- CORRECTION: `kFeedbackBuildTag` was a hard-coded date ('rafiq-2026-11-29'), NOT the build's version - earlier reports that a record "came from the old build" were not supported by it. It is now 'rafiq-0.9.10+46'; bump it with pubspec.yaml. `kind` default back to light (owner has FULL installed).
- 2026-12-13 (0.9.11) THE MADINAH MUSHAF SCRIPT: every screen that draws the Quran now uses the King Fahd Complex font `UthmanicHafs-v3.0.ttf` (assets/fonts, unmodified, SHA-256 5c4760...d398; its own license
  is in assets/licenses/KFGQPC-UthmanicHafs-LICENSE.txt and on the licenses page - the app must stay FREE and the font UNMODIFIED, no subsetting) with the text made for it, `assets/madina_text.json`
  (built by tools/build_madina_text.py from @quran.ws/text 0.1.0 = KFGQPC UthmanicHafs-v-3.0; waqf signs attached; 15:7 «لَّوۡمَا» split in two so word i is word i of the Tanzil text).
  The Tanzil text (quran_text.json) stays the text the engine judges / searches / analyses. Display goes through `splitAyahWordsForDisplay` -> `MadinaText.ayahWords(ayahText)`; word rows read from the
  database are overridden by position in rafiq_database.dart (cached rows of older versions); single words (feedback, mistakes) through `MadinaText.word`.
  WHY NOT the earlier font: the npm "kfgqpc-uthmanic-script-hafs-regular" is v0.09 (2011) - it draws U+06DF / U+06ED / U+06E3 ... as dotted circles on the Tanzil text, and even the v3.0 font needs ITS text
  (sukun U+06E1, open tanween U+08F0-2). `_pageEm` 13.76 -> 13.93 em (page 109 in the new font). Tests: test/test_madina_text.py. Dart not compiled here.
- 2026-12-13 (0.9.12) FIX of 0.9.11 from the owner's screenshots: (1) the dotted circles after alif/waw («كفروا◉»): the display text was NEVER loaded on an installed app (MadinaText was loaded inside loadSurahSeeds, which runs only when
  the database is created) so Tanzil text (U+06DF) was drawn with the Madinah font. Now `MadinaText.ensureLoaded()` in main() (self-contained: reads quran_text.json itself) and `MadinaText.fontFamily` / `.weight` are a
  FAIL-SAFE: Madinah font + w600 only while the display text is loaded, else AmiriQuran + w400 - never draw Tanzil text with the Madinah font. (2) The font is hairline: a w600 request makes the engine fake-bold it (the file is untouched).
  (3) `_pageEm` 13.93 -> 19.1 = p99 of the 8820 printed lines / the 1.08 squeeze (tools/mushaf_line_widths.page_em): with 13.93 68% of the printed lines were poured again and the owner had to set the text to 70%.
  (4) `_letter_confusion`: free decode «sub» ذ->ث / ث,ز->ذ with gop <= 10 is an error (2:51 «ٱتَّخَذْتُمُ»); 0 occurrences on 40 expert runs. NOT done: qalqala when the reader PAUSES on a word in the middle of an ayah and goes on
  (2:49 «العذاب»): the judge sees wasl (kasra) and forgives the missing vowel; needs pause detection per word + a waqf form per word. The owner's feedback records now carry the real build (rafiq-0.9.11+47 proves he runs 0.9.11).
- 2026-12-14 (0.9.13) PAUSE = STOP (scoring.py `pause_stops` / `stopped_words` / `apply_stops`, Dart `_stoppedWords` / `_applyStops`): the judge used to expect the CONNECTED form for every word inside an ayah, so a reader who stopped
  on a word (qalqala, no final vowel, tanween alif, ta marbuta as ha ...) was never held to the stop rules (2:49 «ٱلْعَذَابِ»: stopped on the baa, no echo, kasra forgiven). Now: gap of >= PAUSE_FRAMES (15 = 0.6 s) between the last sound
  of word k and the first of k+1 in the forced alignment (owner's record: 27 frames; every other gap <= 6) AND the FIRST sound of the tail of the connected form (the connecting vowel) not pronounced in the free decode -> word k is judged in its
  STOP form. The pause alone is not enough (Husary on 111:1 «لَهَبٍ وَتَبَّ» says «بِو» and waits). The stop form is the new reference field `stop` (scripts/add_stop_forms.py): the connected form with only its TAIL replaced
  (the reference's own `waqf` is the stand-alone form, it starts with the hamzat wasl «ءَ»; 46473 words). 50 pauses on 54 recordings: 9 judged as stops (7 on expert clips, none flagged), the owner's 2:49 is the only verdict that changes.
  Limits: next word's `begin` form (hamzat wasl after a pause) is NOT applied; waqf_vowel (a vowel pronounced on a stop) is still judged only at the ayah's end; a pause < 0.6 s is not a stop. Tests: test/test_pause_stop.py.
- 2026-12-15 (0.9.14) HOME PAGE REDESIGN (lib/features/mushaf/home_header.dart, surah_index_screen.dart, surah_list.dart). ROOT CAUSE of the ugly page: `Ink(decoration: ...)` under the opaque `MushafPaper` paints on the
  Scaffold's Material, i.e. UNDER the parchment - the green "continue reading" plate and the row hairlines never showed (white text on cream; the owner's screenshot). Nothing may use `Ink(` any more
  (test/test_home_screen.py walks lib/); cards are `DecoratedBox` + `PressScale` + `GestureDetector`. New: compact emerald HomeHeader (brand, ONE-line greeting, night-mode button; the lens-shaped title cartouche whose text was unreadable
  and the four unlabelled icons are gone), HomeResumeCard, HomeQuickActions (labelled tiles: هيا نحفظ / سجل أخطائي / دقة التصحيح), surah rows as cards (rosette, name, meta, memorised bar with its percent, page chip), rounded search field.
  Same Ink bug fixed in memorize_setup_screen.dart (the "ابدأ الحفظ" button). Dart not compiled here; the preview PNG is a Pillow drawing, not Flutter.
- 2026-12-17 (0.9.15) five records of build 0.9.14+50 (test/test_0915.py, fixtures r1217_*). DONE: (1) GHUNNA TIMING: the model counts symbols and emits its usual four noons for a ghunna held 2.4 s, so `ghunna_shadda`
  (a likelihood test) saw nothing; the run's start -> next sound time in the reader's own madd tempo (GHUNNA_*: tempo floor 5.0, doubt 9.0, error 12.0; expert clips max 8.8, 2 counts = 2.0) now convicts it (event ghunna_shadda/long, the
  existing UI text); (2) thick light letters outside TK_LIGHT_CORE: TK_STRONG_EXT 0.90 -> 0.70 with TK_EXT_RIGHT_OK 0.30 (2:17 «نارًا» M 0.75 and nothing against; 114:1 «الناس» M 0.78 / R 0.66 stays blocked); (3) CARRIER: an alif after a heavy
  letter whose own spike is M >= 0.80 and whose only evidence is a light spike is a DOUBT (2:17 «أضاءت», the reader said both heavy). NOT DONE, honestly: thick meem in «كمثل» and thick lam in «خلقكم» - the tafkheem head says R 1.00 and the
  phoneme head hears plain م / ل. Tried and rejected on the owner's data: F2 of the following vowel (a thick lam had the HIGHEST F2), and a logistic regression on the encoder vectors (leave-one-ayah-out AUC 0.37-0.40, 22 positives / 975
  negatives). What would work: paired recordings (the same word read right and thick) to train on; the feedback records can be that data if a reader records both.
