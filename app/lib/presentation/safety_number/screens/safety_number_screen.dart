import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../cubit/safety_number_cubit.dart';
import '../cubit/safety_number_state.dart';

class SafetyNumberScreen extends StatefulWidget {
  final String localId;
  final String remoteId;

  const SafetyNumberScreen({
    super.key,
    required this.localId,
    required this.remoteId,
  });

  @override
  State<SafetyNumberScreen> createState() => _SafetyNumberScreenState();
}

class _SafetyNumberScreenState extends State<SafetyNumberScreen> {
  @override
  void initState() {
    super.initState();
    context.read<SafetyNumberCubit>().compute(widget.localId, widget.remoteId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Verify safety number')),
      body: BlocBuilder<SafetyNumberCubit, SafetyNumberState>(
        builder: (context, state) => switch (state) {
          SafetyNumberInitial() || SafetyNumberLoading() =>
            const Center(child: CircularProgressIndicator()),
          SafetyNumberError(error: final e) =>
            Center(child: Text(e.message)),
          SafetyNumberLoaded(
            fingerprint: final fp,
            verified: final verified
          ) =>
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Icon(Icons.shield_outlined, size: 64),
                  const SizedBox(height: 16),
                  const Text(
                    'Compare this safety number with your contact in person, '
                    'by phone, or through another trusted channel.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  _FingerprintGrid(fingerprint: fp),
                  const SizedBox(height: 32),
                  if (verified)
                    const Chip(
                      label: Text('Verified ✓'),
                      backgroundColor: Colors.green,
                    )
                  else
                    ElevatedButton(
                      onPressed: () =>
                          context.read<SafetyNumberCubit>().markVerified(),
                      child: const Text('Mark as verified'),
                    ),
                ],
              ),
            ),
        },
      ),
    );
  }
}

class _FingerprintGrid extends StatelessWidget {
  final String fingerprint;
  const _FingerprintGrid({required this.fingerprint});

  @override
  Widget build(BuildContext context) {
    // Split fingerprint into 4-char groups for readability
    final cleaned = fingerprint.replaceAll(RegExp(r'\s'), '');
    final groups = <String>[];
    for (var i = 0; i < cleaned.length; i += 4) {
      groups.add(cleaned.substring(
          i, (i + 4).clamp(0, cleaned.length)));
    }
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: groups
          .map((g) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  g,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
              ))
          .toList(),
    );
  }
}
