import 'dart:typed_data';
import '../../core/result.dart';

/// Stores private cryptographic key material in the platform key store.
/// On Android this is the Android Keystore; on iOS it is the Keychain.
/// No key bytes must ever be logged or written to ordinary storage.
abstract class SecureKeyStore {
  static const _ns = 'com.diversechat.keys.';

  static String identityPrivateKey() => '${_ns}identity_private';
  static String identityPublicKey() => '${_ns}identity_public';
  static String signedPrekeyPrivate(int keyId) => '${_ns}spk_private_$keyId';
  static String pqPrekeyPrivate(int keyId) => '${_ns}pqk_private_$keyId';
  static String accessToken() => '${_ns}access_token';
  static String refreshToken() => '${_ns}refresh_token';
  static String dbKey() => '${_ns}db_key';

  Future<Result<void>> saveBytes(String key, Uint8List value);
  Future<Result<Uint8List>> loadBytes(String key);
  Future<Result<void>> saveString(String key, String value);
  Future<Result<String>> loadString(String key);
  Future<Result<void>> delete(String key);
  Future<Result<void>> deleteAll();
  Future<Result<bool>> contains(String key);
}
