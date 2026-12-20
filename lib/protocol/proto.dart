// Encodeur / décodeur Protocol Buffers minimal, suffisant pour le
// protocole Android TV Remote v2 (pas besoin de protoc).
import 'dart:convert';
import 'dart:typed_data';

Uint8List encodeVarint(int value) {
  final out = <int>[];
  var big = BigInt.from(value).toUnsigned(64);
  final mask = BigInt.from(0x7f);
  final limit = BigInt.from(0x80);
  while (big >= limit) {
    out.add((big & mask).toInt() | 0x80);
    big = big >> 7;
  }
  out.add(big.toInt());
  return Uint8List.fromList(out);
}

class ProtoWriter {
  final BytesBuilder _b = BytesBuilder();

  void _tag(int field, int wire) => _b.add(encodeVarint((field << 3) | wire));

  void int32(int field, int value) {
    _tag(field, 0);
    _b.add(encodeVarint(value));
  }

  void boolean(int field, bool value) => int32(field, value ? 1 : 0);

  void bytes(int field, List<int> value) {
    _tag(field, 2);
    _b.add(encodeVarint(value.length));
    _b.add(value);
  }

  void string(int field, String value) => bytes(field, utf8.encode(value));

  void message(int field, ProtoWriter msg) => bytes(field, msg.toBytes());

  Uint8List toBytes() => _b.toBytes();
}

class _Cursor {
  _Cursor(this.data);
  final Uint8List data;
  int pos = 0;

  bool get done => pos >= data.length;

  int varint() {
    var result = BigInt.zero;
    var shift = 0;
    while (true) {
      if (pos >= data.length) throw const FormatException('varint tronqué');
      final byte = data[pos++];
      result |= BigInt.from(byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) break;
      shift += 7;
      if (shift > 63) throw const FormatException('varint trop long');
    }
    return result.toSigned(64).toInt();
  }
}

class ProtoMessage {
  ProtoMessage._(this._varints, this._blobs);

  final Map<int, List<int>> _varints;
  final Map<int, List<Uint8List>> _blobs;

  static ProtoMessage parse(Uint8List data) {
    final varints = <int, List<int>>{};
    final blobs = <int, List<Uint8List>>{};
    final c = _Cursor(data);
    while (!c.done) {
      final key = c.varint();
      final field = key >> 3;
      final wire = key & 7;
      switch (wire) {
        case 0:
          varints.putIfAbsent(field, () => []).add(c.varint());
        case 1:
          c.pos += 8;
        case 2:
          final len = c.varint();
          if (c.pos + len > data.length) {
            throw const FormatException('champ tronqué');
          }
          blobs
              .putIfAbsent(field, () => [])
              .add(Uint8List.sublistView(data, c.pos, c.pos + len));
          c.pos += len;
        case 5:
          c.pos += 4;
        default:
          throw FormatException('type de champ inconnu $wire');
      }
    }
    return ProtoMessage._(varints, blobs);
  }

  bool has(int field) =>
      _varints.containsKey(field) || _blobs.containsKey(field);

  int intOf(int field, [int fallback = 0]) =>
      _varints[field]?.last ?? fallback;

  String strOf(int field) {
    final b = _blobs[field];
    return b == null ? '' : utf8.decode(b.last, allowMalformed: true);
  }

  Uint8List? bytesOf(int field) => _blobs[field]?.last;

  ProtoMessage? msg(int field) {
    final b = _blobs[field];
    return b == null ? null : ProtoMessage.parse(b.last);
  }

  List<ProtoMessage> msgs(int field) =>
      (_blobs[field] ?? const []).map(ProtoMessage.parse).toList();
}

/// Chaque message est précédé de sa longueur (varint).
Uint8List frame(Uint8List message) {
  final b = BytesBuilder()
    ..add(encodeVarint(message.length))
    ..add(message);
  return b.toBytes();
}

/// Reconstitue les messages à partir des morceaux reçus sur le socket.
class FrameDecoder {
  final List<int> _buf = [];

  List<Uint8List> add(List<int> chunk) {
    _buf.addAll(chunk);
    final out = <Uint8List>[];
    while (true) {
      var len = 0;
      var shift = 0;
      var i = 0;
      var complete = false;
      while (i < _buf.length) {
        final byte = _buf[i++];
        len |= (byte & 0x7f) << shift;
        if ((byte & 0x80) == 0) {
          complete = true;
          break;
        }
        shift += 7;
        if (shift > 28) throw const FormatException('longueur invalide');
      }
      if (!complete || _buf.length - i < len) break;
      out.add(Uint8List.fromList(_buf.sublist(i, i + len)));
      _buf.removeRange(0, i + len);
    }
    return out;
  }
}
