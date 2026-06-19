import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

/// Thin `dart:ffi` binding to the Rust `diverse_crypto` library: hybrid
/// X25519 + ML-KEM-768 key agreement (the core of PQXDH) and ChaCha20-Poly1305
/// AEAD. This is the real-crypto backend that will replace `FakeCryptoService`.
///
/// Sizes mirror the `pub const`s in `native/diverse_crypto/src/lib.rs`.
class DiverseCryptoFfi {
  static const int x25519Len = 32;
  static const int mlkemEkLen = 1184;
  static const int mlkemDkLen = 2400;
  static const int mlkemCtLen = 1088;
  static const int sharedLen = 32;
  static const int aeadOverhead = 12 + 16;

  final DynamicLibrary _lib;

  DiverseCryptoFfi(this._lib);

  /// Open the platform shared library. Android: `libdiverse_crypto.so` bundled
  /// in the APK. For host tests, pass an explicit [path] to the built artifact.
  factory DiverseCryptoFfi.open({String? path}) {
    if (path != null) return DiverseCryptoFfi(DynamicLibrary.open(path));
    if (Platform.isAndroid) {
      return DiverseCryptoFfi(DynamicLibrary.open('libdiverse_crypto.so'));
    }
    if (Platform.isIOS || Platform.isMacOS) {
      return DiverseCryptoFfi(DynamicLibrary.process());
    }
    final ext = Platform.isWindows ? 'dll' : 'so';
    return DiverseCryptoFfi(DynamicLibrary.open('libdiverse_crypto.$ext'));
  }

  late final _x25519Keypair = _lib.lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Uint8>),
      int Function(Pointer<Uint8>, Pointer<Uint8>)>('dc_x25519_keypair');
  late final _mlkemKeypair = _lib.lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Uint8>),
      int Function(Pointer<Uint8>, Pointer<Uint8>)>('dc_mlkem_keypair');
  late final _initiator = _lib.lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>,
          Pointer<Uint8>, Pointer<Uint8>),
      int Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>,
          Pointer<Uint8>, Pointer<Uint8>)>('dc_initiator');
  late final _responder = _lib.lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>,
          Pointer<Uint8>, Pointer<Uint8>),
      int Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>,
          Pointer<Uint8>, Pointer<Uint8>)>('dc_responder');
  late final _aeadEncrypt = _lib.lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Size, Pointer<Uint8>,
          Size, Pointer<Size>),
      int Function(Pointer<Uint8>, Pointer<Uint8>, int, Pointer<Uint8>, int,
          Pointer<Size>)>('dc_aead_encrypt');
  late final _aeadDecrypt = _lib.lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Size, Pointer<Uint8>,
          Size, Pointer<Size>),
      int Function(Pointer<Uint8>, Pointer<Uint8>, int, Pointer<Uint8>, int,
          Pointer<Size>)>('dc_aead_decrypt');

  /// Returns (privateKey, publicKey), 32 bytes each.
  (Uint8List, Uint8List) x25519Keypair() {
    return using((arena) {
      final priv = arena<Uint8>(x25519Len);
      final pub = arena<Uint8>(x25519Len);
      _check(_x25519Keypair(priv, pub), 'x25519Keypair');
      return (_copy(priv, x25519Len), _copy(pub, x25519Len));
    });
  }

  /// Returns (decapsKey 2400B, encapsKey 1184B).
  (Uint8List, Uint8List) mlkemKeypair() {
    return using((arena) {
      final dk = arena<Uint8>(mlkemDkLen);
      final ek = arena<Uint8>(mlkemEkLen);
      _check(_mlkemKeypair(dk, ek), 'mlkemKeypair');
      return (_copy(dk, mlkemDkLen), _copy(ek, mlkemEkLen));
    });
  }

  /// Initiator side. Returns (ephemeralPub 32B, kemCiphertext 1088B, sharedKey 32B).
  (Uint8List, Uint8List, Uint8List) initiator(
      Uint8List peerX25519Pub, Uint8List peerMlkemEk) {
    return using((arena) {
      final px = _toNative(arena, peerX25519Pub);
      final pek = _toNative(arena, peerMlkemEk);
      final eph = arena<Uint8>(x25519Len);
      final ct = arena<Uint8>(mlkemCtLen);
      final key = arena<Uint8>(sharedLen);
      _check(_initiator(px, pek, eph, ct, key), 'initiator');
      return (
        _copy(eph, x25519Len),
        _copy(ct, mlkemCtLen),
        _copy(key, sharedLen)
      );
    });
  }

  /// Responder side. Returns the derived sharedKey (32B) — equal to the
  /// initiator's if the bundle matches.
  Uint8List responder(Uint8List myX25519Priv, Uint8List myMlkemDk,
      Uint8List peerEphemeralPub, Uint8List kemCiphertext) {
    return using((arena) {
      final key = arena<Uint8>(sharedLen);
      _check(
          _responder(
            _toNative(arena, myX25519Priv),
            _toNative(arena, myMlkemDk),
            _toNative(arena, peerEphemeralPub),
            _toNative(arena, kemCiphertext),
            key,
          ),
          'responder');
      return _copy(key, sharedLen);
    });
  }

  Uint8List aeadEncrypt(Uint8List key, Uint8List plaintext) {
    return using((arena) {
      final out = arena<Uint8>(plaintext.length + aeadOverhead);
      final outLen = arena<Size>();
      _check(
          _aeadEncrypt(_toNative(arena, key), _toNative(arena, plaintext),
              plaintext.length, out, plaintext.length + aeadOverhead, outLen),
          'aeadEncrypt');
      return _copy(out, outLen.value);
    });
  }

  Uint8List aeadDecrypt(Uint8List key, Uint8List blob) {
    return using((arena) {
      final cap = blob.length; // plaintext is always shorter
      final out = arena<Uint8>(cap == 0 ? 1 : cap);
      final outLen = arena<Size>();
      _check(
          _aeadDecrypt(_toNative(arena, key), _toNative(arena, blob),
              blob.length, out, cap, outLen),
          'aeadDecrypt');
      return _copy(out, outLen.value);
    });
  }

  static Pointer<Uint8> _toNative(Arena arena, Uint8List data) {
    final p = arena<Uint8>(data.isEmpty ? 1 : data.length);
    p.asTypedList(data.length).setAll(0, data);
    return p;
  }

  static Uint8List _copy(Pointer<Uint8> p, int len) =>
      Uint8List.fromList(p.asTypedList(len));

  static void _check(int code, String op) {
    if (code != 0) throw StateError('diverse_crypto.$op failed (code $code)');
  }
}
