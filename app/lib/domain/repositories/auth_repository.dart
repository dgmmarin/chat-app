import '../../core/result.dart';
import '../entities/token_pair.dart';

abstract class AuthRepository {
  Future<Result<void>> register(String identifier, String transport);
  Future<Result<TokenPair>> verify(String identifier, String code, int registrationId);
  Future<Result<TokenPair>> refresh(String refreshToken);
  Future<Result<void>> deleteAccount();
}
