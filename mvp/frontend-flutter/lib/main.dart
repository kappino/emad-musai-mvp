import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'providers/curator_auth_provider.dart';
import 'providers/visit_plan_provider.dart';
import 'repositories/fastapi_museum_repository.dart';
import 'repositories/museum_repository.dart';
import 'repositories/supabase_museum_repository.dart';
import 'screens/home_shell.dart';
import 'theme/museum_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');
  await AppConfig.loadRuntimeOverrides();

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

  String initialMuseum = 'mann';
  int initialTab = 0;
  if (kIsWeb) {
    final qp = Uri.base.queryParameters;
    if (qp['museum'] == 'uffizi') initialMuseum = 'uffizi';
    if (qp['tab'] == 'map') initialTab = 1;
    if (qp['tab'] == 'curator') initialTab = 2;
  }

  runApp(
    MusAiApp(
      repo: repo,
      auth: auth,
      initialMuseumId: initialMuseum,
      initialTab: initialTab,
    ),
  );
}

class MusAiApp extends StatelessWidget {
  final MuseumRepository repo;
  final CuratorAuthProvider auth;
  final String initialMuseumId;
  final int initialTab;

  const MusAiApp({
    super.key,
    required this.repo,
    required this.auth,
    this.initialMuseumId = 'mann',
    this.initialTab = 0,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<MuseumRepository>.value(value: repo),
        ChangeNotifierProvider<CuratorAuthProvider>.value(value: auth),
        ChangeNotifierProvider<VisitPlanProvider>(
          create: (_) => VisitPlanProvider(
            initialMuseumId: initialMuseumId,
            initialTab: initialTab,
          ),
        ),
      ],
      child: Consumer<VisitPlanProvider>(
        builder: (context, plan, _) {
          return MaterialApp(
            title: 'MusAI · MANN & Uffizi',
            debugShowCheckedModeBanner: false,
            theme: MuseumTheme.buildTheme(isUffizi: plan.isUffizi),
            builder: (context, child) {
              if (!kIsWeb || child == null) {
                return child ?? const SizedBox.shrink();
              }
              return LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth <= 560) return child;
                  return ColoredBox(
                    color: const Color(0xFFE9E5DC),
                    child: Center(
                      child: Container(
                        width: 460,
                        height: constraints.maxHeight,
                        decoration: BoxDecoration(
                          border: Border.symmetric(
                            vertical: BorderSide(
                              color: Colors.black.withValues(alpha: 0.08),
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.10),
                              blurRadius: 32,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: child,
                      ),
                    ),
                  );
                },
              );
            },
            home: const HomeShell(),
          );
        },
      ),
    );
  }
}
