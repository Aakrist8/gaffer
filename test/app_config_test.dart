import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/core/config/app_config.dart';

void main() {
  test('reports unconfigured when no dart-defines are supplied', () {
    expect(AppConfig.isConfigured, isFalse);
    expect(AppConfig.supabaseHost, 'not configured');
  });
}
