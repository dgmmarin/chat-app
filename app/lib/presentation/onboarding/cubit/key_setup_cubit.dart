import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/errors.dart';
import '../../../core/result.dart';
import '../../../domain/repositories/key_repository.dart';
import '../../../services/crypto/crypto_service.dart';
import 'key_setup_state.dart';

class KeySetupCubit extends Cubit<KeySetupState> {
  final CryptoService _crypto;
  final KeyRepository _keys;
  final int registrationId;

  KeySetupCubit({
    required CryptoService crypto,
    required KeyRepository keys,
    required this.registrationId,
  })  : _crypto = crypto,
        _keys = keys,
        super(const KeySetupInitial());

  Future<void> generateAndUpload() async {
    try {
      emit(const KeySetupGenerating());
      final genResult = await _crypto.generateIdentity(registrationId);
      if (genResult.isErr) {
        emit(KeySetupFailure(genResult.error));
        return;
      }
      emit(const KeySetupUploading());
      final uploadResult = await _keys.uploadKeys(genResult.value);
      uploadResult.fold(
        (_) => emit(const KeySetupComplete()),
        (err) => emit(KeySetupFailure(err)),
      );
    } catch (e) {
      emit(KeySetupFailure(CryptoError(e.toString())));
    }
  }
}
