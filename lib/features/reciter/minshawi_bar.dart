import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/mushaf_palette.dart';

/// Audio, kept on the phone after the first play:
///  - a WORD: the word-by-word recordings of Quran.com, one file per word, so nothing is cut out of an ayah;
///  - an AYAH: al-Minshawi (murattal) from everyayah.com.
abstract final class Minshawi {
  /// The last speed chosen, shared by every sheet.
  static double speed = 1.0;

  /// Ayat where the recordings join two of the app's words into one file (بَعۡدَ مَا, إِلۡ يَاسِينَ): from that word on the
  /// numbering differs, so no single word is offered rather than a wrong one.
  static const Map<int, int> _joinedFrom = <int, int>{2181: 2, 8006: 3, 13037: 7, 37130: 2};

  static String _three(int n) => '$n'.padLeft(3, '0');

  static bool hasWord(int surah, int ayah, int word) => word < (_joinedFrom[surah * 1000 + ayah] ?? 1000);

  static Future<File> wordFile(int surah, int ayah, int word) {
    final String name = '${_three(surah)}_${_three(ayah)}_${_three(word + 1)}.mp3';
    return _cached('https://audio.qurancdn.com/wbw/$name', 'words/$name');
  }

  static Future<File> ayahFile(int surah, int ayah) {
    final String name = '${_three(surah)}${_three(ayah)}.mp3';
    return _cached('https://everyayah.com/data/Minshawy_Murattal_128kbps/$name', 'minshawi/$name');
  }

  static Future<File> _cached(String url, String path) async {
    final File file = File('${(await getApplicationSupportDirectory()).path}/$path');
    if (await file.exists()) {
      return file;
    }
    await file.parent.create(recursive: true);
    final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientResponse res = await (await client.getUrl(Uri.parse(url))).close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      // a half-downloaded file must never be kept under the final name
      final File part = File('${file.path}.part');
      await res.pipe(part.openWrite()).timeout(const Duration(seconds: 60));
      return part.rename(file.path);
    } finally {
      client.close(force: true);
    }
  }
}

/// Play button and speed choice. With [word] it plays that word only, otherwise the whole ayah.
class MinshawiBar extends StatefulWidget {
  const MinshawiBar({super.key, required this.surah, required this.ayah, this.word});

  final int surah;
  final int ayah;
  final int? word;

  @override
  State<MinshawiBar> createState() => _MinshawiBarState();
}

class _MinshawiBarState extends State<MinshawiBar> {
  final AudioPlayer _player = AudioPlayer();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_player.playing && _player.processingState != ProcessingState.completed) {
      await _player.stop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final int? word = widget.word;
      if (word != null && !Minshawi.hasWord(widget.surah, widget.ayah, word)) {
        _error = 'لا يتوفر تسجيل منفرد لهذه الكلمة؛ استمع إلى الآية كاملة من معلوماتها.';
        return;
      }
      final File file = word == null ? await Minshawi.ayahFile(widget.surah, widget.ayah) : await Minshawi.wordFile(widget.surah, widget.ayah, word);
      if (!mounted) {
        return;
      }
      await _player.stop();
      await _player.setAudioSource(AudioSource.file(file.path));
      await _player.setSpeed(Minshawi.speed); // the pitch is kept
      unawaited(_player.play());
    } catch (_) {
      _error = 'تعذّر التشغيل. أول استماع يحتاج اتصالًا بالإنترنت.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: <Widget>[
          StreamBuilder<PlayerState>(
            stream: _player.playerStateStream,
            builder: (BuildContext context, AsyncSnapshot<PlayerState> s) {
              final bool playing = (s.data?.playing ?? false) && s.data?.processingState != ProcessingState.completed;
              return FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: MushafPalette.gold, foregroundColor: MushafPalette.greenDeep, minimumSize: const Size(220, 48)),
                onPressed: _busy ? null : _toggle,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(playing ? Icons.stop_rounded : Icons.volume_up_rounded),
                label: Text(
                  playing ? 'إيقاف' : (widget.word == null ? 'استمع للآية بصوت المنشاوي' : 'استمع للكلمة'),
                  style: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800),
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: <Widget>[
              for (final (double v, String label) in const <(double, String)>[(0.5, '٠٫٥×'), (0.75, '٠٫٧٥×'), (1.0, '١×'), (1.25, '١٫٢٥×'), (1.5, '١٫٥×')])
                ChoiceChip(
                  label: Text(label, style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.ink)),
                  selected: Minshawi.speed == v,
                  selectedColor: MushafPalette.gold.withValues(alpha: 0.45),
                  backgroundColor: MushafPalette.paperCard,
                  onSelected: (_) {
                    setState(() => Minshawi.speed = v);
                    unawaited(_player.setSpeed(v));
                  },
                ),
            ],
          ),
          if (_error != null) Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, color: MushafPalette.wrong)),
        ],
      ),
    );
  }
}

/// The reader's OWN voice for one word, cut out of the ayah recording (16 kHz mono 16-bit), so a judgement can be checked.
class MyVoiceButton extends StatefulWidget {
  const MyVoiceButton({super.key, required this.pcm, required this.startSec, required this.endSec});

  final Int16List? pcm;
  final double? startSec;
  final double? endSec;

  @override
  State<MyVoiceButton> createState() => _MyVoiceButtonState();
}

class _MyVoiceButtonState extends State<MyVoiceButton> {
  final AudioPlayer _player = AudioPlayer();

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _play() async {
    final Int16List pcm = widget.pcm!;
    // the model's word edges are tight: a little air on both sides keeps the first and last letters whole
    final int from = ((widget.startSec! - 0.2) * 16000).round().clamp(0, pcm.length);
    final int to = ((widget.endSec! + 0.3) * 16000).round().clamp(from, pcm.length);
    final Int16List cut = pcm.sublist(from, to);
    final ByteData h = ByteData(44);
    void tag(int at, String s) {
      for (int i = 0; i < 4; i++) {
        h.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    tag(0, 'RIFF');
    h.setUint32(4, 36 + cut.length * 2, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little); // PCM
    h.setUint16(22, 1, Endian.little); // mono
    h.setUint32(24, 16000, Endian.little);
    h.setUint32(28, 32000, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    h.setUint32(40, cut.length * 2, Endian.little);
    final File file = File('${(await getTemporaryDirectory()).path}/my_word.wav');
    await file.writeAsBytes(<int>[...h.buffer.asUint8List(), ...cut.buffer.asUint8List(0, cut.length * 2)], flush: true);
    await _player.stop();
    await _player.setAudioSource(AudioSource.file(file.path));
    await _player.setSpeed(Minshawi.speed);
    unawaited(_player.play());
  }

  @override
  Widget build(BuildContext context) {
    final bool has = widget.pcm != null && widget.startSec != null && widget.endSec != null;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(foregroundColor: MushafPalette.ink, side: const BorderSide(color: MushafPalette.gold), minimumSize: const Size(220, 48)),
      onPressed: has ? () => unawaited(_play().catchError((Object e) => debugPrint('my voice: $e'))) : null,
      icon: const Icon(Icons.record_voice_over_rounded),
      label: Text(has ? 'استمع لنطقك أنت' : 'لا يوجد تسجيل لنطقك لهذه الكلمة', style: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800)),
    );
  }
}
