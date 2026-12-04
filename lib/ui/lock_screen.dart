import 'package:flutter/material.dart';

import '../app_state.dart';

/// Covers the whole app until the fingerprint (or phone PIN) check passes.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  @override
  void initState() {
    super.initState();
    // Ask for the fingerprint straight away, after the first frame is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => appState.unlock());
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 56),
            const SizedBox(height: 12),
            Text('LifeCache is locked', style: t.titleLarge),
            const SizedBox(height: 8),
            const Text('Your memories stay on this phone. Unlock to see them.', textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: appState.unlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Unlock'),
            ),
            if (appState.lockError.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(appState.lockError, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ]),
        ),
      ),
    );
  }
}
