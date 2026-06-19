import '../repositories/auth_repository.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../entities/token_pair.dart';

class VerifyUseCase {
  final AuthRepository _auth;
  const VerifyUseCase(this._auth);

  Future<Result<TokenPair>> call(String identifier, String code, int registrationId) {
    if (code.trim().length != 6) {
      return Future.value(const Err(ValidationError('code', 'Code must be 6 digits')));
    }
    return _auth.verify(identifier, code.trim(), registrationId);
  }
}
