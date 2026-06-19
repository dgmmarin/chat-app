import '../repositories/auth_repository.dart';
import '../../core/errors.dart';
import '../../core/result.dart';

class RegisterUseCase {
  final AuthRepository _auth;
  const RegisterUseCase(this._auth);

  Future<Result<void>> call(String identifier, String transport) {
    if (identifier.trim().isEmpty) {
      return Future.value(const Err(ValidationError('identifier', 'Identifier is required')));
    }
    if (transport != 'sms' && transport != 'email') {
      return Future.value(const Err(ValidationError('transport', 'Transport must be sms or email')));
    }
    return _auth.register(identifier.trim(), transport);
  }
}
