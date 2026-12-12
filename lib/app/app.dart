import 'package:flutter/material.dart';

import '../features/auth/auth_gate.dart';
import 'router.dart';
import 'theme.dart';

class GafferApp extends StatelessWidget {
  const GafferApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Gaffer',
      debugShowCheckedModeBanner: false,
      theme: gafferTheme,
      routerConfig: gafferRouter,
      builder: (context, child) =>
          AuthGate(child: child ?? const SizedBox.shrink()),
    );
  }
}
