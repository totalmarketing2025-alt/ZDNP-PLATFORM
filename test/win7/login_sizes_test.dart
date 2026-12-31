import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zdnp_e_podnesoci/main.dart';
import 'package:zdnp_e_podnesoci/src/api.dart';

void main() {
  for (final size in [
    const Size(533, 366),
    const Size(800, 550),
    const Size(1024, 720),
    const Size(1366, 720)
  ]) {
    testWidgets('local sign in and scroll at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      var n = 0;
      await t.pumpWidget(MaterialApp(home: LoginScreen(onLogin: (u, p) async {
        expect(u, 'Проверка');
        expect(p, 'QA-demo');
        if (++n == 1) throw const ApiException('QA-RETRY');
      })));
      await t.pumpAndSettle();
      Future<void> submit() async {
        final btn = find.text('Најави се');
        await t.ensureVisible(btn);
        await t.pumpAndSettle();
        await t.tap(btn);
        await t.pumpAndSettle();
      }

      await submit();
      expect(n, 0);
      expect(find.text('Внеси корисничко име.'), findsOneWidget);
      final inputs = find.byType(TextFormField);
      await t.ensureVisible(inputs.first);
      await t.enterText(inputs.first, ' Проверка ');
      await t.ensureVisible(inputs.last);
      await t.enterText(inputs.last, 'QA-demo');
      await t.pumpAndSettle();
      expect(t.widget<EditableText>(find.byType(EditableText).last).obscureText,
          isTrue);
      await t.tap(find.byIcon(Icons.visibility));
      await t.pumpAndSettle();
      expect(t.widget<EditableText>(find.byType(EditableText).last).obscureText,
          isFalse);
      await submit();
      expect(find.text('QA-RETRY'), findsOneWidget);
      await submit();
      expect(n, 2);
      expect(t.takeException(), isNull);
    });
  }
}
