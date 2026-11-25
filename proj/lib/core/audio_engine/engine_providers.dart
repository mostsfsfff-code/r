import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'muaalem/model_installer.dart';
import 'muaalem/muaalem_engine.dart';

final muaalemEngineProvider = Provider<MuaalemEngine>((ref) {
  final MuaalemEngine engine = MuaalemEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

enum PrepStage { idle, working, ready, failed }

class PrepState {
  const PrepState({
    this.stage = PrepStage.idle,
    this.progress = 0,
    this.message = '',
    this.technical,
  });

  final PrepStage stage;
  final double progress;
  final String message;

  /// Raw technical text for the collapsible «التفاصيل التقنية» box only (never shown inside Arabic prose).
  final String? technical;
}

/// Installs the model bundled in the APK (automatic, offline, SHA-256 verified) and starts the engine isolate.
/// A lock file written before the native model is opened and removed after it is ready stops a crash loop: if the
/// previous start never finished the user gets a retry button instead of an endless crash.
class ModelPrepNotifier extends Notifier<PrepState> {
  bool _started = false;

  @override
  PrepState build() => const PrepState();

  Future<File> _lockFile() async {
    final Directory dir = await getApplicationSupportDirectory();
    return File('${dir.path}/engine_init.lock');
  }

  Future<void> prepare({bool force = false}) async {
    if (_started && !force) {
      return;
    }
    _started = true;
    state = const PrepState(stage: PrepStage.working, progress: 0.02, message: 'جارٍ تجهيز النموذج الصوتي…');
    final MuaalemEngine engine = ref.read(muaalemEngineProvider);
    File? lock;
    try {
      lock = await _lockFile();
      if (!force && await lock.exists()) {
        await lock.delete();
        _started = false;
        state = const PrepState(
          stage: PrepStage.failed,
          progress: 1,
          message: 'توقّف التشغيل السابق قبل اكتمال تجهيز النموذج. اضغط «إعادة المحاولة».',
        );
        return;
      }
      await lock.writeAsString(DateTime.now().toIso8601String());
      final InstalledModel installed = await ModelInstaller.ensureInstalled(
        onProgress: (double p, String m) {
          state = PrepState(stage: PrepStage.working, progress: p * 0.9, message: m);
        },
      );
      state = const PrepState(stage: PrepStage.working, progress: 0.92, message: 'جارٍ تشغيل محرك التصحيح…');
      final Uint8List mel = await ModelInstaller.assetBytes('assets/frontend/whisper_mel_filters_201x80.f32');
      final Uint8List qps = await ModelInstaller.assetBytes('assets/qps_reference.bin');
      await engine.start(modelPath: installed.path, melFilters: mel, qpsGzip: qps);
      await lock.delete();
      state = const PrepState(stage: PrepStage.ready, progress: 1, message: 'اكتمل التجهيز');
    } catch (e) {
      try {
        await lock?.delete();
      } catch (_) {}
      _started = false;
      final String raw = e.toString().replaceFirst('Bad state: ', '');
      final bool cleanArabic = e is StateError && !RegExp('[A-Za-z]').hasMatch(raw);
      state = PrepState(
        stage: PrepStage.failed,
        progress: 1,
        message: cleanArabic ? raw : 'تعذّر تجهيز مصحح التلاوة على هذا الجهاز. أعد المحاولة، وإن تكرر الأمر فأرسل لنا التفاصيل التقنية.',
        technical: raw,
      );
    }
  }
}

final modelPrepProvider = NotifierProvider<ModelPrepNotifier, PrepState>(ModelPrepNotifier.new);
