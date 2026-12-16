import 'package:flutter/material.dart';

import 'src/app_state.dart';
import 'src/settings_store.dart';
import 'src/ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await SettingsStore.load();
  final app = AppState(settings);
  await app.loadPlugins();
  runApp(ConstableApp(app: app));
}

class ConstableApp extends StatelessWidget {
  final AppState app;
  const ConstableApp({super.key, required this.app});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Constable',
        debugShowCheckedModeBanner: false,
        navigatorKey: app.navigatorKey,
        scaffoldMessengerKey: app.messengerKey,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3F6FD8), brightness: Brightness.dark),
          visualDensity: VisualDensity.compact,
          useMaterial3: true,
        ),
        home: Shell(app: app),
      );
}
