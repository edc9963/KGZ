import 'package:flutter_test/flutter_test.dart';
import 'package:quick_ledger/main.dart';

void main() {
  test('keeps the page and query the app was opened at', () {
    expect(
      appLaunchLocation(Uri.parse('https://kgz-project.web.app/expenses')),
      '/expenses',
    );
    expect(
      appLaunchLocation(
        Uri.parse('https://kgz-project.web.app/expenses?create=expense'),
      ),
      '/expenses?create=expense',
    );
    expect(
      appLaunchLocation(
        Uri.parse('https://kgz-project.web.app/login?source=line_oa'),
      ),
      '/login?source=line_oa',
    );
  });

  test('drops OAuth callback parameters and fragments', () {
    expect(
      appLaunchLocation(
        Uri.parse(
          'https://kgz-project.web.app/orders?auth_return=1&auth_source=pwa'
          '#access_token=abc',
        ),
      ),
      '/orders',
    );
  });

  test('ignores the root and unknown paths', () {
    expect(appLaunchLocation(Uri.parse('https://kgz-project.web.app/')), isNull);
    expect(
      appLaunchLocation(Uri.parse('https://kgz-project.web.app/unknown')),
      isNull,
    );
  });
}
