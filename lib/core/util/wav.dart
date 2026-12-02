import 'dart:typed_data';

/// A mono 16-bit PCM WAV file (what every audio tool opens) from raw samples.
Uint8List pcm16ToWav(Int16List pcm, {int sampleRate = 16000}) {
  final int dataBytes = pcm.length * 2;
  final ByteData b = ByteData(44 + dataBytes);
  void tag(int offset, String s) {
    for (int i = 0; i < 4; i++) {
      b.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + dataBytes, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little); // size of the fmt chunk
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little); // bytes per second
  b.setUint16(32, 2, Endian.little); // block align
  b.setUint16(34, 16, Endian.little); // bits per sample
  tag(36, 'data');
  b.setUint32(40, dataBytes, Endian.little);
  for (int i = 0; i < pcm.length; i++) {
    b.setInt16(44 + i * 2, pcm[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

/// Float samples (-1..1, as the microphone service delivers them) to 16-bit PCM.
Int16List floatChunksToPcm16(List<Float32List> chunks) {
  int n = 0;
  for (final Float32List c in chunks) {
    n += c.length;
  }
  final Int16List out = Int16List(n);
  int k = 0;
  for (final Float32List c in chunks) {
    for (int i = 0; i < c.length; i++) {
      final double v = c[i];
      out[k++] = v >= 1.0 ? 32767 : (v <= -1.0 ? -32768 : (v * 32767).round());
    }
  }
  return out;
}
