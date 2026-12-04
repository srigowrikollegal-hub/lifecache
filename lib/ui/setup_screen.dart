import 'package:flutter/material.dart';

import '../ai/ai_models.dart';
import '../app_state.dart';

/// First-launch screen: pick and download the on-device AI models once.
/// Nothing downloads until the user taps the button (models are big).
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.fromMenu = false});
  final bool fromMenu; // opened later from the menu (shows a back arrow)

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  // Long jobs may finish after the user leaves this screen: ignore updates then.
  @override
  void setState(VoidCallback fn) {
    if (mounted) super.setState(fn);
  }

  double? _ramGb;
  late LlmChoice _choice;
  bool _downloading = false;
  int _embedPct = 0, _llmPct = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _choice = appState.ai.llmChoice ?? gemma4E2b;
    deviceRamGb().then((ram) {
      if (!mounted) return; // screen was closed before RAM was read
      setState(() {
        _ramGb = ram;
        if (appState.ai.llmChoice == null) _choice = recommendedLlm(ram);
      });
    });
  }

  bool _usable(LlmChoice c) => !c.needsToken || huggingFaceToken.isNotEmpty;

  Future<void> _download() async {
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      await appState.ai.installEmbedder((p) => setState(() => _embedPct = p));
      setState(() => _embedPct = 100);
      await appState.ai.installLlm(_choice, (p) => setState(() => _llmPct = p));
      setState(() => _llmPct = 100);
      await appState.finishSetup();
      if (mounted && widget.fromMenu) Navigator.pop(context);
    } catch (e) {
      setState(() => _error = 'Download failed: $e\nCheck your internet connection and try again.');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final installed = appState.ai.llmChoice;
    return Scaffold(
      appBar: AppBar(title: const Text('On-device AI'), automaticallyImplyLeading: widget.fromMenu),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'LifeCache runs its AI on this phone. The models download once (Wi-Fi recommended), '
            'then everything works offline and no personal data leaves the phone.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _ramGb == null ? 'Phone memory: checking...' : 'Phone memory: ${_ramGb!.toStringAsFixed(1)} GB',
            style: t.bodySmall,
          ),
          const SizedBox(height: 16),
          Text('Language model', style: t.titleMedium),
          RadioGroup<LlmChoice>(
            groupValue: _choice,
            onChanged: (v) {
              if (!_downloading && v != null) setState(() => _choice = v);
            },
            child: Column(
              children: [
                for (final c in llmChoices)
                  RadioListTile<LlmChoice>(
                    value: c,
                    enabled: !_downloading && _usable(c),
                    title: Text(
                      '${c.name} · ${c.sizeLabel}${c == recommendedLlm(_ramGb) ? ' (recommended)' : ''}'
                      '${installed == c ? ' · installed' : ''}',
                    ),
                    subtitle: Text(
                      [
                        c.vision
                            ? 'Understands photos: writes a caption for each one.'
                            : 'Text only: no photo captions.',
                        if (c.needsToken && huggingFaceToken.isEmpty)
                          'Needs a HuggingFace token at build time (see PROGRESS.md).',
                      ].join(' '),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text('Embedding model', style: t.titleMedium),
          ListTile(
            title: Text('Gecko 110M · $geckoSizeLabel${appState.ai.embedderInstalled ? ' · installed' : ''}'),
            subtitle: const Text('Turns text into meaning vectors for search and for checking AI answers.'),
          ),
          const SizedBox(height: 12),
          if (_downloading || _embedPct > 0) ...[
            Text('Embedding model: $_embedPct%'),
            LinearProgressIndicator(value: _embedPct / 100),
            const SizedBox(height: 8),
            Text('${_choice.name}: $_llmPct%'),
            LinearProgressIndicator(value: _llmPct / 100),
            const SizedBox(height: 12),
          ],
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _downloading ? null : _download,
            icon: const Icon(Icons.download),
            label: Text(_downloading ? 'Downloading...' : 'Download ${_choice.sizeLabel} + $geckoSizeLabel'),
          ),
          const SizedBox(height: 8),
          if (!widget.fromMenu)
            TextButton(
              onPressed: _downloading ? null : appState.finishSetup,
              child: const Text('Skip for now (timeline works without AI)'),
            ),
        ],
      ),
    );
  }
}
