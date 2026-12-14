import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/ui/splash/splash_loading_screen.dart';

class _MountCounterHome extends StatefulWidget {
  final VoidCallback onInit;

  const _MountCounterHome({required this.onInit});

  @override
  State<_MountCounterHome> createState() => _MountCounterHomeState();
}

class _MountCounterHomeState extends State<_MountCounterHome> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Home Revealed')),
    );
  }
}

void main() {
  testWidgets('Tomo SplashLoadingScreen renders multi-ring ripples and reveals home without remounting', (WidgetTester tester) async {
    int homeInitCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: SplashLoadingScreen(
          homeOverride: _MountCounterHome(
            onInit: () => homeInitCount++,
          ),
        ),
      ),
    );

    // Home layer mounted underneath once while multi-ring circular splash plays on top
    expect(find.byType(SplashLoadingScreen), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(homeInitCount, 1);

    // Advance animation timeline past total 1900ms duration and reveal transition
    for (int i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    expect(find.text('Home Revealed'), findsOneWidget);
    expect(homeInitCount, 1);
    expect(tester.takeException(), isNull);
  });
}
