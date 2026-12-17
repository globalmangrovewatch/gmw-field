import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/screens/map_screen.dart';
import 'package:gmw_mobile/features/map/services/map_session_storage.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sessionStorage = MapSessionStorage();
  final initialSession = await sessionStorage.load();
  runApp(
    ProviderScope(
      overrides: [
        mapSessionStorageProvider.overrideWithValue(sessionStorage),
        initialAppSessionProvider.overrideWithValue(initialSession),
      ],
      child: const GmwApp(),
    ),
  );
}

/// Root widget for Global Mangrove Watch Field.
class GmwApp extends StatelessWidget {
  const GmwApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Global Mangrove Watch',
      debugShowCheckedModeBanner: false,
      theme: GmwTheme.light(),
      darkTheme: GmwTheme.dark(),
      themeMode: ThemeMode.light,
      home: const MapScreen(),
    );
  }
}
