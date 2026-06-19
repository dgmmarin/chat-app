import '../../core/result.dart';
import '../entities/prekey_bundle.dart';

class KeyCount {
  final int ecOneTimePrekeys;
  final int pqOneTimePrekeys;
  final bool lowPrekeys;
  const KeyCount({required this.ecOneTimePrekeys, required this.pqOneTimePrekeys, required this.lowPrekeys});
}

abstract class KeyRepository {
  Future<Result<void>> uploadKeys(KeyUpload upload);
  Future<Result<PrekeyBundle>> fetchBundle(String userId);
  Future<Result<KeyCount>> getCount();
}
