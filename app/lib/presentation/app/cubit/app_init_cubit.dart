import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/result.dart';
import '../../../domain/repositories/key_repository.dart';
import '../../../domain/use_cases/replenish_prekeys_use_case.dart';
import '../../../services/storage/secure_key_store.dart';
import 'app_init_state.dart';

class AppInitCubit extends Cubit<AppInitState> {
  final SecureKeyStore _keyStore;
  final ReplenishPrekeysUseCase _replenish;

  AppInitCubit({
    required SecureKeyStore keyStore,
    required ReplenishPrekeysUseCase replenish,
  })  : _keyStore = keyStore,
        _replenish = replenish,
        super(const AppInitLoading());

  Future<void> init() async {
    final tokenResult =
        await _keyStore.loadString(SecureKeyStore.accessToken());
    if (tokenResult.isOk && tokenResult.value.isNotEmpty) {
      // Fire-and-forget prekey replenishment — never block startup
      _replenish.callIfNeeded().ignore();
      emit(const AppInitAuthenticated());
    } else {
      emit(const AppInitUnauthenticated());
    }
  }
}
