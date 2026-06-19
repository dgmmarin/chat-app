import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import 'secure_key_store.dart';

class FlutterSecureKeyStore implements SecureKeyStore {
  final FlutterSecureStorage _storage;

  FlutterSecureKeyStore()
      : _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(encryptedSharedPreferences: true),
          iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
        );

  @override
  Future<Result<void>> saveBytes(String key, Uint8List value) async {
    try {
      await _storage.write(key: key, value: base64.encode(value));
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('saveBytes failed: $e'));
    }
  }

  @override
  Future<Result<Uint8List>> loadBytes(String key) async {
    try {
      final val = await _storage.read(key: key);
      if (val == null) return Err(NotFoundError('Key not found: $key'));
      return Ok(base64.decode(val));
    } catch (e) {
      return Err(StorageError('loadBytes failed: $e'));
    }
  }

  @override
  Future<Result<void>> saveString(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('saveString failed: $e'));
    }
  }

  @override
  Future<Result<String>> loadString(String key) async {
    try {
      final val = await _storage.read(key: key);
      if (val == null) return Err(NotFoundError('Key not found: $key'));
      return Ok(val);
    } catch (e) {
      return Err(StorageError('loadString failed: $e'));
    }
  }

  @override
  Future<Result<void>> delete(String key) async {
    try {
      await _storage.delete(key: key);
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('delete failed: $e'));
    }
  }

  @override
  Future<Result<void>> deleteAll() async {
    try {
      await _storage.deleteAll();
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('deleteAll failed: $e'));
    }
  }

  @override
  Future<Result<bool>> contains(String key) async {
    try {
      return Ok(await _storage.containsKey(key: key));
    } catch (e) {
      return Err(StorageError('contains failed: $e'));
    }
  }
}
