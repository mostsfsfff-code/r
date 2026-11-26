import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/rafiq_colors.dart';
import '../mushaf/surah_index_screen.dart';
import '../settings/settings_screen.dart';
import '../teacher_dashboard/stats_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with SingleTickerProviderStateMixin {
  int _index = 0;
  late final AnimationController _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 380), value: 1);
  late final Animation<double> _curve = CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic);

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  void _select(int value) {
    if (value == _index) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _index = value);
    if (!reduceMotion(context)) {
      _enter.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FadeTransition(
        opacity: _curve,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.018), end: Offset.zero).animate(_curve),
          child: IndexedStack(
            index: _index,
            children: const <Widget>[
              SurahIndexScreen(),
              StatsScreen(),
              SettingsScreen(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _TabBar(index: _index, onSelect: _select),
    );
  }
}

class _Tab {
  const _Tab(this.icon, this.selectedIcon, this.label);

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// The bottom bar of the app: parchment under a gold double rule; the chosen tab is marked by a small gold lozenge that
/// slides to it, its icon and label turn ink-green.
class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onSelect});

  static const List<_Tab> _tabs = <_Tab>[
    _Tab(Icons.menu_book_outlined, Icons.menu_book_rounded, 'المصحف'),
    _Tab(Icons.insights_outlined, Icons.insights_rounded, 'الإحصائيات'),
    _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'حسابي'),
  ];

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.of(context).padding.bottom;
    final double x = -1 + (2 * index + 1) * 2 / _tabs.length;
    return DecoratedBox(
      decoration: const BoxDecoration(color: RafiqColors.surfaceCardElevated),
      child: Stack(
        children: <Widget>[
          const Positioned(left: 0, right: 0, top: 0, height: 5, child: CustomPaint(painter: MushafDoubleRulePainter(fromTop: true))),
          Padding(
            padding: EdgeInsets.only(top: 6, bottom: bottom),
            child: SizedBox(
              height: 62,
              child: Stack(
                children: <Widget>[
                  AnimatedAlign(
                    duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 360),
                    curve: Curves.easeOutBack,
                    alignment: AlignmentDirectional(x, -1),
                    child: Transform.rotate(angle: 0.7853981633974483, child: Container(width: 7, height: 7, color: RafiqColors.goldPrimary)),
                  ),
                  Row(
                    children: <Widget>[
                      for (int i = 0; i < _tabs.length; i++)
                        Expanded(
                          child: InkResponse(
                            onTap: () => onSelect(i),
                            radius: 40,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Column(
                                children: <Widget>[
                                  AnimatedScale(
                                    scale: i == index ? 1.14 : 1.0,
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOutBack,
                                    child: Icon(i == index ? _tabs[i].selectedIcon : _tabs[i].icon, size: 25, color: i == index ? RafiqColors.inkGreenSoft : RafiqColors.textMuted),
                                  ),
                                  const SizedBox(height: 2),
                                  AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 240),
                                    style: TextStyle(fontFamily: 'Tajawal', fontSize: 12, fontWeight: i == index ? FontWeight.w800 : FontWeight.w500, color: i == index ? RafiqColors.inkGreenSoft : RafiqColors.textMuted),
                                    child: Text(_tabs[i].label),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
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
