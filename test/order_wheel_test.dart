import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/app/theme.dart';
import 'package:gaffer/features/draft/order_wheel.dart';

void main() {
  testWidgets('order wheel paints segments without throwing', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      MaterialApp(
        theme: gafferTheme,
        home: Scaffold(
          body: OrderWheel(
            displayIds: const ['a', 'b', 'c', 'd'],
            nameFor: (id) => 'Player $id',
            rotation: 0.7,
            highlightIndex: 1,
            size: 360,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(OrderWheel), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);
    expect(find.text('GAFFER'), findsOneWidget);
  });

  testWidgets('order wheel handles empty segments', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: gafferTheme,
        home: Scaffold(
          body: OrderWheel(
            displayIds: const [],
            nameFor: (id) => id,
            rotation: 0,
            size: 200,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
