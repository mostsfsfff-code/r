# NOTICE — الإسناد والتراخيص (0.7.0)

## النموذج الجديد: Muaalem-mini (ONNX q8)

- الأوزان: `sysofwan/hifzguide-muaalem-mini` المحوَّلة إلى ONNX في `mahmoodana1/quran-models` — **AGPL-3.0**. توزيع التطبيق بهذه الأوزان يوجب نشر **شيفرة التطبيق المصدرية** بشروط متوافقة مع AGPL-3.0. المالك أكّد (14‑11‑2026) أن المشروع مجاني ومفتوح المصدر بالكامل بلا توزيع مدفوع. رابط المصدر: `<يملؤه المالك>`.
- النسب: Muaalem لـ obadx (MIT)، و`facebook/w2v-bert-2.0` (MIT)، و`obadx/muaalem-model-v3_2` (MIT).
- **قيد إضافي**: بيانات تقطير النموذج (Tadabur، `FaisaI/tadabur`) مرخّصة **CC BY-NC 4.0** — للاستخدام البحثي/التعليمي غير التجاري مع الإسناد. يُمنع أي توزيع مدفوع أو ميزة مدفوعة.
- مرجع النطق الصوتي (QPS) مولَّد بمكتبة `quran-transcript` (MIT، الإصدار 0.6.4).
- تنبيه ظاهر في التطبيق: الذكاء الاصطناعي قد يخطئ، ولا يغني عن معلّم مؤهَّل، وليس حكمًا شرعيًا.

## الخطوط (SIL Open Font License 1.1)

- **Tajawal** (Boutros International) و**Amiri 1.003 / Amiri Quran 1.003** (The Amiri Project Authors) مضمَّنة في `assets/fonts/`، ونصوص الرخص كاملة في `assets/licenses/` وتُعرض في «المصادر والتراخيص» من الإعدادات. يجوز التضمين والتوزيع مع التطبيق بشرط بقاء الرخصة، ولا يجوز بيع الخط وحده.

# الإسناد العام

## المكتبات

- sherpa-onnx (Apache-2.0)، Riverpod (MIT)، sqflite (BSD-2)، record (BSD-3)، permission_handler (MIT).

## نص المصحف

- النص المضمّن للسور العشر يجب تدقيقه على مصحف المدينة (مجمع الملك فهد) قبل الإصدار العام.

## الشعار والأيقونة

- شعار "رَفِيق" مقدَّم من صاحب المشروع، وتُشتق منه الأيقونات في `scripts/android_res/` وصورة `assets/images/logo.png`.

## رسائل التذكير

- الآيات والأحاديث والحكم في `lib/core/profile/reminder_messages.dart` تُدقَّق قبل الإصدار العام.
- مكتبة الإشعارات flutter_local_notifications (BSD-3) ومكتبة timezone (BSD-3).

## نص المصحف (Tanzil)

- الإشعار الكامل كما وصل من المالك في `assets/licenses/Tanzil-NOTICE.txt` (CC BY 3.0)، ويُعرض بلا تعديل في صفحة «المصادر والتراخيص» فقط، لا في صفحات المصحف.

## الأصوات

- ملفات `assets/sfx/*.wav` مولَّدة بالكامل بسكربت `tools/gen_sfx.py` (توليف جيبي)، فلا ترخيص خارجي عليها.
