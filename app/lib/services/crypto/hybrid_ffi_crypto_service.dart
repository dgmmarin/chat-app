import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../core/errors.dart';
import '../../core/result.dart';
import '../../domain/entities/prekey_bundle.dart';
import '../../domain/repositories/key_repository.dart';
import '../storage/secure_key_store.dart';
import 'crypto_service.dart';
import 'native/diverse_crypto_ffi.dart';

/// Real (spike-grade) CryptoService backed by the Rust hybrid X25519+ML-KEM
/// FFI. Unlike [FakeCryptoService], two devices derive a genuine shared key
/// from each other's published prekeys — so cross-device messages decrypt
/// correctly.
///
/// Protocol (one-shot hybrid PQXDH; NOT a full Double Ratchet — see
/// LIBSIGNAL_INTEGRATION_PLAN.md): the initiator runs `dc_initiator` against the
/// recipient's bundle and prepends a handshake header to the envelope:
///
///   [version(1)][ecKeyId(2 BE)][pqKeyId(2 BE)][ephemeral(32)][kemCiphertext(1088)][aead...]
///
/// The recipient reads the key ids, loads the matching private keys it persisted
/// at onboarding, runs `dc_responder`, and AEAD-decrypts. No prior
/// `establishSession` round-trip is required, which fits the existing send path.
class HybridFfiCryptoService implements CryptoService {
  static const _version = 1;
  static const _ecPrivPrefix = 'com.diversechat.hybrid.ecpriv_';
  static const _pqPrivPrefix = 'com.diversechat.hybrid.pqpriv_';
  static const _idPubKey = 'com.diversechat.hybrid.identity_pub';
  static const _headerLen =
      1 + 2 + 2 + DiverseCryptoFfi.x25519Len + DiverseCryptoFfi.mlkemCtLen;

  final DiverseCryptoFfi _ffi;
  final SecureKeyStore _store;
  final KeyRepository Function() _keys;
  final _rng = Random.secure();
  final _sessions = <String, _Session>{}; // peerId -> derived state (sender side)

  HybridFfiCryptoService({
    required DiverseCryptoFfi ffi,
    required SecureKeyStore store,
    required KeyRepository Function() keys,
  })  : _ffi = ffi,
        _store = store,
        _keys = keys;

  @override
  Future<Result<KeyUpload>> generateIdentity(int registrationId) async {
    try {
      // Signed prekeys (keyId 1).
      final (ecPriv, ecPub) = _ffi.x25519Keypair();
      final (pqDk, pqEk) = _ffi.mlkemKeypair();
      await _save(_ecPrivPrefix, 1, ecPriv);
      await _save(_pqPrivPrefix, 1, pqDk);
      await _store.saveBytes(_idPubKey, ecPub);

      // A small batch of one-time prekeys (keyIds 100..104).
      final ecOneTime = <EcPrekey>[];
      final pqOneTime = <PqPrekey>[];
      for (var i = 0; i < 5; i++) {
        final keyId = 100 + i;
        final (otEcPriv, otEcPub) = _ffi.x25519Keypair();
        final (otPqDk, otPqEk) = _ffi.mlkemKeypair();
        await _save(_ecPrivPrefix, keyId, otEcPriv);
        await _save(_pqPrivPrefix, keyId, otPqDk);
        ecOneTime.add(EcPrekey(keyId: keyId, publicKey: otEcPub));
        pqOneTime.add(PqPrekey(keyId: keyId, kemPublicKey: otPqEk));
      }

      return Ok(KeyUpload(
        identityKey: ecPub,
        ecSignedPrekey:
            EcSignedPrekey(keyId: 1, publicKey: ecPub, signature: _sig(64)),
        pqSignedPrekey:
            PqSignedPrekey(keyId: 1, kemPublicKey: pqEk, signature: _sig(64)),
        ecOneTimePrekeys: ecOneTime,
        pqOneTimePrekeys: pqOneTime,
      ));
    } catch (e) {
      return Err(CryptoError('generateIdentity failed: $e'));
    }
  }

  @override
  Future<Result<KeyUpload>> generateOneTimePrekeys(int count) async {
    try {
      final ecOneTime = <EcPrekey>[];
      final pqOneTime = <PqPrekey>[];
      for (var i = 0; i < count; i++) {
        final keyId = 1000 + i;
        final (ecPriv, ecPub) = _ffi.x25519Keypair();
        final (pqDk, pqEk) = _ffi.mlkemKeypair();
        await _save(_ecPrivPrefix, keyId, ecPriv);
        await _save(_pqPrivPrefix, keyId, pqDk);
        ecOneTime.add(EcPrekey(keyId: keyId, publicKey: ecPub));
        pqOneTime.add(PqPrekey(keyId: keyId, kemPublicKey: pqEk));
      }
      return Ok(KeyUpload(
        identityKey: Uint8List(0),
        ecSignedPrekey:
            EcSignedPrekey(keyId: 0, publicKey: Uint8List(0), signature: Uint8List(0)),
        pqSignedPrekey:
            PqSignedPrekey(keyId: 0, kemPublicKey: Uint8List(0), signature: Uint8List(0)),
        ecOneTimePrekeys: ecOneTime,
        pqOneTimePrekeys: pqOneTime,
      ));
    } catch (e) {
      return Err(CryptoError('generateOneTimePrekeys failed: $e'));
    }
  }

  @override
  Future<Result<SessionId>> establishSession(
      String remoteUserId, PrekeyBundle bundle) async {
    final r = _initiate(bundle);
    if (r.isErr) return Err(r.error);
    _sessions[remoteUserId] = r.value;
    return Ok('session_$remoteUserId');
  }

  @override
  Future<Result<Uint8List>> encrypt(String plaintext, SessionId sessionId) async {
    try {
      final peerId = _peer(sessionId);
      var session = _sessions[peerId];
      if (session == null) {
        final bundleRes = await _keys().fetchBundle(peerId);
        if (bundleRes.isErr) return Err(bundleRes.error);
        final init = _initiate(bundleRes.value);
        if (init.isErr) return Err(init.error);
        session = init.value;
        _sessions[peerId] = session;
      }
      final aead = _ffi.aeadEncrypt(session.key, utf8.encode(plaintext));
      final out = BytesBuilder();
      out.add(session.header);
      out.add(aead);
      return Ok(out.toBytes());
    } catch (e) {
      return Err(CryptoError('encrypt failed: $e'));
    }
  }

  @override
  Future<Result<String>> decrypt(Uint8List ciphertext, SessionId sessionId) async {
    try {
      if (ciphertext.length < _headerLen + DiverseCryptoFfi.aeadOverhead) {
        return const Err(CryptoError('envelope too short for handshake header'));
      }
      final view = ByteData.sublistView(ciphertext);
      if (view.getUint8(0) != _version) {
        return const Err(CryptoError('unknown crypto envelope version'));
      }
      final ecKeyId = view.getUint16(1);
      final pqKeyId = view.getUint16(3);
      var off = 5;
      final eph = ciphertext.sublist(off, off + DiverseCryptoFfi.x25519Len);
      off += DiverseCryptoFfi.x25519Len;
      final ct = ciphertext.sublist(off, off + DiverseCryptoFfi.mlkemCtLen);
      off += DiverseCryptoFfi.mlkemCtLen;
      final aead = ciphertext.sublist(off);

      final ecPriv = await _load(_ecPrivPrefix, ecKeyId);
      final pqDk = await _load(_pqPrivPrefix, pqKeyId);
      if (ecPriv == null || pqDk == null) {
        return const Err(CryptoError('no private prekey for handshake key ids'));
      }
      final key = _ffi.responder(ecPriv, pqDk, eph, ct);
      final pt = _ffi.aeadDecrypt(key, aead);
      return Ok(utf8.decode(pt));
    } catch (e) {
      return Err(CryptoError('decrypt failed: $e'));
    }
  }

  @override
  Future<Result<String>> safetyNumber(String localId, String remoteId) async {
    final ids = [localId, remoteId]..sort();
    final pub = await _store.loadBytes(_idPubKey);
    final material = utf8.encode(ids.join('|')) +
        (pub.isOk ? pub.value : Uint8List(0));
    // Group a digest into 12 five-digit blocks, Signal-style.
    var h = 0x811c9dc5;
    for (final b in material) {
      h = (h ^ b) * 0x01000193 & 0xffffffff;
    }
    final sb = StringBuffer();
    for (var i = 0; i < 12; i++) {
      h = (h * 0x01000193 + i) & 0xffffffff;
      sb.write((h % 100000).toString().padLeft(5, '0'));
      if (i % 4 == 3 && i != 11) sb.write(' ');
    }
    return Ok(sb.toString());
  }

  // ── internals ──────────────────────────────────────────────────────────────

  Result<_Session> _initiate(PrekeyBundle bundle) {
    final pq = bundle.pqPrekey;
    if (pq == null) {
      return const Err(CryptoError('bundle has no PQ prekey'));
    }
    final ecPub = bundle.ecOneTimePrekey?.publicKey ??
        bundle.ecSignedPrekey.publicKey;
    final ecKeyId =
        bundle.ecOneTimePrekey?.keyId ?? bundle.ecSignedPrekey.keyId;
    final (eph, ct, key) = _ffi.initiator(ecPub, pq.kemPublicKey);

    final header = Uint8List(_headerLen);
    final bd = ByteData.sublistView(header);
    bd.setUint8(0, _version);
    bd.setUint16(1, ecKeyId);
    bd.setUint16(3, pq.keyId);
    header.setRange(5, 5 + DiverseCryptoFfi.x25519Len, eph);
    header.setRange(5 + DiverseCryptoFfi.x25519Len, _headerLen, ct);
    return Ok(_Session(key: key, header: header));
  }

  String _peer(String sessionId) =>
      sessionId.startsWith('session_') ? sessionId.substring(8) : sessionId;

  Future<void> _save(String prefix, int keyId, Uint8List value) async {
    final r = await _store.saveBytes('$prefix$keyId', value);
    if (r.isErr) throw StateError('persist $prefix$keyId: ${r.error}');
  }

  Future<Uint8List?> _load(String prefix, int keyId) async {
    final r = await _store.loadBytes('$prefix$keyId');
    return r.isOk && r.value.isNotEmpty ? r.value : null;
  }

  Uint8List _sig(int n) =>
      Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));
}

class _Session {
  final Uint8List key;
  final Uint8List header;
  _Session({required this.key, required this.header});
}
