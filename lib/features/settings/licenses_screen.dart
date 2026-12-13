import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/rafiq_background.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_loader.dart';

/// "المصادر والتراخيص": the only place in the app that shows copyright notices (never on the Quran pages).
/// Every text is read from the bundled files in `assets/licenses/`, so it works offline and is shown unchanged.
class LicensesScreen extends StatelessWidget {
  const LicensesScreen({super.key});

  static const String tanzilNoticeAsset = 'assets/licenses/Tanzil-NOTICE.txt';
  static const String amiriLicenseAsset = 'assets/licenses/Amiri-OFL.txt';
  static const String tajawalLicenseAsset = 'assets/licenses/Tajawal-OFL.txt';
  static const String kfgqpcLicenseAsset = 'assets/licenses/KFGQPC-UthmanicHafs-LICENSE.txt';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المصادر والتراخيص')),
      body: RafiqBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: const <Widget>[
            _Heading('نص القرآن الكريم'),
            _AssetNoticeCard(
              asset: tanzilNoticeAsset,
              caption: 'المصدر: مشروع تنزيل (Tanzil).',
              links: <_LinkLine>[
                _LinkLine('المصدر', 'https://tanzil.net'),
                _LinkLine('التحديثات', 'https://tanzil.net/updates/'),
              ],
            ),
            SizedBox(height: 26),
            _Heading('الخطوط'),
            _FontCard(
              name: 'KFGQPC Uthmanic Script HAFS (3.0)',
              role: 'خط نص المصحف ونصّه المطبوع (مصحف المدينة)',
              copyright: 'Copyright (c) 2010 King Fahd Glorious Quran Printing Complex (KFGQPC), Al-Madinah Al-Munawwarah.',
              asset: kfgqpcLicenseAsset,
              titleForFullText: 'رخصة مجمع الملك فهد الكاملة',
            ),
            SizedBox(height: 12),
            _FontCard(
              name: 'Amiri · Amiri Quran',
              role: 'خط العناوين ورموز الأصوات',
              copyright: 'Copyright 2010-2022 The Amiri Project Authors (https://github.com/aliftype/amiri).',
              asset: amiriLicenseAsset,
              titleForFullText: 'ترخيص Amiri الكامل',
            ),
            SizedBox(height: 12),
            _FontCard(
              name: 'Tajawal',
              role: 'خط واجهة التطبيق',
              copyright: 'Copyright 2018 Boutros International. (http://www.boutrosfonts.com)',
              asset: tajawalLicenseAsset,
              titleForFullText: 'ترخيص Tajawal الكامل',
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(
        children: <Widget>[
          Container(width: 3, height: 18, decoration: BoxDecoration(color: RafiqColors.goldPrimary, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Text(text, style: TextStyle(fontFamily: 'Amiri', fontSize: 22, fontWeight: FontWeight.w700, color: RafiqColors.goldHeadingSolid)),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: RafiqColors.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: RafiqColors.goldHairline),
      ),
      child: child,
    );
  }
}

/// English legal text: left-to-right, selectable, in the UI font (Tajawal has the Latin letters).
class _LegalText extends StatelessWidget {
  const _LegalText(this.text, {this.size = 13});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SelectableText(
        text,
        textAlign: TextAlign.left,
        style: TextStyle(fontFamily: 'Tajawal', fontSize: size, height: 1.6, color: RafiqColors.textSecondary),
      ),
    );
  }
}

class _LinkLine {
  const _LinkLine(this.label, this.url);

  final String label;
  final String url;
}

/// A notice card whose text is the bundled file, shown in full and unchanged.
class _AssetNoticeCard extends StatefulWidget {
  const _AssetNoticeCard({required this.asset, required this.caption, required this.links});

  final String asset;
  final String caption;
  final List<_LinkLine> links;

  @override
  State<_AssetNoticeCard> createState() => _AssetNoticeCardState();
}

class _AssetNoticeCardState extends State<_AssetNoticeCard> {
  late final Future<String> _text = rootBundle.loadString(widget.asset);

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('نُسخ الرابط: $url')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(widget.caption, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, height: 1.6, color: RafiqColors.textPrimary)),
          const SizedBox(height: 12),
          Divider(height: 1, color: RafiqColors.goldHairline),
          const SizedBox(height: 12),
          FutureBuilder<String>(
            future: _text,
            builder: (BuildContext context, AsyncSnapshot<String> snap) {
              if (snap.hasError) {
                return Text('تعذّر تحميل الإشعار.', style: TextStyle(color: RafiqColors.wordErrorText));
              }
              if (!snap.hasData) {
                return const SizedBox(height: 120);
              }
              return _LegalText(snap.data!);
            },
          ),
          const SizedBox(height: 8),
          for (final _LinkLine l in widget.links)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _copy(l.url),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.copy_rounded, size: 16, color: RafiqColors.goldPrimary),
                    const SizedBox(width: 8),
                    Text('${l.label}: ', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: RafiqColors.textMuted)),
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(l.url, textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: RafiqColors.goldDeep)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FontCard extends StatelessWidget {
  const _FontCard({required this.name, required this.role, required this.copyright, required this.asset, required this.titleForFullText});

  final String name;
  final String role;
  final String copyright;
  final String asset;
  final String titleForFullText;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(name, textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w800, color: RafiqColors.textPrimary)),
                ),
              ),
              Text(role, style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: RafiqColors.textMuted)),
            ],
          ),
          const SizedBox(height: 10),
          _LegalText(copyright),
          const SizedBox(height: 4),
          const _LegalText('Licensed under the SIL Open Font License, Version 1.1.'),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: RafiqColors.goldPrimary, padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (BuildContext _) => FullLicenseScreen(title: titleForFullText, asset: asset)),
              ),
              icon: const Icon(Icons.article_outlined, size: 18),
              label: const Text('عرض الرخصة كاملة', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a bundled license file completely and unchanged.
class FullLicenseScreen extends StatefulWidget {
  const FullLicenseScreen({super.key, required this.title, required this.asset});

  final String title;
  final String asset;

  @override
  State<FullLicenseScreen> createState() => _FullLicenseScreenState();
}

class _FullLicenseScreenState extends State<FullLicenseScreen> {
  late final Future<String> _text = rootBundle.loadString(widget.asset);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: RafiqBackground(
        child: FutureBuilder<String>(
          future: _text,
          builder: (BuildContext context, AsyncSnapshot<String> snap) {
            if (snap.hasError) {
              return const Center(child: Text('تعذّر تحميل الرخصة.'));
            }
            if (!snap.hasData) {
              return const Center(child: RafiqLoader());
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
              child: _LegalText(snap.data!, size: 12.5),
            );
          },
        ),
      ),
    );
  }
}
