import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/ui/splash/splash_loading_screen.dart';

void main() {
  testWidgets('Tomo SplashLoadingScreen renders animated brand intro and reveals home', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const SplashLoadingScreen(
          homeOverride: Scaffold(
            body: Center(child: Text('Home Revealed')),
          ),
        ),
      ),
    );

    // Home layer mounted underneath while brand intro painter plays on top
    expect(find.byType(SplashLoadingScreen), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);

    // Advance animation timeline through disc entry, beat ripples, zoom, and circular reveal
    for (int i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    expect(find.text('Home Revealed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
