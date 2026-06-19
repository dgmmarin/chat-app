import '../../core/result.dart';
import '../../domain/entities/token_pair.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../services/network/api_client.dart';
import '../../services/storage/secure_key_store.dart';

class AuthRepositoryImpl implements AuthRepository {
  final ApiClient _api;
  final SecureKeyStore _keyStore;

  const AuthRepositoryImpl(this._api, this._keyStore);

  @override
  Future<Result<void>> register(String identifier, String transport) =>
      _api.register(identifier, transport);

  @override
  Future<Result<TokenPair>> verify(
      String identifier, String code, int registrationId) async {
    final result = await _api.verify(identifier, code, registrationId);
    if (result.isOk) {
      await _keyStore.saveString(
          SecureKeyStore.accessToken(), result.value.accessToken);
      await _keyStore.saveString(
          SecureKeyStore.refreshToken(), result.value.refreshToken);
    }
    return result;
  }

  @override
  Future<Result<TokenPair>> refresh(String refreshToken) async {
    final result = await _api.refresh(refreshToken);
    if (result.isOk) {
      await _keyStore.saveString(
          SecureKeyStore.accessToken(), result.value.accessToken);
      await _keyStore.saveString(
          SecureKeyStore.refreshToken(), result.value.refreshToken);
    }
    return result;
  }

  @override
  Future<Result<void>> deleteAccount() async {
    final result = await _api.deleteAccount();
    if (result.isOk) await _keyStore.deleteAll();
    return result;
  }
}
