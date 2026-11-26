import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio_engine/engine_providers.dart';
import '../../../core/audio_engine/scoring/quality.dart';
import '../../../core/tajweed/arabic_text.dart';
import '../../../core/theme/rafiq_colors.dart';
import '../../../core/theme/rafiq_typography.dart';
import '../../../core/theme/technical_details.dart';

/// 40 dp gold drag handle used by every bottom sheet.
class GoldSheetHandle extends StatelessWidget {
  const GoldSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(top: 12, bottom: 16),
        decoration: BoxDecoration(
          color: RafiqColors.goldPrimary,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// «عن دقة التصحيح»: three metric cards (input quality, response speed, verdict delay) and the honest
/// limits of the model. Technical text lives only in the collapsible LTR box.
void showAccuracySheet(BuildContext context) {
  final Map<String, Object?> perf = ProviderScope.containerOf(context).read(muaalemEngineProvider).lastPerf;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: RafiqColors.surfaceCard,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: _AccuracyBody(perf: perf),
          ),
        ),
      );
    },
  );
}

class _AccuracyBody extends StatelessWidget {
  const _AccuracyBody({required this.perf});

  final Map<String, Object?> perf;

  static const List<String> _bullets = <String>[
    'يقارن التطبيق ما سمعه بمرجع النطق للآية ويلوّن كل كلمة: أخضر = لم يُرصد فرق، أحمر = رُصد فرق مؤكَّد مع بيان الحرف والمطلوب وما سُمع. لا يعرض التطبيق «غير حاسم»: ما لم يستطع النموذج الحكم عليه بيقين يُعدّ صحيحًا.',
    'لا يلتقط التطبيق كل خطأ، وقد يُنبّه أحياناً على كلمة صحيحة. الحدود الحالية مبدئية وضُبطت على تسجيلين فقط.',
    'النموذج دُرّب على قراءات رجال بالغين متقنين برواية حفص فقط، وقد تقلّ دقته مع الأصوات النسائية وأصوات الأطفال.',
    'أضعف ما يلتقطه: الإخفاء ومقادير المدّ الدقيقة، ولا يحكم على حركة غابت وسط الكلمة ولا على التشديد/الإدغام الضعيف لأن النموذج لا يميّزهما بثقة. وفي الأماكن الصاخبة تُخفَّض الأخطاء إلى «غير حاسم».',
    'التصحيح الآلي لا يغني عن معلّم متقن. يعمل كله على جهازك بلا إنترنت.',
  ];

  @override
  Widget build(BuildContext context) {
    final double? snr = (perf['snrDb'] as num?)?.toDouble();
    final num? infer = perf['inferMsMean'] as num?;
    final num? lag = perf['lagMsMax'] as num?;
    String snrLabel = '—';
    Color snrColor = RafiqColors.textMuted;
    if (snr != null) {
      if (snr >= 30) {
        snrLabel = 'ممتاز';
        snrColor = RafiqColors.wordCorrectText;
      } else if (snr >= kCapBelowDb) {
        snrLabel = 'مقبول';
        snrColor = RafiqColors.wordUncertainText;
      } else {
        snrLabel = 'ضوضاء';
        snrColor = RafiqColors.wordErrorText;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const GoldSheetHandle(),
        const Center(child: Text('عن دقة التصحيح', style: RafiqText.display)),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: _MetricCard(
                title: 'نقاء الصوت',
                value: snr == null ? '—' : '${toArabicDigits(snr.round())} ديسيبل',
                badge: snrLabel,
                badgeColor: snrColor,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricCard(
                title: 'سرعة الاستجابة',
                value: infer == null ? '—' : '${toArabicDigits(infer.round())} م.ث',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricCard(
                title: 'تأخير الحكم',
                value: lag == null ? '—' : '${toArabicDigits(lag.round())} م.ث',
              ),
            ),
          ],
        ),
        if (perf['chunkLevel'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'مستوى المقاطع ${perf['chunkLevel']} • قياس الجهاز ${perf['rho']}\nخيوط النموذج ${perf['ortThreads']} • XNNPACK ${perf['xnnpack'] == true ? 'نعم' : 'لا'} • نافذة حية ${perf['liveWindowS']} ث\nسرعة القراءة ${perf['realRate']} صوت/ث • ${perf['hadrMode'] == true ? 'وضع الحدر: تُرصد الحروف والكلمات فقط' : 'الوضع الكامل'}',
              style: RafiqText.secondary.copyWith(fontSize: 12.5),
            ),
          ),
        const SizedBox(height: 16),
        for (final String b in _bullets)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('◆', style: TextStyle(fontSize: 8, color: RafiqColors.goldPrimary)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(b, style: RafiqText.secondary.copyWith(fontSize: 14.5, height: 1.7))),
              ],
            ),
          ),
        TechnicalDetails(
          details: 'Model: tajweed-v2 student (Whisper-base encoder, int8 ONNX), distilled from Muaalem\nLicense: Apache-2.0 per the model card; see NOTICE.md\n'
              'Runs on-device, no network.\n'
              '${perf['diag'] is String && (perf['diag']! as String).isNotEmpty ? '\n-- evidence --\n${perf['diag']}' : ''}',
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.title, required this.value, this.badge, this.badgeColor});

  final String title;
  final String value;
  final String? badge;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: RafiqColors.bgDeepEmerald,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: RafiqColors.goldHairline),
      ),
      child: Column(
        children: <Widget>[
          Text(title, textAlign: TextAlign.center, maxLines: 1, style: RafiqText.caption.copyWith(fontSize: 12)),
          const SizedBox(height: 6),
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: RafiqText.body.copyWith(fontWeight: FontWeight.w700, color: RafiqColors.goldDeep),
          ),
          if (badge != null) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: badgeColor!.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(badge!, style: RafiqText.caption.copyWith(fontSize: 12, color: badgeColor)),
            ),
          ],
        ],
      ),
    );
  }
}
