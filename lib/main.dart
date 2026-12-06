import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';
import 'ui/lock_screen.dart';
import 'ui/setup_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LifeCacheApp());
  appState.init(); // open the database and load saved events
}

class LifeCacheApp extends StatefulWidget {
  const LifeCacheApp({super.key});

  @override
  State<LifeCacheApp> createState() => _LifeCacheAppState();
}

class _LifeCacheAppState extends State<LifeCacheApp> {
  // Lock again whenever the app is hidden (home button, app switcher).
  final _life = AppLifecycleListener(onHide: () => appState.relock());

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LifeCache',
      debugShowCheckedModeBanner: false,
      // Evidence-journal look: warm paper background, deep ink colour, serif headings.
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF2E3A59),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF4EFE6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF4EFE6),
          titleTextStyle: TextStyle(fontFamily: 'serif', fontSize: 22, fontWeight: FontWeight.w700, color: Color(0xFF1F2638)),
        ),
      ),
      // The lock screen sits on top of every page, so nothing shows behind it.
      builder: (context, child) => ListenableBuilder(
        listenable: appState,
        builder: (context, _) => Stack(children: [
          child!,
          if (appState.locked) const LockScreen(),
        ]),
      ),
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
