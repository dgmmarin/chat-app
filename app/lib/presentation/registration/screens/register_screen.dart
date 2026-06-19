import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/di.dart';
import '../../../domain/repositories/key_repository.dart';
import '../../../services/crypto/crypto_service.dart';
import '../../onboarding/cubit/key_setup_cubit.dart';
import '../../onboarding/screens/key_setup_screen.dart';
import '../cubit/registration_cubit.dart';
import '../cubit/registration_state.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _identifierCtrl = TextEditingController();
  String _transport = 'sms';

  @override
  void dispose() {
    _identifierCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign up')),
      body: BlocConsumer<RegistrationCubit, RegistrationState>(
        listener: (context, state) {
          if (state is RegistrationFailure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.error.message)),
            );
          }
          if (state is RegistrationSuccess) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => BlocProvider(
                  create: (_) => KeySetupCubit(
                    crypto: getIt<CryptoService>(),
                    keys: getIt<KeyRepository>(),
                    registrationId: 12345,
                  ),
                  child: const KeySetupScreen(registrationId: 12345),
                ),
              ),
            );
          }
        },
        builder: (context, state) {
          if (state is RegistrationCodeSent) {
            return _VerifyView(identifier: state.identifier);
          }
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextField(
                  controller: _identifierCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Phone or email'),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 12),
                DropdownButton<String>(
                  value: _transport,
                  items: const [
                    DropdownMenuItem(value: 'sms', child: Text('SMS')),
                    DropdownMenuItem(value: 'email', child: Text('Email')),
                  ],
                  onChanged: (v) => setState(() => _transport = v!),
                ),
                const SizedBox(height: 24),
                if (state is RegistrationLoading)
                  const CircularProgressIndicator()
                else
                  ElevatedButton(
                    onPressed: () => context
                        .read<RegistrationCubit>()
                        .requestCode(_identifierCtrl.text, _transport),
                    child: const Text('Send code'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _VerifyView extends StatefulWidget {
  final String identifier;
  const _VerifyView({required this.identifier});

  @override
  State<_VerifyView> createState() => _VerifyViewState();
}

class _VerifyViewState extends State<_VerifyView> {
  final _codeCtrl = TextEditingController();

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RegistrationCubit, RegistrationState>(
      builder: (context, state) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Enter code sent to ${widget.identifier}'),
            const SizedBox(height: 12),
            TextField(
              controller: _codeCtrl,
              decoration: const InputDecoration(labelText: '6-digit code'),
              keyboardType: TextInputType.number,
              maxLength: 6,
            ),
            const SizedBox(height: 24),
            if (state is RegistrationLoading)
              const CircularProgressIndicator()
            else
              ElevatedButton(
                onPressed: () => context
                    .read<RegistrationCubit>()
                    .submitCode(_codeCtrl.text, 12345),
                child: const Text('Verify'),
              ),
          ],
        ),
      ),
    );
  }
}
