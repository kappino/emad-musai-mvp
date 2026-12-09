import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'providers/curator_auth_provider.dart';
import 'repositories/fastapi_museum_repository.dart';
import 'repositories/museum_repository.dart';
import 'repositories/supabase_museum_repository.dart';
import 'screens/catalog_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');

  if (AppConfig.useSupabase && AppConfig.supabaseUrl.isNotEmpty) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
    );
  }

  final MuseumRepository repo = AppConfig.useSupabase
      ? SupabaseMuseumRepository()
      : FastApiMuseumRepository();
  final auth = CuratorAuthProvider(repo);
  await auth.restore();

  runApp(MusAiApp(repo: repo, auth: auth));
}

class MusAiApp extends StatelessWidget {
  final MuseumRepository repo;
  final CuratorAuthProvider auth;

  const MusAiApp({super.key, required this.repo, required this.auth});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<MuseumRepository>.value(value: repo),
        ChangeNotifierProvider<CuratorAuthProvider>.value(value: auth),
      ],
      child: MaterialApp(
        title: 'MusAI · MANN Napoli',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF0F766E),
            brightness: Brightness.light,
          ),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
          snackBarTheme: const SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
          ),
        ),
        home: const CatalogScreen(),
      ),
    );
  }
}
