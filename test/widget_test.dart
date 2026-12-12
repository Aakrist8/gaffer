import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/app/theme.dart';
import 'package:gaffer/features/play/play_screen.dart';

void main() {
  testWidgets('Play screen exposes the draft entry points', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: gafferTheme, home: const PlayScreen()),
    );

    expect(find.text('Draft night'), findsOneWidget);
    expect(find.text('Create a room'), findsOneWidget);
    expect(find.text('Join with a code'), findsOneWidget);
  });
}
