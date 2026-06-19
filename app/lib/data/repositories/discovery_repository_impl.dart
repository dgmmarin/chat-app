import '../../core/errors.dart';
import '../../core/result.dart';
import '../../domain/repositories/discovery_repository.dart';
import '../../services/network/api_client.dart';

class DiscoveryRepositoryImpl implements DiscoveryRepository {
  final ApiClient _api;
  const DiscoveryRepositoryImpl(this._api);

  @override
  Future<Result<DiscoveredUser>> lookupByHash(String hash) async {
    final r = await _api.lookupByHash(hash);
    if (r.isErr) return Err(r.error);
    return Ok(DiscoveredUser(r.value));
  }

  @override
  Future<Result<Map<String, DiscoveredUser>>> batchLookup(
      List<String> hashes) async {
    final r = await _api.batchLookup(hashes);
    if (r.isErr) return Err(r.error);
    return Ok(r.value.map((k, v) => MapEntry(k, DiscoveredUser(v))));
  }

  @override
  Future<Result<String>> getMyAccountId() => _api.getMyAccountId();
}
