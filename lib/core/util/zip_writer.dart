import 'dart:convert';
import 'dart:typed_data';

/// A minimal ZIP writer (entries stored without compression, UTF-8 names): enough to send the objection records and their
/// recordings as ONE file that every phone and computer opens.
class ZipWriter {
  final BytesBuilder _out = BytesBuilder(copy: false);
  final List<_Entry> _entries = <_Entry>[];

  static final List<int> _crcTable = _makeTable();

  static List<int> _makeTable() {
    final List<int> t = List<int>.filled(256, 0);
    for (int n = 0; n < 256; n++) {
      int c = n;
      for (int k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
      }
      t[n] = c;
    }
    return t;
  }

  static int crc32(List<int> data) {
    int c = 0xFFFFFFFF;
    for (final int b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  void add(String name, List<int> data, {DateTime? time}) {
    final DateTime t = time ?? DateTime.now();
    final int dosTime = (t.hour << 11) | (t.minute << 5) | (t.second ~/ 2);
    final int dosDate = ((t.year - 1980).clamp(0, 127).toInt() << 9) | (t.month << 5) | t.day;
    final List<int> nameBytes = utf8.encode(name);
    final int crc = crc32(data);
    final int offset = _out.length;
    final ByteData h = ByteData(30);
    h.setUint32(0, 0x04034b50, Endian.little);
    h.setUint16(4, 20, Endian.little); // version needed
    h.setUint16(6, 0x0800, Endian.little); // UTF-8 names
    h.setUint16(8, 0, Endian.little); // stored
    h.setUint16(10, dosTime, Endian.little);
    h.setUint16(12, dosDate, Endian.little);
    h.setUint32(14, crc, Endian.little);
    h.setUint32(18, data.length, Endian.little);
    h.setUint32(22, data.length, Endian.little);
    h.setUint16(26, nameBytes.length, Endian.little);
    h.setUint16(28, 0, Endian.little);
    _out.add(h.buffer.asUint8List());
    _out.add(nameBytes);
    _out.add(data is Uint8List ? data : Uint8List.fromList(data));
    _entries.add(_Entry(nameBytes, crc, data.length, offset, dosTime, dosDate));
  }

  Uint8List finish() {
    final int cdStart = _out.length;
    for (final _Entry e in _entries) {
      final ByteData c = ByteData(46);
      c.setUint32(0, 0x02014b50, Endian.little);
      c.setUint16(4, 20, Endian.little); // version made by
      c.setUint16(6, 20, Endian.little); // version needed
      c.setUint16(8, 0x0800, Endian.little);
      c.setUint16(10, 0, Endian.little);
      c.setUint16(12, e.dosTime, Endian.little);
      c.setUint16(14, e.dosDate, Endian.little);
      c.setUint32(16, e.crc, Endian.little);
      c.setUint32(20, e.size, Endian.little);
      c.setUint32(24, e.size, Endian.little);
      c.setUint16(28, e.name.length, Endian.little);
      c.setUint16(30, 0, Endian.little); // extra
      c.setUint16(32, 0, Endian.little); // comment
      c.setUint16(34, 0, Endian.little); // disk
      c.setUint16(36, 0, Endian.little); // internal attributes
      c.setUint32(38, 0, Endian.little); // external attributes
      c.setUint32(42, e.offset, Endian.little);
      _out.add(c.buffer.asUint8List());
      _out.add(e.name);
    }
    final int cdSize = _out.length - cdStart;
    final ByteData end = ByteData(22);
    end.setUint32(0, 0x06054b50, Endian.little);
    end.setUint16(4, 0, Endian.little);
    end.setUint16(6, 0, Endian.little);
    end.setUint16(8, _entries.length, Endian.little);
    end.setUint16(10, _entries.length, Endian.little);
    end.setUint32(12, cdSize, Endian.little);
    end.setUint32(16, cdStart, Endian.little);
    end.setUint16(20, 0, Endian.little);
    _out.add(end.buffer.asUint8List());
    return _out.toBytes();
  }
}

class _Entry {
  const _Entry(this.name, this.crc, this.size, this.offset, this.dosTime, this.dosDate);

  final List<int> name;
  final int crc;
  final int size;
  final int offset;
  final int dosTime;
  final int dosDate;
}
