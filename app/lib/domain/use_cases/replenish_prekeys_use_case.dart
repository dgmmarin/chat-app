import '../repositories/key_repository.dart';
import '../../services/crypto/crypto_service.dart';
import '../../core/result.dart';

class ReplenishPrekeysUseCase {
  final KeyRepository _keys;
  final CryptoService _crypto;
  static const _batchSize = 50;

  const ReplenishPrekeysUseCase(this._keys, this._crypto);

  Future<Result<void>> callIfNeeded() async {
    final countResult = await _keys.getCount();
    if (countResult.isErr) return Err(countResult.error);
    final count = countResult.value;
    if (!count.lowPrekeys) return const Ok(null);
    return _replenish();
  }

  Future<Result<void>> _replenish() async {
    final genResult = await _crypto.generateOneTimePrekeys(_batchSize);
    if (genResult.isErr) return Err(genResult.error);
    return _keys.uploadKeys(genResult.value);
  }
}
