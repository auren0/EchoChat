import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'theme/ripple_theme.dart';

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  void setMode(ThemeMode mode) => state = mode;

  void toggle() =>
      state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
}

final seedColorProvider = NotifierProvider<SeedColorNotifier, Color>(
  SeedColorNotifier.new,
);

class SeedColorNotifier extends Notifier<Color> {
  @override
  Color build() => RippleTheme.defaultSeed;

  void setSeed(Color color) => state = color;
}

class RippleApp extends ConsumerWidget {
  const RippleApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final seed = ref.watch(seedColorProvider);

    return MaterialApp(
      title: 'Ripple',
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: RippleTheme.build(brightness: Brightness.light, seedColor: seed),
      darkTheme: RippleTheme.build(brightness: Brightness.dark, seedColor: seed),
      home: home ??
          const Scaffold(
            body: Center(child: Text('Ripple')),
          ),
    );
  }
}
