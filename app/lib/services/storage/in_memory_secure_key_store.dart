import 'dart:typed_data';
import '../../core/errors.dart';
import '../../core/result.dart';
import 'secure_key_store.dart';

/// In-memory fake for tests. Never use in production.
class InMemorySecureKeyStore implements SecureKeyStore {
  final _store = <String, Uint8List>{};

  @override
  Future<Result<void>> saveBytes(String key, Uint8List value) async {
    _store[key] = Uint8List.fromList(value);
    return const Ok(null);
  }

  @override
  Future<Result<Uint8List>> loadBytes(String key) async {
    final val = _store[key];
    if (val == null) return Err(NotFoundError('Key not found: $key'));
    return Ok(Uint8List.fromList(val));
  }

  @override
  Future<Result<void>> saveString(String key, String value) async {
    _store[key] = Uint8List.fromList(value.codeUnits);
    return const Ok(null);
  }

  @override
  Future<Result<String>> loadString(String key) async {
    final val = _store[key];
    if (val == null) return Err(NotFoundError('Key not found: $key'));
    return Ok(String.fromCharCodes(val));
  }

  @override
  Future<Result<void>> delete(String key) async {
    _store.remove(key);
    return const Ok(null);
  }

  @override
  Future<Result<void>> deleteAll() async {
    _store.clear();
    return const Ok(null);
  }

  @override
  Future<Result<bool>> contains(String key) async {
    return Ok(_store.containsKey(key));
  }

  /// Test helper: assert no key with [predicate] exists (log-leak check).
  bool containsAnyMatching(bool Function(String) predicate) =>
      _store.keys.any(predicate);
}
