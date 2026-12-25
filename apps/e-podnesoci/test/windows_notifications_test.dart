import 'package:flutter_test/flutter_test.dart';
import 'package:zdnp_e_podnesoci/src/windows_notifications.dart';

void main() {
  test('combines notices without content or identifiers', () {
    expect(summarizeNotifications([
      {'kind':'chat','body':'secret'},
      {'kind':'new_request','applicant':'secret'},
      {'kind':'chat'},
      {'kind':'unknown'},
    ]), '1 нови поднесоци · 2 нови пораки');
    expect(summarizeNotifications([]), '');
  });
}
