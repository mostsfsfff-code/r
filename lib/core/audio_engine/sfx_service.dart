import 'package:flutter/services.dart';

/// The interface sounds. Played by a small native SoundPool (see scripts/patch_android.py): short, quiet and without taking
/// audio focus, so the microphone keeps recording. Anywhere the channel does not exist (tests, other platforms) every call
/// quietly does nothing.
enum Sfx {
  micOn('mic_on', 0.9),
  micOff('mic_off', 0.8),
  error('error', 0.85);

  const Sfx(this.asset, this.volume);

  final String asset;
  final double volume;
}

class SfxService {
  SfxService._();

  static const MethodChannel _channel = MethodChannel('rafiq/sfx');

  /// The user's switch (recitation settings). Off = silence everywhere.
  static bool enabled = true;

  static bool _loaded = false;
  static bool _broken = false;

  static Future<void> preload() async {
    if (_loaded || _broken) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('load', Sfx.values.map((Sfx s) => s.asset).toList());
      _loaded = true;
    } catch (_) {
      _broken = true; // no native side: stay silent for the rest of the session
    }
  }

  /// True only when a sound really went out (the caller may then wait for it to finish before opening the microphone).
  static Future<bool> play(Sfx sfx) async {
    if (!enabled || _broken) {
      return false;
    }
    await preload();
    if (_broken) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('play', <String, Object>{'name': sfx.asset, 'volume': sfx.volume}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
