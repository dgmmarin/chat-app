import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/di.dart';
import 'domain/use_cases/register_use_case.dart';
import 'domain/use_cases/replenish_prekeys_use_case.dart';
import 'domain/use_cases/verify_use_case.dart';
import 'presentation/app/cubit/app_init_cubit.dart';
import 'presentation/app/cubit/app_init_state.dart';
import 'presentation/app/screens/splash_screen.dart';
import 'presentation/home/home_screen.dart';
import 'presentation/onboarding/cubit/key_setup_cubit.dart';
import 'presentation/registration/cubit/registration_cubit.dart';
import 'presentation/registration/screens/register_screen.dart';
import 'services/crypto/crypto_service.dart';
import 'services/storage/secure_key_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  setupDependencies(
    apiBaseUrl: const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8080',
    ),
  );
  runApp(const DiverseChatApp());
}

class DiverseChatApp extends StatelessWidget {
  const DiverseChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Diverse Chat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF25D366), // WhatsApp green
        useMaterial3: true,
      ),
      home: BlocProvider(
        create: (_) => AppInitCubit(
          keyStore: getIt<SecureKeyStore>(),
          replenish: getIt<ReplenishPrekeysUseCase>(),
        )..init(),
        child: BlocBuilder<AppInitCubit, AppInitState>(
          builder: (context, state) => switch (state) {
            AppInitLoading() => const SplashScreen(),
            AppInitUnauthenticated() => BlocProvider(
                create: (_) => RegistrationCubit(
                  register: getIt<RegisterUseCase>(),
                  verify: getIt<VerifyUseCase>(),
                ),
                child: const RegisterScreen(),
              ),
            // Authenticated → HomeScreen owns both Chats + Contacts tabs
            AppInitAuthenticated() => const HomeScreen(),
          },
        ),
      ),
    );
  }
}
