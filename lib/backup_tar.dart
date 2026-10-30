import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class TarBroken implements Exception {
  const TarBroken(this.reason);

  final String reason;

  @override
  String toString() => 'TarBroken: $reason';
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

class HashingSink {
  final _DigestSink _out = _DigestSink();
  late final ByteConversionSink _hasher = sha256.startChunkedConversion(_out);
  int bytes = 0;

  void add(List<int> chunk) {
    _hasher.add(chunk);
    bytes += chunk.length;
  }

  String close() {
    _hasher.close();
    return _out.value.toString();
  }
}

Future<String> sha256OfFile(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

class TarWriter {
  TarWriter._(this._sink);

  final IOSink _sink;
  final HashingSink _whole = HashingSink();

  static const int block = 512;

  static TarWriter create(File out) =>
      TarWriter._(out.openWrite(mode: FileMode.writeOnly));

  void _emit(List<int> bytes) {
    _sink.add(bytes);
    _whole.add(bytes);
  }

  Future<String> addFile(String path, File source) async {
    final length = await source.length();
    _emit(header(path, length));
    final hash = HashingSink();
    await for (final chunk in source.openRead()) {
      _emit(chunk);
      hash.add(chunk);
    }
    if (hash.bytes != length) {
      throw TarBroken('$path changed while it was read');
    }
    _pad(length);
    return hash.close();
  }

  void addBytes(String path, List<int> bytes) {
    _emit(header(path, bytes.length));
    _emit(bytes);
    _pad(bytes.length);
  }

  void _pad(int length) {
    final rest = length % block;
    if (rest != 0) _emit(Uint8List(block - rest));
  }

  Future<({int bytes, String sha256})> close() async {
    _emit(Uint8List(block * 2));
    await _sink.flush();
    await _sink.close();
    return (bytes: _whole.bytes, sha256: _whole.close());
  }

  static Uint8List header(String path, int size) {
    final name = utf8.encode(path);
    var prefix = <int>[];
    var rest = name;
    if (name.length > 100) {
      final slash = path.lastIndexOf('/', path.length - 1);
      final head = slash > 0 ? utf8.encode(path.substring(0, slash)) : <int>[];
      final tail = slash > 0 ? utf8.encode(path.substring(slash + 1)) : name;
      if (slash <= 0 || head.length > 155 || tail.length > 100) {
        throw TarBroken('path too long: $path');
      }
      prefix = head;
      rest = tail;
    }
    final h = Uint8List(block);
    h.setRange(0, rest.length, rest);
    _octal(h, 100, 8, 420);
    _octal(h, 108, 8, 0);
    _octal(h, 116, 8, 0);
    _octal(h, 124, 12, size);
    _octal(h, 136, 12, 0);
    h.fillRange(148, 156, 0x20);
    h[156] = 0x30;
    h.setRange(257, 263, ascii.encode('ustar\x00'));
    h.setRange(263, 265, ascii.encode('00'));
    h.setRange(345, 345 + prefix.length, prefix);
    final sum = h.fold<int>(0, (a, b) => a + b);
    _octal(h, 148, 7, sum);
    h[155] = 0x20;
    return h;
  }

  static void _octal(Uint8List h, int at, int width, int value) {
    final digits = value.toRadixString(8).padLeft(width - 1, '0');
    if (digits.length > width - 1) throw TarBroken('value too large: $value');
    h.setRange(at, at + width - 1, ascii.encode(digits));
    h[at + width - 1] = 0;
  }
}

class TarEntry {
  const TarEntry(this.path, this.size);

  final String path;
  final int size;
}

typedef TarVisitor = Future<void> Function(TarEntry entry, Stream<List<int>> body);

class TarReader {
  TarReader._();

  static Future<void> read(
    File tar,
    TarVisitor visit, {
    void Function(double)? onProgress,
  }) async {
    final raf = await tar.open();
    try {
      final total = await raf.length();
      var at = 0;
      var blanks = 0;
      while (true) {
        if (at + TarWriter.block > total) {
          throw const TarBroken('the file ends in the middle');
        }
        final h = await raf.read(TarWriter.block);
        at += TarWriter.block;
        if (h.every((b) => b == 0)) {
          if (++blanks == 2) return;
          continue;
        }
        if (blanks > 0) throw const TarBroken('a blank block inside the file');
        final entry = _parse(h);
        final padded = (entry.size + TarWriter.block - 1) ~/ TarWriter.block *
            TarWriter.block;
        if (at + padded > total) {
          throw TarBroken('${entry.path} is cut short');
        }
        await visit(entry, _body(raf, at, entry.size));
        at += padded;
        onProgress?.call(at / total);
        await raf.setPosition(at);
      }
    } finally {
      await raf.close();
    }
  }

  static Stream<List<int>> _body(RandomAccessFile raf, int from, int size) async* {
    await raf.setPosition(from);
    var left = size;
    while (left > 0) {
      final chunk = await raf.read(left < 1 << 20 ? left : 1 << 20);
      if (chunk.isEmpty) throw const TarBroken('the file ends in the middle');
      left -= chunk.length;
      yield chunk;
    }
  }

  static TarEntry _parse(Uint8List h) {
    final stored = _readOctal(h, 148, 8);
    final copy = Uint8List.fromList(h)..fillRange(148, 156, 0x20);
    if (copy.fold<int>(0, (a, b) => a + b) != stored) {
      throw const TarBroken('a header checksum does not match');
    }
    if (h[156] != 0x30 && h[156] != 0) {
      throw TarBroken('unexpected entry type ${h[156]}');
    }
    final name = _text(h, 0, 100);
    final prefix = _text(h, 345, 155);
    final path = prefix.isEmpty ? name : '$prefix/$name';
    return TarEntry(path, _readOctal(h, 124, 12));
  }

  static String _text(Uint8List h, int at, int width) {
    final field = h.sublist(at, at + width);
    final end = field.indexOf(0);
    return utf8.decode(end < 0 ? field : field.sublist(0, end));
  }

  static int _readOctal(Uint8List h, int at, int width) {
    final text = _text(h, at, width).trim();
    final value = int.tryParse(text.isEmpty ? '0' : text, radix: 8);
    if (value == null) throw const TarBroken('a header number is unreadable');
    return value;
  }
}
