import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/result.dart';
import '../../../domain/use_cases/register_use_case.dart';
import '../../../domain/use_cases/verify_use_case.dart';
import 'registration_state.dart';

class RegistrationCubit extends Cubit<RegistrationState> {
  final RegisterUseCase _register;
  final VerifyUseCase _verify;
  String? _pendingIdentifier;

  RegistrationCubit({
    required RegisterUseCase register,
    required VerifyUseCase verify,
  })  : _register = register,
        _verify = verify,
        super(const RegistrationInitial());

  Future<void> requestCode(String identifier, String transport) async {
    emit(const RegistrationLoading());
    final result = await _register(identifier, transport);
    result.fold(
      (_) {
        _pendingIdentifier = identifier;
        emit(RegistrationCodeSent(identifier));
      },
      (error) => emit(RegistrationFailure(error)),
    );
  }

  Future<void> submitCode(String code, int registrationId) async {
    final identifier = _pendingIdentifier;
    if (identifier == null) return;
    emit(const RegistrationLoading());
    final result = await _verify(identifier, code, registrationId);
    result.fold(
      (_) => emit(const RegistrationSuccess()),
      (error) => emit(RegistrationFailure(error)),
    );
  }
}
