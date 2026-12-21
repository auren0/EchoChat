import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'chat/screens/home_screen.dart';
import 'l10n/l10n.dart';
import 'theme/ripple_theme.dart';

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void setMode(ThemeMode mode) => state = mode;
}

final systemAccentColorProvider = NotifierProvider<SystemAccentNotifier, Color?>(
  SystemAccentNotifier.new,
);

class SystemAccentNotifier extends Notifier<Color?> {
  @override
  Color? build() => null;

  void setColor(Color? color) => state = color;
}

final seedColorProvider = NotifierProvider<SeedColorNotifier, Color>(
  SeedColorNotifier.new,
);

class SeedColorNotifier extends Notifier<Color> {
  @override
  Color build() => RippleTheme.defaultSeed;

  void setSeed(Color color) => state = color;
}

/// `null` means follow system locale (with English fallback).
final localeCodeProvider = NotifierProvider<LocaleCodeNotifier, String?>(
  LocaleCodeNotifier.new,
);

class LocaleCodeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setLocaleCode(String? code) => state = code;
}

/// Resolves a device/requested locale against [supportedLocales], falling back
/// to English (`en`) when the system language is unsupported.
Locale resolveRippleLocale(
  Locale? locale,
  Iterable<Locale> supportedLocales,
) {
  if (locale != null) {
    for (final supported in supportedLocales) {
      if (supported.languageCode == locale.languageCode) {
        return supported;
      }
    }
  }
  return const Locale('en');
}

class RippleApp extends ConsumerWidget {
  const RippleApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final seed = ref.watch(seedColorProvider);
    final localeCode = ref.watch(localeCodeProvider);

    return MaterialApp(
      title: 'Ripple',
      debugShowCheckedModeBanner: false,
      locale: localeCode == null ? null : Locale(localeCode),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeResolutionCallback: resolveRippleLocale,
      themeMode: mode,
      theme: RippleTheme.build(brightness: Brightness.light, seedColor: seed),
      darkTheme: RippleTheme.build(brightness: Brightness.dark, seedColor: seed),
      home: home ?? const HomeScreen(),
    );
  }
}
