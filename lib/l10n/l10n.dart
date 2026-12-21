import 'package:flutter/widgets.dart';

import 'generated/app_localizations.dart';
import 'generated/app_localizations_en.dart';

export 'generated/app_localizations.dart';

/// Supported locale codes in exact Settings picker order (after "System").
const List<({String? code, String nativeName})> echoChatLanguageOptions =
    <({String? code, String nativeName})>[
      (code: null, nativeName: 'System'),
      (code: 'en', nativeName: 'English'),
      (code: 'ru', nativeName: 'Русский'),
      (code: 'uk', nativeName: 'Українська'),
      (code: 'lt', nativeName: 'Lietuvių'),
    ];

/// Safe localization accessor that falls back to English in isolated widget
/// tests that don't register [AppLocalizations.localizationsDelegates].
extension EchoChatL10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this) ?? AppLocalizationsEn();
}
