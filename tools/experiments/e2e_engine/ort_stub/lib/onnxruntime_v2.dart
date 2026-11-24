// TEST STUB: forwards the mel tensor to a local python ONNX Runtime server (real model), so the real engine isolates can be exercised.
import 'dart:io';
import 'dart:typed_data';

class OrtEnv {
  static final OrtEnv instance = OrtEnv();
  void init() {}
  void release() {}
}

class OrtSessionOptions {
  int threads = 1;
  void setIntraOpNumThreads(int n) => threads = n;
  void setInterOpNumThreads(int n) {}
  bool appendXnnpackProvider() => false;
  void release() {}
}

class OrtRunOptions {
  void release() {}
}

abstract class OrtValue {
  Object? get value;
  void release() {}
}

class OrtValueTensor extends OrtValue {
  OrtValueTensor(this.data, this.shape);
  final Float32List data;
  final List<int> shape;
  static OrtValueTensor createTensorWithDataList(Float32List d, List<int> shape) => OrtValueTensor(d, shape);
  @override
  Object? get value => throw UnimplementedError();
}

class _Out extends OrtValue {
  _Out(this.v);
  final Object? v;
  @override
  Object? get value => v;
}

class OrtSession {
  OrtSession._(this._sock);
  final RawSynchronousSocket _sock;
  static OrtSession fromFile(File f, OrtSessionOptions o) {
    final RawSynchronousSocket s = RawSynchronousSocket.connectSync(InternetAddress.loopbackIPv4, int.parse(Platform.environment['ORT_PORT']!));
    return OrtSession._(s);
  }

  void _readFully(Uint8List buf) {
    int got = 0;
    while (got < buf.length) {
      final List<int>? c = _sock.readSync(buf.length - got);
      if (c == null || c.isEmpty) {
        continue;
      }
      buf.setRange(got, got + c.length, c);
      got += c.length;
    }
  }

  List<OrtValue?> run(OrtRunOptions o, Map<String, OrtValue> inputs) {
    final OrtValueTensor x = inputs['mel']! as OrtValueTensor;
    final int t = x.shape[2];
    final Uint8List head = Uint8List(4)..buffer.asByteData().setInt32(0, t, Endian.little);
    _sock.writeFromSync(head);
    _sock.writeFromSync(x.data.buffer.asUint8List(x.data.offsetInBytes, x.data.lengthInBytes));
    final Uint8List nb = Uint8List(4);
    _readFully(nb);
    final int f = nb.buffer.asByteData().getInt32(0, Endian.little);
    final Uint8List body = Uint8List(f * 43 * 4);
    _readFully(body);
    final Float32List lp = body.buffer.asFloat32List();
    final List<List<double>> rows = <List<double>>[for (int i = 0; i < f; i++) <double>[for (int c = 0; c < 43; c++) lp[i * 43 + c]]];
    return <OrtValue?>[_Out(<Object?>[rows])];
  }

  void release() {}
}
