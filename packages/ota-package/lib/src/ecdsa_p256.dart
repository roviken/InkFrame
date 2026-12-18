import 'dart:convert';
import 'dart:typed_data';

import 'sha256.dart';

/// Pure-Dart ECDSA P-256 (secp256r1) SHA-256 signature verifier.
class EcdsaP256Verifier {
  // secp256r1 curve parameters
  static final BigInt _p = BigInt.parse(
      'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
      radix: 16);
  static final BigInt _a = _p - BigInt.from(3);
  static final BigInt _b = BigInt.parse(
      '5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b',
      radix: 16);
  static final BigInt _n = BigInt.parse(
      'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
      radix: 16);
  static final BigInt _gx = BigInt.parse(
      '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296',
      radix: 16);
  static final BigInt _gy = BigInt.parse(
      '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
      radix: 16);

  final _AffinePoint publicKey;

  EcdsaP256Verifier._(this.publicKey);

  /// Parse an ECDSA P-256 public key from SubjectPublicKeyInfo PEM.
  factory EcdsaP256Verifier.fromPem(String pem) {
    final lines = pem
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('-----'))
        .join();
    final der = base64Decode(lines);
    return EcdsaP256Verifier.fromSpkiDer(der);
  }

  factory EcdsaP256Verifier.fromSpkiDer(Uint8List der) {
    // Locate uncompressed EC point (0x04 || X(32) || Y(32)) inside BIT STRING
    final root = _readDerTlv(der, 0);
    if (root.tag != 0x30) throw const FormatException('Invalid SPKI sequence');
    final algSeq = _readDerTlv(der, root.contentStart);
    if (algSeq.tag != 0x30) throw const FormatException('Invalid algorithm seq');
    final bitStr = _readDerTlv(der, algSeq.nextOffset);
    if (bitStr.tag != 0x03 || bitStr.length < 66) {
      throw const FormatException('Invalid SPKI BIT STRING');
    }
    final unusedBits = der[bitStr.contentStart];
    if (unusedBits != 0 || der[bitStr.contentStart + 1] != 0x04) {
      throw const FormatException('Expected uncompressed P-256 public key');
    }
    final x = _bytesToBigInt(
        der.sublist(bitStr.contentStart + 2, bitStr.contentStart + 34));
    final y = _bytesToBigInt(
        der.sublist(bitStr.contentStart + 34, bitStr.contentStart + 66));
    final pt = _AffinePoint(x, y);
    if (!_isOnCurve(pt)) {
      throw const FormatException('Public key point not on P-256 curve');
    }
    return EcdsaP256Verifier._(pt);
  }

  bool verify(List<int> message, Uint8List derSignature) {
    final (r, s) = _parseDerSignature(derSignature);
    if (r <= BigInt.zero || r >= _n || s <= BigInt.zero || s >= _n) {
      return false;
    }

    final digest = sha256Bytes(message);
    final e = _bytesToBigInt(digest) % _n;
    final w = s.modInverse(_n);
    final u1 = (e * w) % _n;
    final u2 = (r * w) % _n;

    final p1 = _scalarMult(_AffinePoint(_gx, _gy), u1);
    final p2 = _scalarMult(publicKey, u2);
    final sum = _pointAdd(p1, p2);
    if (sum == null) return false;
    return (sum.x % _n) == r;
  }

  static (BigInt, BigInt) _parseDerSignature(Uint8List der) {
    final seq = _readDerTlv(der, 0);
    if (seq.tag != 0x30 || seq.nextOffset != der.length) {
      throw const FormatException('Invalid DER signature');
    }
    final rTlv = _readDerTlv(der, seq.contentStart);
    if (rTlv.tag != 0x02) throw const FormatException('Invalid DER r');
    final sTlv = _readDerTlv(der, rTlv.nextOffset);
    if (sTlv.tag != 0x02 || sTlv.nextOffset != seq.nextOffset) {
      throw const FormatException('Invalid DER s');
    }
    final r = _bytesToBigInt(der.sublist(rTlv.contentStart, rTlv.nextOffset));
    final s = _bytesToBigInt(der.sublist(sTlv.contentStart, sTlv.nextOffset));
    return (r, s);
  }

  static bool _isOnCurve(_AffinePoint pt) {
    final lhs = (pt.y * pt.y) % _p;
    final rhs = (pt.x.modPow(BigInt.from(3), _p) + _a * pt.x + _b) % _p;
    return lhs == rhs;
  }

  static _AffinePoint? _pointAdd(_AffinePoint? p, _AffinePoint? q) {
    if (p == null) return q;
    if (q == null) return p;
    if (p.x == q.x) {
      if ((p.y + q.y) % _p == BigInt.zero) return null;
      final num = (BigInt.from(3) * p.x * p.x + _a) % _p;
      final den = (BigInt.two * p.y) % _p;
      final lambda = (num * den.modInverse(_p)) % _p;
      final rx = (lambda * lambda - BigInt.two * p.x) % _p;
      final ry = (lambda * (p.x - rx) - p.y) % _p;
      return _AffinePoint(rx, ry);
    }
    final num = (q.y - p.y) % _p;
    final den = (q.x - p.x) % _p;
    final lambda = (num * den.modInverse(_p)) % _p;
    final rx = (lambda * lambda - p.x - q.x) % _p;
    final ry = (lambda * (p.x - rx) - p.y) % _p;
    return _AffinePoint(rx, ry);
  }

  static _AffinePoint? _scalarMult(_AffinePoint pt, BigInt k) {
    _AffinePoint? result;
    _AffinePoint? addend = pt;
    var scalar = k;
    while (scalar > BigInt.zero) {
      if (scalar.isOdd) {
        result = _pointAdd(result, addend);
      }
      addend = _pointAdd(addend, addend);
      scalar >>= 1;
    }
    return result;
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b & 0xff);
    }
    return result;
  }

  static _DerTlv _readDerTlv(Uint8List data, int offset) {
    if (offset + 2 > data.length) {
      throw const FormatException('Truncated DER');
    }
    final tag = data[offset];
    var lenByte = data[offset + 1];
    var contentStart = offset + 2;
    int len;
    if ((lenByte & 0x80) == 0) {
      len = lenByte;
    } else {
      final numBytes = lenByte & 0x7f;
      if (numBytes == 0 || contentStart + numBytes > data.length) {
        throw const FormatException('Invalid DER length');
      }
      len = 0;
      for (var i = 0; i < numBytes; i++) {
        len = (len << 8) | data[contentStart + i];
      }
      contentStart += numBytes;
    }
    if (contentStart + len > data.length) {
      throw const FormatException('DER length out of bounds');
    }
    return _DerTlv(tag, contentStart, len, contentStart + len);
  }
}

class _AffinePoint {
  final BigInt x;
  final BigInt y;
  const _AffinePoint(this.x, this.y);
}

class _DerTlv {
  final int tag;
  final int contentStart;
  final int length;
  final int nextOffset;
  const _DerTlv(this.tag, this.contentStart, this.length, this.nextOffset);
}
