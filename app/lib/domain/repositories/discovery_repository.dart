import '../../core/result.dart';

class DiscoveredUser {
  final String accountId;
  const DiscoveredUser(this.accountId);
}

abstract class DiscoveryRepository {
  /// Returns accountId for the given identifier hash, or NotFoundError.
  Future<Result<DiscoveredUser>> lookupByHash(String hash);

  /// Batch-lookup: returns a map of hash → DiscoveredUser for registered users.
  Future<Result<Map<String, DiscoveredUser>>> batchLookup(List<String> hashes);

  /// Returns the current user's own accountId.
  Future<Result<String>> getMyAccountId();
}
