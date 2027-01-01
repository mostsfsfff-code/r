import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';

/// The head of the Mushaf tab (0.9.14): the app's mark and name, a greeting that fits ONE line, and the night-mode switch, on the emerald plate with a gold keyline and rounded foot.
/// (Before: a lens-shaped cartouche whose title was unreadable, a greeting wrapped over two lines, and four unlabeled icons.)
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.greeting, required this.detail, required this.actions});

  final String greeting;
  final String detail;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final double top = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.windowTop, MushafPalette.windowBottom]),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
          border: const Border(bottom: BorderSide(color: MushafPalette.gold, width: 2)),
          boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 5))],
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, top + 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const _Brand(),
                  const Spacer(),
                  ...actions,
                ],
              ),
              const SizedBox(height: 14),
              Text(greeting, style: const TextStyle(fontFamily: 'Amiri', fontSize: 30, height: 1.15, fontWeight: FontWeight.w700, color: MushafPalette.white)),
              const SizedBox(height: 2),
              Text(detail, style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, height: 1.4, color: MushafPalette.goldLight.withValues(alpha: 0.95))),
            ],
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.goldFoilHi, MushafPalette.gold]),
            border: Border.all(color: MushafPalette.goldLight, width: 1.2),
          ),
          child: const Icon(Icons.menu_book_rounded, color: MushafPalette.greenDeep, size: 24),
        ),
        const SizedBox(width: 10),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('رفيق', style: TextStyle(fontFamily: 'Amiri', fontSize: 24, height: 1.1, fontWeight: FontWeight.w700, color: MushafPalette.white)),
            Text('المصحف الشريف', style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, height: 1.3, color: MushafPalette.goldLight)),
          ],
        ),
      ],
    );
  }
}

/// A round tool button on the emerald plate.
class HomeRoundButton extends StatelessWidget {
  const HomeRoundButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.13),
        shape: CircleBorder(side: BorderSide(color: MushafPalette.goldLight.withValues(alpha: 0.4))),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(width: 42, height: 42, child: Icon(icon, color: MushafPalette.goldLight, size: 22)),
        ),
      ),
    );
  }
}

/// "Continue reading": an emerald plate with a gold keyline, drawn with a [DecoratedBox] (an [Ink] under the opaque parchment was hidden by it, which is why the old card showed white text on cream).
class HomeResumeCard extends StatelessWidget {
  const HomeResumeCard({super.key, required this.caption, required this.title, required this.page, required this.onTap});

  final String caption;
  final String title;
  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: <Color>[MushafPalette.windowBottom, MushafPalette.windowTop]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: MushafPalette.gold, width: 1.6),
            boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 10, offset: const Offset(0, 4))],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Row(
              children: <Widget>[
                AyahRosette(label: toArabicDigits(page), height: 58, wide: page > 99),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(caption, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, fontWeight: FontWeight.w700, color: MushafPalette.goldLight)),
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Amiri', fontSize: 27, height: 1.25, fontWeight: FontWeight.w700, color: MushafPalette.white)),
                      Text('الصفحة ${toArabicDigits(page)} من ٦٠٤', style: TextStyle(fontFamily: 'Tajawal', fontSize: 12, color: MushafPalette.white.withValues(alpha: 0.75))),
                    ],
                  ),
                ),
                Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: MushafPalette.gold),
                  child: const Icon(Icons.chevron_left_rounded, color: MushafPalette.greenDeep, size: 28),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The three things the app does besides reading, as labelled tiles (they were four unlabelled icons in the header).
class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key, required this.onMemorize, required this.onMistakes, required this.onAccuracy});

  final VoidCallback onMemorize;
  final VoidCallback onMistakes;
  final VoidCallback onAccuracy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      // in a scrolling list a stretched row has no height of its own: without this it broke the layout and hid every surah below
      child: IntrinsicHeight(child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: _Tile(icon: Icons.school_rounded, label: 'هيا نحفظ', hint: 'سمّع وصحّح', onTap: onMemorize)),
          const SizedBox(width: 10),
          Expanded(child: _Tile(icon: Icons.fact_check_outlined, label: 'سجل أخطائي', hint: 'راجع ما أخطأتَ فيه', onTap: onMistakes)),
          const SizedBox(width: 10),
          Expanded(child: _Tile(icon: Icons.verified_outlined, label: 'دقة التصحيح', hint: 'كيف يحكم التطبيق', onTap: onAccuracy)),
        ],
      )),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.hint, required this.onTap});

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: MushafPalette.paperCard.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.45), width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.greenMid, MushafPalette.greenDeep]),
                    border: Border.all(color: MushafPalette.gold, width: 1.2),
                  ),
                  child: Icon(icon, color: MushafPalette.goldLight, size: 24),
                ),
                const SizedBox(height: 8),
                Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w800, color: MushafPalette.ink)),
                const SizedBox(height: 1),
                Text(hint, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Tajawal', fontSize: 11, height: 1.3, color: MushafPalette.mutedInk)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
