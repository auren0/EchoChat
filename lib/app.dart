import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'chat/screens/home_screen.dart';
import 'core/motion/echochat_motion.dart';
import 'core/storage/app_storage.dart';
import 'l10n/l10n.dart';
import 'theme/echochat_theme.dart';

final themeChoiceProvider =
    NotifierProvider<ThemeChoiceNotifier, AppThemeChoice>(
      ThemeChoiceNotifier.new,
    );

class ThemeChoiceNotifier extends Notifier<AppThemeChoice> {
  @override
  AppThemeChoice build() => AppThemeChoice.system;

  void setChoice(AppThemeChoice choice) => state = choice;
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
  Color build() => EchoChatTheme.defaultSeed;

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

final smoothScrollModeProvider =
    NotifierProvider<SmoothScrollModeNotifier, SmoothScrollMode>(
      SmoothScrollModeNotifier.new,
    );

class SmoothScrollModeNotifier extends Notifier<SmoothScrollMode> {
  @override
  SmoothScrollMode build() => SmoothScrollMode.smooth;

  void setMode(SmoothScrollMode mode) {
    SmoothScrollSettings.mode = mode;
    state = mode;
  }
}

final animationLevelProvider =
    NotifierProvider<AnimationLevelNotifier, AnimationLevel>(
      AnimationLevelNotifier.new,
    );

class AnimationLevelNotifier extends Notifier<AnimationLevel> {
  @override
  AnimationLevel build() => AnimationLevel.full;

  void setLevel(AnimationLevel level) => state = level;
}

/// Resolves a device/requested locale against [supportedLocales], falling back
/// to English (`en`) when the system language is unsupported.
Locale resolveEchoChatLocale(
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

class EchoChatApp extends ConsumerWidget {
  const EchoChatApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeChoiceProvider);
    final seed = ref.watch(seedColorProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final smoothScrollMode = ref.watch(smoothScrollModeProvider);
    final animationLevel = ref.watch(animationLevelProvider);

    final themeAnimDuration = switch (animationLevel) {
      AnimationLevel.full => EchoChatMotion.normal,
      AnimationLevel.reduced => EchoChatMotion.reducedNormal,
      AnimationLevel.off => Duration.zero,
    };

    return EchoChatMotionScope(
      level: animationLevel,
      child: SmoothScrollScope(
        mode: smoothScrollMode,
        child: MaterialApp(
          title: 'EchoChat',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const EchoChatScrollBehavior(),
          shortcuts: <ShortcutActivator, Intent>{
            ...WidgetsApp.defaultShortcuts,
            ...echoChatScrollShortcuts,
          },
          actions: <Type, Action<Intent>>{
            ...WidgetsApp.defaultActions,
            ScrollIntent: SmoothScrollAction(),
            ScrollToEdgeIntent: ScrollToEdgeAction(),
          },
          locale: localeCode == null ? null : Locale(localeCode),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          localeResolutionCallback: resolveEchoChatLocale,
          themeMode: choice.themeMode,
          themeAnimationDuration: themeAnimDuration,
          themeAnimationCurve: animationLevel == AnimationLevel.full
              ? EchoChatMotion.curve
              : Curves.easeOut,
          theme: EchoChatTheme.build(
            brightness: Brightness.light,
            seedColor: seed,
          ),
          darkTheme: EchoChatTheme.build(
            brightness: Brightness.dark,
            seedColor: seed,
            oled: choice.isOled,
          ),
          builder: (context, child) => DefaultTextHeightBehavior(
            textHeightBehavior: EchoChatTheme.textHeightBehavior,
            child: child ?? const SizedBox.shrink(),
          ),
          home: home ?? const HomeScreen(),
        ),
      ),
    );
  }
}
