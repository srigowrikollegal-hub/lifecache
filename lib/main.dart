import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';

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
        builder: (context, _) =>
            appState.ready ? const HomeScreen() : const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
    );
  }
}
