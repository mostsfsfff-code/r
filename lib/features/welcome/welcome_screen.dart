import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/engine_providers.dart';
import '../../core/database/database_providers.dart';
import '../../core/profile/profile_repository.dart';
import '../../core/profile/reminder_service.dart';
import '../../core/profile/user_profile.dart';
import '../../core/theme/animated_widgets.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/gold_divider.dart';
import '../../core/theme/rafiq_background.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_logo_card.dart';
import '../../core/theme/rafiq_primary_button.dart';
import '../../core/theme/rafiq_typography.dart';
import '../../core/theme/technical_details.dart';
import '../home/home_shell.dart';
import '../onboarding/onboarding_screen.dart';
import '../../core/theme/rafiq_loader.dart';

/// App gate: starts preparing the acoustic model in the background, shows
/// the first-run onboarding when there is no profile, then the preparation
/// progress, then the app.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _navigated = false;
  bool _remindersSynced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(modelPrepProvider.notifier).prepare();
      }
    });
  }


  void _goHome() {
    if (_navigated) {
      return;
    }
    _navigated = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (BuildContext context) => const HomeShell()),
      );
    });
  }

  void _syncReminders(UserProfile profile) {
    if (_remindersSynced) {
      return;
    }
    _remindersSynced = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ReminderService.scheduleDaily(profile);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<UserProfile?> profileAsync = ref.watch(profileProvider);

    if (profileAsync.value == null && profileAsync.isLoading) {
      return const Scaffold(
        body: RafiqBackground(child: Center(child: RafiqLoader())),
      );
    }
    final UserProfile? profile = profileAsync.value;
    if (profile == null) {
      return const OnboardingScreen();
    }
    _syncReminders(profile);

    final PrepState prep = ref.watch(modelPrepProvider);
    final AsyncValue<Object> db = ref.watch(databaseProvider);

    final bool dbReady = db.hasValue;
    final bool dbFailed = db.hasError;

    // Fast start (0.7.3): no waiting for the engine's two workers to load and warm up. Once the database is up and the model is
    // installed (progress 0.92 = «جارٍ تشغيل محرك التصحيح»; an already-installed model reaches it at once) the app opens, and the
    // recitation screens pick the engine up the moment it is ready.
    final bool engineStarting = prep.stage == PrepStage.working && prep.progress >= 0.92;
    if (dbReady && (prep.stage == PrepStage.ready || engineStarting)) {
      _goHome();
    }

    String message = prep.message;
    String? technical = prep.technical;
    if (dbFailed) {
      message = 'تعذّر فتح قاعدة بيانات التطبيق على هذا الجهاز.';
      technical = db.error.toString();
    } else if (!dbReady && prep.stage == PrepStage.ready) {
      message = 'جارٍ تجهيز قاعدة البيانات…';
    } else if (message.isEmpty) {
      message = 'جارٍ تجهيز مصحح التلاوة…';
    }

    final bool failed = prep.stage == PrepStage.failed || dbFailed;
    final bool canContinueWithoutModel = dbReady && prep.stage == PrepStage.failed;
    final int percent = (prep.progress * 100).round().clamp(0, 100);

    return Scaffold(
      body: RafiqBackground(
        child: SafeArea(
          minimum: const EdgeInsets.only(top: 24),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    FadeSlideIn(
                      child: BreathingGlow(
                        color: RafiqColors.goldPrimary,
                        radius: 22,
                        child: RafiqLogoCard(),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 150),
                      child: Text(
                        'أهلاً بك يا ${profile.name}',
                        textAlign: TextAlign.center,
                        style: RafiqText.display,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const FadeSlideIn(
                      delay: Duration(milliseconds: 250),
                      child: IslamicGoldDivider(),
                    ),
                    const SizedBox(height: 12),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 330),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Text(
                          'تطبيق وقفي مجاني لحفظ كتاب\u00A0الله',
                          textAlign: TextAlign.center,
                          style: RafiqText.secondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 36),
                    if (!failed) ...<Widget>[
                      _SetupProgress(value: prep.stage == PrepStage.working ? prep.progress : null),
                      const SizedBox(height: 14),
                      Text(
                        prep.stage == PrepStage.working && !dbFailed ? '$message  $percent٪' : message,
                        textAlign: TextAlign.center,
                        style: RafiqText.secondary,
                      ),
                    ] else
                      _ErrorCard(
                        message: message,
                        technical: technical,
                        onRetry: dbFailed
                            ? null
                            : () => ref.read(modelPrepProvider.notifier).prepare(force: true),
                      ),
                    if (canContinueWithoutModel) ...<Widget>[
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: _goHome,
                        child: Text(
                          'متابعة بدون التصحيح الصوتي',
                          maxLines: 1,
                          style: TextStyle(color: RafiqColors.inkGreenSoft, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 6 dp rounded track with an ink-green bar that is NEVER still: the filled part eases to each new percentage, and a gold glint sweeps
/// along it all the time, so a stage that sits on one percentage for a while (opening the model, warming the engine) still looks alive.
/// Indeterminate (the stock moving bar) while the percentage is unknown or still 0.
class _SetupProgress extends StatefulWidget {
  const _SetupProgress({required this.value});

  final double? value;

  @override
  State<_SetupProgress> createState() => _SetupProgressState();
}

class _SetupProgressState extends State<_SetupProgress> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double? v = widget.value;
    final bool still = reduceMotion(context);
    return SizedBox(
      height: 6,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: v == null || v <= 0.005
            ? LinearProgressIndicator(minHeight: 6, color: RafiqColors.inkGreenSoft, backgroundColor: RafiqColors.progressTrack)
            : ColoredBox(
                color: RafiqColors.progressTrack,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: v.clamp(0.0, 1.0)),
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOutCubic,
                  builder: (BuildContext context, double shown, Widget? _) => Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: shown < 0.02 ? 0.02 : shown,
                      heightFactor: 1,
                      child: ClipRect(
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            ColoredBox(color: RafiqColors.inkGreenSoft),
                            if (!still)
                              AnimatedBuilder(
                                animation: _sweep,
                                builder: (BuildContext context, Widget? _) => Align(
                                  alignment: AlignmentDirectional(-1.7 + 3.4 * _sweep.value, 0),
                                  child: FractionallySizedBox(
                                    widthFactor: 0.4,
                                    heightFactor: 1,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: <Color>[
                                            RafiqColors.goldLight.withValues(alpha: 0),
                                            RafiqColors.goldLight.withValues(alpha: 0.7),
                                            RafiqColors.goldLight.withValues(alpha: 0),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.technical, required this.onRetry});

  final String message;
  final String? technical;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: RafiqColors.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: RafiqColors.goldHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('لم يكتمل التجهيز', textAlign: TextAlign.center, style: RafiqText.surahTitle),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: RafiqText.secondary),
          if (technical != null) TechnicalDetails(details: technical!),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: 12),
            RafiqPrimaryButton(label: 'إعادة الفحص', icon: Icons.refresh_rounded, onPressed: onRetry),
          ],
        ],
      ),
    );
  }
}
