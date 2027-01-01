import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../../core/profile/reader_prefs.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/dark_mode.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';

/// Height of the slim top bar (below the status bar) and of the slim bottom bar (above the navigation area). They are
/// constants shared by every screen that uses the frame, so the page box is the same on the reading and the recitation page.
const double kReaderTopBar = 48;
const double kReaderBottomBar = 80;

/// Builds the mushaf pages for the reader's current text size.
typedef MushafPageBuilder = Widget Function(BuildContext context, double fontScale);

/// One entry of the "more" menu of the top bar.
class MushafMenuEntry {
  const MushafMenuEntry({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// The frame shared by the reading page and the recitation page. The mushaf page fills the WHOLE screen and its box never
/// changes: the slim top bar and the slim bottom bar are laid OVER the page with a half-transparent background, and ONE
/// short tap anywhere on the page hides both bars or brings them back without moving a single pixel of the page. Because
/// both pages use this frame (same text size from the "حجم الخط" button), the page box is identical and so is the layout.
class MushafReaderFrame extends StatefulWidget {
  const MushafReaderFrame({
    super.key,
    required this.title,
    required this.subtitle,
    required this.pageBuilder,
    required this.bottom,
    this.onBack,
    this.actions = const <Widget>[],
    this.floatingNote,
    this.textSize = false,
  });

  /// Show the text-size control: only where the words are re-poured (the focus view). A printed page has one size.
  final bool textSize;

  final String title;
  final String subtitle;
  final VoidCallback? onBack;

  /// Icons at the left end of the top bar (the text-size button is always added before them).
  final List<Widget> actions;
  final MushafPageBuilder pageBuilder;

  /// Content of the bottom bar ([kReaderBottomBar] high, without the system navigation area).
  final Widget bottom;

  /// A short note (hint, verdict, error) floated over the foot of the page, above the bottom bar when it is shown.
  final Widget? floatingNote;

  @override
  State<MushafReaderFrame> createState() => _MushafReaderFrameState();
}

class _MushafReaderFrameState extends State<MushafReaderFrame> {
  static const Duration _anim = Duration(milliseconds: 260);

  /// Opacity of the two bars: the page stays readable through them.
  static const double _barAlpha = 0.66;

  /// Reader frames alive (the recitation page opens over the reading page).
  static int _open = 0;

  bool _chrome = true;
  bool _sizeOpen = false;

  // The largest system insets ever seen: they stay when the status / navigation bars hide, so the page never jumps.
  double _safeTop = 0;
  double _safeBottom = 0;
  Orientation? _orientation;

  /// Phone on its side: slimmer bars, which also leave as soon as the page is scrolled.
  bool _compact = false;
  double get _barTop => _compact ? 36 : kReaderTopBar;
  double get _barBottom => _compact ? 54 : kReaderBottomBar;

  void _setChrome(bool show) {
    setState(() => _chrome = show);
  }

  bool _onScroll(UserScrollNotification n) {
    if (_compact && _chrome && n.metrics.axis == Axis.vertical && n.direction != ScrollDirection.idle) {
      _setChrome(false);
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    unawaited(ReaderPrefs.load());
    // Android's own bars stay hidden for as long as a mushaf page is open: showing and hiding them on every tap resized the
    // page and pushed it sideways. (A swipe from the edge still brings them up for a moment, over the page.)
    _open++;
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  @override
  void dispose() {
    if (--_open == 0) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  void _onPageTap() {
    if (_sizeOpen) {
      setState(() => _sizeOpen = false);
      return;
    }
    _setChrome(!_chrome);
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    if (_orientation != mq.orientation) {
      // the insets of the other orientation do not apply to this one
      _orientation = mq.orientation;
      _safeTop = 0;
      _safeBottom = 0;
    }
    _compact = mq.orientation == Orientation.landscape && mq.size.height < 600;
    _safeTop = _compact ? 0 : math.max(_safeTop, mq.padding.top);
    _safeBottom = _compact ? 0 : math.max(_safeBottom, mq.padding.bottom);
    // The page box: the SAME in both states (bars shown or hidden). The bars float over it, they never push it.
    final double topPad = _safeTop * 0.6 + 4;
    final double bottomPad = _safeBottom * 0.5 + 4;
    final double noteBottom = (_chrome ? _safeBottom + _barBottom : bottomPad) + 8;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (_chrome || AppDarkMode.isDark) ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(child: MushafPaper(child: SizedBox.expand())),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _onPageTap,
              child: Padding(
                padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
                child: NotificationListener<UserScrollNotification>(
                  onNotification: _onScroll,
                  child: ValueListenableBuilder<double>(
                    valueListenable: ReaderPrefs.fontScale,
                    builder: (BuildContext context, double scale, Widget? _) => widget.pageBuilder(context, scale),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_chrome,
              child: AnimatedSlide(
                duration: _anim,
                curve: Curves.easeOutCubic,
                offset: _chrome ? Offset.zero : const Offset(0, -1),
                child: AnimatedOpacity(duration: _anim, curve: Curves.easeOut, opacity: _chrome ? 1 : 0, child: _topBar()),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_chrome,
              child: AnimatedSlide(
                duration: _anim,
                curve: Curves.easeOutCubic,
                offset: _chrome ? Offset.zero : const Offset(0, 1),
                child: AnimatedOpacity(duration: _anim, curve: Curves.easeOut, opacity: _chrome ? 1 : 0, child: _bottomBar()),
              ),
            ),
          ),
          if (_chrome && _sizeOpen)
            Positioned(
              top: _safeTop + _barTop + 8,
              left: 12,
              right: 12,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: const _EnterPop(child: _SizePanel())),
              ),
            ),
          if (widget.floatingNote != null)
            AnimatedPositioned(
              duration: _anim,
              curve: Curves.easeOutCubic,
              bottom: noteBottom,
              left: 14,
              right: 14,
              child: IgnorePointer(child: Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[Flexible(child: widget.floatingNote!)])),
            ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return SizedBox(
      height: _safeTop + _barTop,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[MushafPalette.windowTop.withValues(alpha: _barAlpha + 0.1), MushafPalette.windowBottom.withValues(alpha: _barAlpha - 0.08)],
                ),
              ),
            ),
          ),
          const Positioned(left: 0, right: 0, bottom: 0, height: 5, child: CustomPaint(painter: MushafDoubleRulePainter(fromTop: false))),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(top: _safeTop, bottom: 3),
              child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                children: <Widget>[
                  if (widget.onBack != null) MushafBarAction(icon: Icons.arrow_forward_rounded, tooltip: 'رجوع', color: MushafPalette.white, onPressed: widget.onBack!) else const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_compact ? 'سورة ${widget.title} • ${widget.subtitle}' : 'سورة ${widget.title}', maxLines: 1, style: const TextStyle(fontFamily: 'Amiri', fontSize: 21, height: 1.12, fontWeight: FontWeight.w700, color: MushafPalette.goldLight)),
                        ),
                        if (!_compact) FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(widget.subtitle, maxLines: 1, style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, height: 1.2, fontWeight: FontWeight.w600, color: MushafPalette.goldLight.withValues(alpha: 0.82))),
                        ),
                      ],
                    ),
                  ),
                  if (widget.textSize) MushafBarAction(
                    icon: Icons.text_fields_rounded,
                    tooltip: 'حجم الخط',
                    active: _sizeOpen,
                    onPressed: () => setState(() => _sizeOpen = !_sizeOpen),
                  ),
                  MushafBarAction(
                    icon: AppDarkMode.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    tooltip: AppDarkMode.isDark ? 'الوضع النهاري' : 'الوضع الليلي',
                    onPressed: AppDarkMode.toggle,
                  ),
                  ...widget.actions,
                  const SizedBox(width: 4),
                ],
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    return SizedBox(
      height: _safeBottom + _barBottom,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[MushafPalette.windowBottom.withValues(alpha: _barAlpha - 0.08), MushafPalette.windowTop.withValues(alpha: _barAlpha + 0.1)],
                ),
              ),
            ),
          ),
          const Positioned(left: 0, right: 0, top: 0, height: 5, child: CustomPaint(painter: MushafDoubleRulePainter(fromTop: true))),
          Positioned.fill(child: Padding(padding: EdgeInsets.fromLTRB(10, 3, 10, _safeBottom), child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              if (!_compact) {
                return widget.bottom;
              }
              // the same controls, drawn smaller
              final double k = box.maxHeight / (kReaderBottomBar - 3);
              return FittedBox(child: SizedBox(width: box.maxWidth / k, height: kReaderBottomBar - 3, child: widget.bottom));
            },
          ))),
        ],
      ),
    );
  }
}

/// Pops its child in once (a short fade and a gentle scale), used by the floating panels.
class _EnterPop extends StatelessWidget {
  const _EnterPop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double t, Widget? c) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.94 + 0.06 * t, alignment: Alignment.topCenter, child: c),
      ),
      child: child,
    );
  }
}

/// A compact icon of the top bar (38 x 40, 22 dp icon).
class MushafBarAction extends StatelessWidget {
  const MushafBarAction({super.key, required this.icon, required this.tooltip, required this.onPressed, this.color = MushafPalette.gold, this.active = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 38, height: 40),
      visualDensity: VisualDensity.compact,
      style: active ? IconButton.styleFrom(backgroundColor: MushafPalette.gold.withValues(alpha: 0.22)) : null,
      icon: Icon(icon, color: color, size: 22),
    );
  }
}

/// The "more" icon (three dots) that gathers the rarely used tools of the top bar in one small menu.
class MushafBarMenu extends StatelessWidget {
  const MushafBarMenu({super.key, required this.entries});

  final List<MushafMenuEntry> entries;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: 'المزيد',
      padding: EdgeInsets.zero,
      color: MushafPalette.paperTop,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: MushafPalette.goldDark)),
      icon: const Icon(Icons.more_vert_rounded, color: MushafPalette.gold, size: 22),
      constraints: const BoxConstraints(minWidth: 190),
      onSelected: (int i) => entries[i].onTap(),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
        for (int i = 0; i < entries.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 44,
            child: Row(
              children: <Widget>[
                Icon(entries[i].icon, size: 20, color: MushafPalette.greenMid),
                const SizedBox(width: 12),
                Expanded(child: Text(entries[i].label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, fontWeight: FontWeight.w700, color: MushafPalette.ink))),
              ],
            ),
          ),
      ],
    );
  }
}

/// Floating text-size control: a big "-" and a big "+" around the current percentage (the default size is 100%). The page behind
/// it changes at once; the choice is saved and used by both the reading page and the recitation page.
class _SizePanel extends StatelessWidget {
  const _SizePanel();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: MushafPalette.paperTop,
      elevation: 8,
      shadowColor: MushafPalette.shade,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: MushafPalette.goldDark, width: 1.2)),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: ValueListenableBuilder<double>(
            valueListenable: ReaderPrefs.fontScale,
            builder: (BuildContext context, double v, Widget? _) {
              final bool atMin = v <= ReaderPrefs.minScale + 0.001;
              final bool atMax = v >= ReaderPrefs.maxScale - 0.001;
              return Row(
                children: <Widget>[
                  _StepButton(icon: Icons.add_rounded, tooltip: 'تكبير الخط', onTap: atMax ? null : () => _bump(ReaderPrefs.step)),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text('${toArabicDigits(ReaderPrefs.percentOf(v))}٪', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 20, height: 1.1, fontWeight: FontWeight.w800, color: MushafPalette.heading)),
                        Text('حجم الخط', style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, color: MushafPalette.mutedInk)),
                      ],
                    ),
                  ),
                  _StepButton(icon: Icons.remove_rounded, tooltip: 'تصغير الخط', onTap: atMin ? null : () => _bump(-ReaderPrefs.step)),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'الحجم الافتراضي',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 40, height: 44),
                    onPressed: (v - ReaderPrefs.baseScale).abs() < 0.005 ? null : () => _bump(ReaderPrefs.baseScale - v),
                    icon: Icon(Icons.restart_alt_rounded, size: 24, color: MushafPalette.goldDark),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static void _bump(double delta) {
    ReaderPrefs.set(ReaderPrefs.fontScale.value + delta);
    unawaited(ReaderPrefs.save());
  }
}

/// A round "+" or "-" button of the size panel (48 dp: easy to hit).
class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: MushafPalette.greenDeep,
        disabledBackgroundColor: MushafPalette.goldDark.withValues(alpha: 0.25),
        fixedSize: const Size(48, 48),
        shape: const CircleBorder(side: BorderSide(color: MushafPalette.gold, width: 1.4)),
      ),
      icon: Icon(icon, size: 28, color: MushafPalette.goldLight),
    );
  }
}
