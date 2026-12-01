import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/shared/widgets/motion_blur.dart';

void main() {
  testWidgets('scroll blur turns on while scrolling and fades out afterward', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MotionBlurScrollHost(
          child: ListView.builder(
            itemCount: 30,
            itemBuilder: (_, index) =>
                SizedBox(height: 60, child: Text('Row $index')),
          ),
        ),
      ),
    );

    final filterFinder = find.byKey(
      const ValueKey('scroll-motion-blur-filter'),
    );
    expect(tester.widget<ImageFiltered>(filterFinder).enabled, isFalse);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    await gesture.moveBy(const Offset(0, -180));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 30));

    expect(tester.widget<ImageFiltered>(filterFinder).enabled, isTrue);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<ImageFiltered>(filterFinder).enabled, isFalse);
  });

  testWidgets('page transition blurs and clears the incoming page', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: const _PageTransitionHarness()));

    final filterFinder = find.byKey(const ValueKey('route-motion-blur-filter'));
    expect(tester.widget<ImageFiltered>(filterFinder).enabled, isTrue);

    await tester.tap(find.text('Finish transition'));
    await tester.pump();

    expect(tester.widget<ImageFiltered>(filterFinder).enabled, isFalse);
  });
}

class _PageTransitionHarness extends StatefulWidget {
  const _PageTransitionHarness();

  @override
  State<_PageTransitionHarness> createState() => _PageTransitionHarnessState();
}

class _PageTransitionHarnessState extends State<_PageTransitionHarness> {
  double _progress = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          TextButton(
            onPressed: () => setState(() => _progress = 1),
            child: const Text('Finish transition'),
          ),
          const MotionBlurPageTransitionsBuilder().buildTransitions<void>(
            MaterialPageRoute<void>(builder: (_) => const SizedBox()),
            context,
            AlwaysStoppedAnimation<double>(_progress),
            const AlwaysStoppedAnimation<double>(0),
            const SizedBox(height: 100, child: Text('Incoming page')),
          ),
        ],
      ),
    );
  }
}
