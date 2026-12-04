import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';
import 'ui/setup_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LifeCacheApp());
  appState.init(); // open the database and load saved events
}

class LifeCacheApp extends StatelessWidget {
  const LifeCacheApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LifeCache',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF3B5BA9), useMaterial3: true),
      home: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          if (!appState.ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          // First launch: offer the one-time model download.
          return appState.setupDone ? const HomeScreen() : const SetupScreen();
        },
      ),
    );
  }
}
