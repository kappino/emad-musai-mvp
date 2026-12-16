import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/widgets/curator/curator_dashboard_overview.dart';

void main() {
  testWidgets('renders dashboard summary and forwards tab selection', (
    tester,
  ) async {
    int? selectedTab;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CuratorDashboardOverview(
            showMuseumMismatch: true,
            museumLabel: 'Uffizi',
            exhibitedCount: 8,
            totalArtworks: 10,
            totalQuestions: 14,
            tourCount: 3,
            selectedTab: 0,
            onTabSelected: (tab) => selectedTab = tab,
          ),
        ),
      ),
    );

    expect(find.textContaining('Account attivo per Uffizi'), findsOneWidget);
    expect(find.text('8/10'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);

    await tester.tap(find.text('Percorsi (3)'));
    await tester.pumpAndSettle();
    expect(selectedTab, 1);
  });
}
