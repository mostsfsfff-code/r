import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

/// A verified, ready-to-open model file on the device.
class InstalledModel {
  const InstalledModel({required this.path, required this.sha256, required this.bytes});

  final String path;
  final String sha256;
  final int bytes;
}

/// Installs the Muaalem-mini model that is bundled INSIDE the APK as 16 MB chunks (`scripts/split_model.py`).
/// Automatic, offline and verified: the user never imports anything. Re-runs are instant (size + marker check);
/// a full SHA-256 over the joined file runs once, right after extraction.
class ModelInstaller {
  static const String _packAsset = 'assets/models/model_pack.json';

  /// [onProgress] receives 0..1 and an Arabic message.
  static Future<InstalledModel> ensureInstalled({void Function(double progress, String message)? onProgress}) async {
    final Map<String, Object?> pack;
    try {
      pack = json.decode(await rootBundle.loadString(_packAsset)) as Map<String, Object?>;
    } catch (_) {
      throw StateError('هذا الإصدار من التطبيق لا يحتوي النموذج الصوتي (model_pack.json مفقود).');
    }
    final String sha = pack['sha256']! as String;
    final int total = (pack['bytes']! as num).toInt();
    final List<Object?> chunks = pack['chunks']! as List<Object?>;

    final Directory base = await getApplicationSupportDirectory();
    final Directory dir = Directory('${base.path}/muaalem');
    await dir.create(recursive: true);
    final File model = File('${dir.path}/model.onnx');
    final File marker = File('${dir.path}/model.sha256');

    if (await model.exists() && await marker.exists()) {
      if ((await marker.readAsString()).trim() == sha && await model.length() == total) {
        return InstalledModel(path: model.path, sha256: sha, bytes: total);
      }
    }

    onProgress?.call(0.02, 'جارٍ تجهيز النموذج الصوتي (مرة واحدة فقط)…');
    if (await marker.exists()) {
      await marker.delete();
    }
    final File tmp = File('${dir.path}/model.onnx.tmp');
    if (await tmp.exists()) {
      await tmp.delete();
    }
    final IOSink sink = tmp.openWrite();
    try {
      int written = 0;
      for (int i = 0; i < chunks.length; i++) {
        final Map<String, Object?> c = chunks[i]! as Map<String, Object?>;
        final ByteData data;
        try {
          data = await rootBundle.load('assets/models/${c['name']}');
        } catch (_) {
          // LIGHT developer build: it carries no model chunks and relies on the model that the FULL build
          // already extracted into the app's private storage (kept across updates).
          throw StateError('هذه نسخة خفيفة لا تحمل النموذج. ثبّت النسخة الكاملة (FULL) مرة واحدة أولاً ثم حدّث بالخفيفة فوقها.');
        }
        if (data.lengthInBytes != (c['bytes']! as num).toInt()) {
          throw StateError('جزء النموذج ${c['name']} تالف (الحجم لا يطابق).');
        }
        sink.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        written += data.lengthInBytes;
        onProgress?.call(0.02 + 0.80 * written / total, 'جارٍ تجهيز النموذج الصوتي (مرة واحدة فقط)…');
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (await tmp.length() != total) {
      throw StateError('حجم النموذج بعد التجميع لا يطابق المتوقع.');
    }
    onProgress?.call(0.85, 'جارٍ التحقق من سلامة النموذج…');
    final crypto.Digest digest = await crypto.sha256.bind(tmp.openRead()).first;
    if (digest.toString() != sha) {
      await tmp.delete();
      throw StateError('بصمة النموذج لا تطابق المتوقع؛ أعد تثبيت التطبيق.');
    }
    if (await model.exists()) {
      await model.delete();
    }
    await tmp.rename(model.path);
    await marker.writeAsString(sha);
    onProgress?.call(1.0, 'النموذج الصوتي جاهز');
    return InstalledModel(path: model.path, sha256: sha, bytes: total);
  }

  /// Bytes of a small bundled asset (the isolate cannot use rootBundle, so the main isolate loads them).
  static Future<Uint8List> assetBytes(String key) async {
    final ByteData d = await rootBundle.load(key);
    return Uint8List.fromList(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
  }
}
