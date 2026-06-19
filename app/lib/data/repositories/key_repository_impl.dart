import '../../core/result.dart';
import '../../domain/entities/prekey_bundle.dart';
import '../../domain/repositories/key_repository.dart';
import '../../services/network/api_client.dart';

class KeyRepositoryImpl implements KeyRepository {
  final ApiClient _api;
  const KeyRepositoryImpl(this._api);

  @override
  Future<Result<void>> uploadKeys(KeyUpload upload) => _api.uploadKeys(upload);

  @override
  Future<Result<PrekeyBundle>> fetchBundle(String userId) =>
      _api.fetchBundle(userId);

  @override
  Future<Result<KeyCount>> getCount() => _api.getKeyCount();
}
