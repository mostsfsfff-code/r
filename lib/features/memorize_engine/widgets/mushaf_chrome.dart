import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/animated_widgets.dart';
import '../../../core/theme/mushaf_ornaments.dart';
import '../../../core/theme/mushaf_palette.dart';
import '../recitation_session_controller.dart';
import 'recitation_widgets.dart';

/// The bound head of a screen: a flat ink-green plate edged by a gold double rule, with the surah title in an illuminated
/// cartouche between the back arrow and the tools, and a line of text under it.
class MushafHeader extends StatelessWidget {
  const MushafHeader({
    super.key,
    required this.surahName,
    this.bannerPrefix = 'سورة ',
    required this.subtitle,
    this.onBack,
    required this.actions,
  });

  final String surahName;
  final String bannerPrefix;
  final String subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final double top = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.greenDeep, MushafPalette.greenMid]),
        ),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(8, top + 8, 8, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      if (onBack != null) IconButton(tooltip: 'رجوع', onPressed: onBack, icon: const Icon(Icons.arrow_forward_rounded, color: MushafPalette.white, size: 28)) else const SizedBox(width: 12),
                      Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: SurahTitleBand(name: surahName, prefix: bannerPrefix, height: 46))),
                      Row(mainAxisSize: MainAxisSize.min, children: actions),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: MushafPalette.goldLight.withValues(alpha: 0.92), fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const Positioned(left: 0, right: 0, bottom: 0, height: 5, child: CustomPaint(painter: MushafDoubleRulePainter(fromTop: false))),
          ],
        ),
      ),
    );
  }
}

class MushafHeaderAction extends StatelessWidget {
  const MushafHeaderAction({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(tooltip: tooltip, onPressed: onPressed, icon: Icon(icon, color: MushafPalette.gold, size: 26), visualDensity: VisualDensity.compact);
  }
}

/// Parchment page background.
class MushafPaper extends StatelessWidget {
  const MushafPaper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.paperTop, MushafPalette.paperBottom]),
      ),
      child: child,
    );
  }
}

/// The line at the top of a printed page: basmala on the right, the surah name on the left.
class MushafPageHeader extends StatelessWidget {
  const MushafPageHeader({super.key, required this.surahName, required this.showBasmala});

  final String surahName;
  final bool showBasmala;

  @override
  Widget build(BuildContext context) {
    const TextStyle s = TextStyle(fontFamily: 'AmiriQuran', fontSize: 19, color: MushafPalette.ink, height: 1.6);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(showBasmala ? 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ' : '', style: s),
          Text('سُورَةُ $surahName', style: s),
        ],
      ),
    );
  }
}

/// The emerald dock frame (curved top) around any content, e.g. the two start buttons of the reader.
class MushafDockShell extends StatelessWidget {
  const MushafDockShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.greenMid, MushafPalette.greenDeep]),
      ),
      child: Stack(
        children: <Widget>[
          Padding(padding: EdgeInsets.fromLTRB(14, 16, 14, 12 + MediaQuery.of(context).padding.bottom), child: child),
          const Positioned(left: 0, right: 0, top: 0, height: 5, child: CustomPaint(painter: MushafDoubleRulePainter(fromTop: true))),
        ],
      ),
    );
  }
}

/// Emerald dock with a curved top edge: status pill, the gold mic, and the live-listening pill.
class MushafDock extends StatelessWidget {
  const MushafDock({super.key, required this.controller});

  final RecitationSessionController controller;

  @override
  Widget build(BuildContext context) {
    final RecitationSessionController c = controller;
    final bool processing = c.busy && !c.listening;
    final double bottom = MediaQuery.of(context).padding.bottom;
    final double? snr = (c.livePerf['snrDb'] as num?)?.toDouble();
    Color? dot;
    if (c.listening && snr != null) {
      dot = snr >= 18 ? MushafPalette.correct : (snr >= 8 ? MushafPalette.doubt : MushafPalette.wrong);
    }
    final List<double> idle = List<double>.filled(9, 0.14);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.greenMid, MushafPalette.greenDeep]),
      ),
      child: Stack(
        children: <Widget>[
          const Positioned(left: 0, right: 0, top: 0, height: 5, child: CustomPaint(painter: MushafDoubleRulePainter(fromTop: true))),
          Container(
        padding: EdgeInsets.fromLTRB(10, 14, 10, 10 + bottom),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: <Widget>[
              _Pill(
                icon: c.engineAvailable ? Icons.check_circle_rounded : Icons.mic_off_rounded,
                iconColor: c.engineAvailable ? MushafPalette.okGlow : MushafPalette.doubt,
                label: !c.engineAvailable ? 'الرصد غير متاح' : (c.hadrEnabled ? 'الرصد نشط • حدر' : 'الرصد نشط'),
              ),
              Expanded(child: SizedBox(height: 30, child: LiveWaveform(levels: c.listening ? c.levels : idle, color: MushafPalette.gold))),
              MicPulseButton(
                listening: c.listening,
                enabled: !c.busy,
                busy: processing,
                dotColor: dot,
                onPressed: c.toggleListening,
                tooltip: c.listening ? 'إيقاف' : 'ابدأ الاستماع',
                size: 68,
              ),
              Expanded(child: SizedBox(height: 30, child: LiveWaveform(levels: c.listening ? c.levels.reversed.toList() : idle, color: MushafPalette.gold))),
              _Pill(
                icon: c.listening ? Icons.equalizer_rounded : (processing ? Icons.hourglass_top_rounded : Icons.touch_app_rounded),
                iconColor: MushafPalette.gold,
                label: processing ? 'لحظة…' : (c.listening ? 'يستمع الآن' : 'اضغط للبدء'),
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

/// A clear, labelled action of the bottom bar: an icon over a short word, in a rounded gold-edged button. [active] = switched on
/// (gold fill, green ink), so the state is readable at a glance.
class DockAction extends StatelessWidget {
  const DockAction({super.key, required this.icon, required this.label, required this.onTap, this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final Color ink = active ? MushafPalette.greenDeep : MushafPalette.goldLight;
    final Color text = active ? MushafPalette.greenDeep : MushafPalette.white;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: Material(
        color: active ? MushafPalette.gold : MushafPalette.shade.withValues(alpha: 0.28),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: MushafPalette.gold.withValues(alpha: active ? 1 : 0.8), width: 1.3)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: SizedBox(
            width: 68,
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 25, color: onTap == null ? ink.withValues(alpha: 0.45) : ink),
                const SizedBox(height: 2),
                Text(label, maxLines: 1, style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, height: 1.1, fontWeight: FontWeight.w800, color: onTap == null ? text.withValues(alpha: 0.45) : text)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The slim dock content of the reader frame: [leading] action, wave, the gold mic with its word under it, wave, [trailing] action.
/// The frame (MushafReaderFrame) draws the emerald bar around it and floats the notes.
class MushafMiniDock extends StatelessWidget {
  const MushafMiniDock({super.key, required this.controller, this.leading, this.trailing});

  final RecitationSessionController controller;

  /// Shown at the start (right) side and at the end (left) side; an empty space keeps the mic centred when null.
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final RecitationSessionController c = controller;
    final bool processing = c.busy && !c.listening;
    final double? snr = (c.livePerf['snrDb'] as num?)?.toDouble();
    Color? dot;
    if (c.listening && snr != null) {
      dot = snr >= 18 ? MushafPalette.correct : (snr >= 8 ? MushafPalette.doubt : MushafPalette.wrong);
    }
    final List<double> idle = List<double>.filled(9, 0.14);
    final String micWord = processing ? 'لحظة…' : (c.listening ? 'إيقاف' : 'ابدأ القراءة');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        children: <Widget>[
          leading ?? const SizedBox(width: 68),
          Expanded(child: SizedBox(height: 24, child: LiveWaveform(levels: c.listening ? c.levels : idle, color: MushafPalette.gold))),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              MicPulseButton(
                listening: c.listening,
                enabled: !c.busy,
                busy: processing,
                dotColor: dot,
                onPressed: c.toggleListening,
                tooltip: c.listening ? 'إيقاف' : 'ابدأ الاستماع',
                size: 50,
              ),
              Text(micWord, maxLines: 1, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12, height: 1.2, fontWeight: FontWeight.w800, color: MushafPalette.goldLight)),
            ],
          ),
          Expanded(child: SizedBox(height: 24, child: LiveWaveform(levels: c.listening ? c.levels.reversed.toList() : idle, color: MushafPalette.gold))),
          trailing ?? const SizedBox(width: 68),
        ],
      ),
    );
  }
}

/// Shows [child] for [duration] after it first appears (or as soon as [noteKey] changes), then fades it away: a hint is a hint, it
/// must not sit on the page for ever.
class TimedNote extends StatefulWidget {
  const TimedNote({super.key, required this.noteKey, required this.child, this.duration = const Duration(seconds: 6)});

  final String noteKey;
  final Widget child;
  final Duration duration;

  @override
  State<TimedNote> createState() => _TimedNoteState();
}

class _TimedNoteState extends State<TimedNote> {
  Timer? _timer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(TimedNote oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteKey != widget.noteKey) {
      _visible = true;
      _arm();
    }
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(widget.duration, () {
      if (mounted) {
        setState(() => _visible = false);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(opacity: _visible ? 1 : 0, duration: const Duration(milliseconds: 320), curve: Curves.easeOut, child: widget.child);
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.iconColor, required this.label, this.compact = false});

  final IconData icon;
  final Color iconColor;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxWidth: compact ? 104 : 118),
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 9, vertical: compact ? 6 : 9),
      decoration: BoxDecoration(
        color: MushafPalette.shade.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: MushafPalette.gold.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: <Widget>[
          Icon(icon, color: iconColor, size: compact ? 16 : 19),
          const SizedBox(width: 5),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Tajawal', fontSize: compact ? 11.5 : 12.5, color: MushafPalette.white, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

/// Tools sheet: the two judging switches, kept off the reading page.
void showRecitationSettings(BuildContext context, RecitationSessionController controller) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: MushafPalette.paperTop,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (BuildContext sheetContext) {
      return AnimatedBuilder(
        animation: controller,
        builder: (BuildContext context, Widget? _) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Center(child: Container(width: 44, height: 4, decoration: BoxDecoration(color: MushafPalette.goldDark.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(4)))),
                  const SizedBox(height: 14),
                  const Text('إعدادات التلاوة', style: TextStyle(fontFamily: 'Amiri', fontSize: 24, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: MushafPalette.greenMid,
                    value: controller.tajweedEnabled,
                    onChanged: controller.setTajweedEnabled,
                    title: const Text('رصد أحكام التجويد', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, color: MushafPalette.ink)),
                    subtitle: Text(controller.tajweedEnabled ? 'مفعّل: الحروف والحركات والأحكام' : 'متوقف: الحروف والحركات فقط', style: const TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: MushafPalette.greenMid,
                    value: controller.hadrEnabled,
                    onChanged: controller.setHadrEnabled,
                    title: const Text('حدر', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, color: MushafPalette.ink)),
                    subtitle: Text(controller.hadrEnabled ? 'مفعّل: تُرصد الحروف والكلمات فقط (حذف وتكرار وإبدال)' : 'للقراءة السريعة جدًا. متوقف: الوضع العادي', style: const TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: MushafPalette.greenMid,
                    value: controller.sfxEnabled,
                    onChanged: controller.setSfxEnabled,
                    title: const Text('أصوات التطبيق', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, color: MushafPalette.ink)),
                    subtitle: Text(controller.sfxEnabled ? 'مفعّلة: صوت للميكروفون وصوت عند الخطأ (أخطاء التجويد صامتة)' : 'متوقفة: لا أصوات', style: const TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
