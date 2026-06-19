import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/result.dart';
import '../../../services/crypto/crypto_service.dart';
import 'safety_number_state.dart';

class SafetyNumberCubit extends Cubit<SafetyNumberState> {
  final CryptoService _crypto;

  SafetyNumberCubit(this._crypto) : super(const SafetyNumberInitial());

  Future<void> compute(String localId, String remoteId) async {
    emit(const SafetyNumberLoading());
    final result = await _crypto.safetyNumber(localId, remoteId);
    result.fold(
      (fp) => emit(SafetyNumberLoaded(fingerprint: fp)),
      (err) => emit(SafetyNumberError(err)),
    );
  }

  void markVerified() {
    if (state is SafetyNumberLoaded) {
      emit(SafetyNumberLoaded(
        fingerprint: (state as SafetyNumberLoaded).fingerprint,
        verified: true,
      ));
    }
  }
}
