/// Modulo: undefined
///
/// La schermata coordina stato applicativo, caricamento e navigazione; i componenti figli
/// ricevono dati già preparati e comunicano gli eventi tramite callback.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/curator_auth_provider.dart';
import '../providers/visit_plan_provider.dart';
import '../theme/museum_theme.dart';
import '../widgets/assistant/museum_assistant_sheet.dart';
import 'catalog_screen.dart';
import 'curator_dashboard_screen.dart';
import 'curator_login_screen.dart';
import 'route_map_screen.dart';

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  void _openAssistant(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const MuseumAssistantSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = context.watch<VisitPlanProvider>();
    final auth = context.watch<CuratorAuthProvider>();
    final accent = MuseumTheme.accentFor(plan.isUffizi);

    final screens = <Widget>[
      const CatalogScreen(),
      RouteMapScreen(
        key: ValueKey(plan.activeMuseumId),
        isActive: plan.activeTab == 1,
      ),
      auth.isLoggedIn
          ? CuratorDashboardScreen(key: ValueKey(plan.activeMuseumId))
          : const CuratorLoginScreen(),
    ];

    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(index: plan.activeTab, children: screens),
          // Bolla dell'assistente sempre raggiungibile nelle sezioni Visita e Mappa.
          if (plan.activeTab != 2)
            Positioned(
              right: 16,
              bottom: 16,
              child: Material(
                color: accent,
                elevation: 4,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _openAssistant(context),
                  child: const SizedBox(
                    width: 54,
                    height: 54,
                    child: Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: MuseumTheme.border, width: 1)),
        ),
        child: NavigationBar(
          selectedIndex: plan.activeTab,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          indicatorColor: accent.withValues(alpha: 0.12),
          height: 62,
          onDestinationSelected: plan.setTab,
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.museum_outlined),
              selectedIcon: Icon(Icons.museum, color: accent),
              label: 'Visita',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: plan.focusIds.isNotEmpty,
                backgroundColor: accent,
                label: Text('${plan.focusIds.length}'),
                child: const Icon(Icons.map_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: plan.focusIds.isNotEmpty,
                backgroundColor: accent,
                label: Text('${plan.focusIds.length}'),
                child: Icon(Icons.map_rounded, color: accent),
              ),
              label: 'Mappa',
            ),
            NavigationDestination(
              icon: Icon(
                auth.isLoggedIn
                    ? Icons.person_outline_rounded
                    : Icons.lock_outline_rounded,
              ),
              selectedIcon: Icon(
                auth.isLoggedIn ? Icons.person_rounded : Icons.lock_rounded,
                color: accent,
              ),
              label: 'Curatore',
            ),
          ],
        ),
      ),
    );
  }
}
