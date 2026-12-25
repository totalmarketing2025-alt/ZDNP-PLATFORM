// Flutter's SDK Cupertino delegate does not implement Macedonian. The
// application uses Material components and Macedonian Material localization;
// provide the default Cupertino localization for unused Cupertino internals.
// Use the canonical Cupertino type consumed by material_ui.
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/widgets.dart' show Locale, LocalizationsDelegate;

class CupertinoLocaleFallback extends LocalizationsDelegate<CupertinoLocalizations> {
  const CupertinoLocaleFallback();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'mk';
  @override
  Future<CupertinoLocalizations> load(Locale locale) async => const DefaultCupertinoLocalizations();
  @override
  bool shouldReload(CupertinoLocaleFallback old) => false;
}
