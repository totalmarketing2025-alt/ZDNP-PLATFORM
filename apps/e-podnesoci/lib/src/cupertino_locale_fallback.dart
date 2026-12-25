// Flutter's SDK Cupertino delegate does not implement Macedonian. The
// application uses Material components and Macedonian Material localization;
// provide the default Cupertino localization for unused Cupertino internals.
// Kept isolated to support the existing Flutter SDK's transitional exports.
// ignore_for_file: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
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
