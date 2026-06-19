import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../home/home_screen.dart';
import '../cubit/key_setup_cubit.dart';
import '../cubit/key_setup_state.dart';

class KeySetupScreen extends StatefulWidget {
  final int registrationId;
  const KeySetupScreen({super.key, required this.registrationId});

  @override
  State<KeySetupScreen> createState() => _KeySetupScreenState();
}

class _KeySetupScreenState extends State<KeySetupScreen> {
  @override
  void initState() {
    super.initState();
    // Start key generation automatically
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<KeySetupCubit>().generateAndUpload();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocConsumer<KeySetupCubit, KeySetupState>(
        listener: (context, state) {
          if (state is KeySetupComplete) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const HomeScreen()),
              (_) => false,
            );
          }
        },
        builder: (context, state) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_outline, size: 64),
                const SizedBox(height: 24),
                Text(
                  switch (state) {
                    KeySetupInitial() => 'Setting up encryption…',
                    KeySetupGenerating() => 'Generating keys…',
                    KeySetupUploading() => 'Uploading public keys…',
                    KeySetupComplete() => 'Done!',
                    KeySetupFailure(error: final e) => 'Error: ${e.message}',
                  },
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (state is KeySetupFailure)
                  ElevatedButton(
                    onPressed: () =>
                        context.read<KeySetupCubit>().generateAndUpload(),
                    child: const Text('Retry'),
                  )
                else if (state is! KeySetupComplete)
                  const CircularProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
