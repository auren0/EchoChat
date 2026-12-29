import 'package:material_ui/material_ui.dart';

/// User-selectable theme modes in exact Settings order.
enum AppThemeChoice {
  system,
  dark,
  oled,
  light;

  ThemeMode get themeMode => switch (this) {
    AppThemeChoice.system => ThemeMode.system,
    AppThemeChoice.dark || AppThemeChoice.oled => ThemeMode.dark,
    AppThemeChoice.light => ThemeMode.light,
  };

  bool get isOled => this == AppThemeChoice.oled;
}

/// Custom Material 3 theme extension for EchoChat chat surfaces, typography, and motion.
@immutable
class EchoChatThemeData extends ThemeExtension<EchoChatThemeData> {
  const EchoChatThemeData({
    required this.chatBackground,
    required this.chatRowAlt,
    required this.chatRowHover,
    required this.chatMentionTint,
    required this.chatDeletedTint,
    required this.chatTimestampColor,
    required this.tabBarSurface,
    required this.inputSurface,
    required this.twitchAccent,
    required this.kickAccent,
    required this.motionFast,
    required this.motionNormal,
    required this.motionCurve,
  });

  final Color chatBackground;
  final Color chatRowAlt;
  final Color chatRowHover;
  final Color chatMentionTint;
  final Color chatDeletedTint;
  final Color chatTimestampColor;
  final Color tabBarSurface;
  final Color inputSurface;
  final Color twitchAccent;
  final Color kickAccent;
  final Duration motionFast;
  final Duration motionNormal;
  final Curve motionCurve;

  static EchoChatThemeData fromScheme(ColorScheme scheme, {bool oled = false}) {
    final isDark = scheme.brightness == Brightness.dark;
    if (isDark && oled) {
      return EchoChatThemeData(
        chatBackground: const Color(0xFF000000),
        chatRowAlt: const Color(0xFF07070A),
        chatRowHover: const Color(0xFF14141A),
        chatMentionTint: scheme.primary.withValues(alpha: 0.2),
        chatDeletedTint: scheme.error.withValues(alpha: 0.16),
        chatTimestampColor: scheme.onSurfaceVariant.withValues(alpha: 0.7),
        tabBarSurface: const Color(0xFF000000),
        inputSurface: const Color(0xFF0A0A0E),
        twitchAccent: const Color(0xFF9146FF),
        kickAccent: const Color(0xFF53FC18),
        motionFast: const Duration(milliseconds: 140),
        motionNormal: const Duration(milliseconds: 220),
        motionCurve: Curves.easeOutCubic,
      );
    }
    return EchoChatThemeData(
      chatBackground: isDark ? const Color(0xFF101116) : scheme.surface,
      chatRowAlt: isDark
          ? const Color(0xFF15171E)
          : scheme.surfaceContainerLowest,
      chatRowHover: isDark
          ? scheme.surfaceContainerHigh.withValues(alpha: 0.55)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.65),
      chatMentionTint: scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12),
      chatDeletedTint: scheme.error.withValues(alpha: isDark ? 0.14 : 0.08),
      chatTimestampColor: scheme.onSurfaceVariant.withValues(alpha: 0.7),
      tabBarSurface: isDark
          ? const Color(0xFF0C0D12)
          : scheme.surfaceContainerLow,
      inputSurface: isDark
          ? const Color(0xFF181A22)
          : scheme.surfaceContainerHigh,
      twitchAccent: const Color(0xFF9146FF),
      kickAccent: const Color(0xFF53FC18),
      motionFast: const Duration(milliseconds: 140),
      motionNormal: const Duration(milliseconds: 220),
      motionCurve: Curves.easeOutCubic,
    );
  }

  @override
  EchoChatThemeData copyWith({
    Color? chatBackground,
    Color? chatRowAlt,
    Color? chatRowHover,
    Color? chatMentionTint,
    Color? chatDeletedTint,
    Color? chatTimestampColor,
    Color? tabBarSurface,
    Color? inputSurface,
    Color? twitchAccent,
    Color? kickAccent,
    Duration? motionFast,
    Duration? motionNormal,
    Curve? motionCurve,
  }) {
    return EchoChatThemeData(
      chatBackground: chatBackground ?? this.chatBackground,
      chatRowAlt: chatRowAlt ?? this.chatRowAlt,
      chatRowHover: chatRowHover ?? this.chatRowHover,
      chatMentionTint: chatMentionTint ?? this.chatMentionTint,
      chatDeletedTint: chatDeletedTint ?? this.chatDeletedTint,
      chatTimestampColor: chatTimestampColor ?? this.chatTimestampColor,
      tabBarSurface: tabBarSurface ?? this.tabBarSurface,
      inputSurface: inputSurface ?? this.inputSurface,
      twitchAccent: twitchAccent ?? this.twitchAccent,
      kickAccent: kickAccent ?? this.kickAccent,
      motionFast: motionFast ?? this.motionFast,
      motionNormal: motionNormal ?? this.motionNormal,
      motionCurve: motionCurve ?? this.motionCurve,
    );
  }

  @override
  EchoChatThemeData lerp(ThemeExtension<EchoChatThemeData>? other, double t) {
    if (other is! EchoChatThemeData) return this;
    return EchoChatThemeData(
      chatBackground: Color.lerp(chatBackground, other.chatBackground, t)!,
      chatRowAlt: Color.lerp(chatRowAlt, other.chatRowAlt, t)!,
      chatRowHover: Color.lerp(chatRowHover, other.chatRowHover, t)!,
      chatMentionTint: Color.lerp(chatMentionTint, other.chatMentionTint, t)!,
      chatDeletedTint: Color.lerp(chatDeletedTint, other.chatDeletedTint, t)!,
      chatTimestampColor:
          Color.lerp(chatTimestampColor, other.chatTimestampColor, t)!,
      tabBarSurface: Color.lerp(tabBarSurface, other.tabBarSurface, t)!,
      inputSurface: Color.lerp(inputSurface, other.inputSurface, t)!,
      twitchAccent: Color.lerp(twitchAccent, other.twitchAccent, t)!,
      kickAccent: Color.lerp(kickAccent, other.kickAccent, t)!,
      motionFast: t < 0.5 ? motionFast : other.motionFast,
      motionNormal: t < 0.5 ? motionNormal : other.motionNormal,
      motionCurve: t < 0.5 ? motionCurve : other.motionCurve,
    );
  }
}

/// Shared control heights, corner radii, and button shapes so every button and
/// icon button in a row shares identical geometry.
abstract final class EchoChatSizing {
  static const double controlHeight = 38.0;
  static const double controlRadius = 11.0;

  static const double inputHeight = 48.0;
  static const double inputRadius = 14.0;

  static const double compactHeight = 32.0;
  static const double compactRadius = 9.0;

  static const double tileRadius = 12.0;
  static const double cardRadius = 16.0;

  static const EdgeInsets tilePadding = EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 4,
  );

  static RoundedRectangleBorder controlShape([double radius = controlRadius]) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

  static RoundedRectangleBorder compactShape() =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(compactRadius));

  static RoundedRectangleBorder tileShape() =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(tileRadius));

  static ButtonStyle rowButtonStyle({
    double height = controlHeight,
    double radius = controlRadius,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 14),
    Color? backgroundColor,
    Color? foregroundColor,
  }) {
    return ButtonStyle(
      alignment: Alignment.center,
      minimumSize: WidgetStatePropertyAll<Size>(Size(0, height)),
      maximumSize: WidgetStatePropertyAll<Size>(Size(double.infinity, height)),
      fixedSize: WidgetStatePropertyAll<Size>(Size.fromHeight(height)),
      padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(padding),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape(radius)),
      splashFactory: InkRipple.splashFactory,
      backgroundColor: backgroundColor == null
          ? null
          : WidgetStatePropertyAll<Color>(backgroundColor),
      foregroundColor: foregroundColor == null
          ? null
          : WidgetStatePropertyAll<Color>(foregroundColor),
    );
  }

  static ButtonStyle rowIconButtonStyle({
    double size = controlHeight,
    double radius = controlRadius,
    Color? backgroundColor,
    Color? foregroundColor,
  }) {
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll<Size>(Size.square(size)),
      maximumSize: WidgetStatePropertyAll<Size>(Size.square(size)),
      fixedSize: WidgetStatePropertyAll<Size>(Size.square(size)),
      padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.zero),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape(radius)),
      splashFactory: InkRipple.splashFactory,
      backgroundColor: backgroundColor == null
          ? null
          : WidgetStatePropertyAll<Color>(backgroundColor),
      foregroundColor: foregroundColor == null
          ? null
          : WidgetStatePropertyAll<Color>(foregroundColor),
    );
  }
}

class EchoChatTheme {
  static const Color defaultSeed = Color(0xFF7C5CFF);
  static const String fontFamily = 'Manrope';

  /// Balanced UI line height for Manrope (`ascent = 1.066em`, `descent = -0.300em`,
  /// `capHeight = 0.720em`). Combined with [textHeightBehavior], trimming the
  /// oversized top ascent while preserving full descent centers Latin and
  /// Cyrillic glyphs optically against adjacent icons.
  static const double uiLineHeight = 1.20;

  /// App-wide [TextHeightBehavior] installed via [DefaultTextHeightBehavior].
  static const TextHeightBehavior textHeightBehavior = TextHeightBehavior(
    applyHeightToLastDescent: false,
    leadingDistribution: TextLeadingDistribution.even,
  );

  static TextStyle? _tuneTextStyle(
    TextStyle? style, {
    double height = uiLineHeight,
  }) {
    if (style == null) return null;
    return style.copyWith(
      fontFamily: fontFamily,
      height: height,
      leadingDistribution: TextLeadingDistribution.even,
    );
  }

  static TextTheme _buildTextTheme(Brightness brightness) {
    final base = (brightness == Brightness.dark
            ? Typography.material2021().white
            : Typography.material2021().black)
        .apply(fontFamily: fontFamily);
    return TextTheme(
      displayLarge: _tuneTextStyle(base.displayLarge, height: 1.22),
      displayMedium: _tuneTextStyle(base.displayMedium, height: 1.22),
      displaySmall: _tuneTextStyle(base.displaySmall, height: 1.22),
      headlineLarge: _tuneTextStyle(base.headlineLarge, height: 1.22),
      headlineMedium: _tuneTextStyle(base.headlineMedium, height: 1.22),
      headlineSmall: _tuneTextStyle(base.headlineSmall, height: 1.22),
      titleLarge: _tuneTextStyle(base.titleLarge),
      titleMedium: _tuneTextStyle(base.titleMedium),
      titleSmall: _tuneTextStyle(base.titleSmall),
      bodyLarge: _tuneTextStyle(base.bodyLarge),
      bodyMedium: _tuneTextStyle(base.bodyMedium),
      bodySmall: _tuneTextStyle(base.bodySmall),
      labelLarge: _tuneTextStyle(base.labelLarge),
      labelMedium: _tuneTextStyle(base.labelMedium),
      labelSmall: _tuneTextStyle(base.labelSmall),
    );
  }

  static ThemeData build({
    required Brightness brightness,
    Color seedColor = defaultSeed,
    bool oled = false,
  }) {
    final isOled = oled && brightness == Brightness.dark;
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    final scheme = isOled
        ? baseScheme.copyWith(
            surface: const Color(0xFF000000),
            surfaceContainerLowest: const Color(0xFF000000),
            surfaceContainerLow: const Color(0xFF060609),
            surfaceContainer: const Color(0xFF0A0A0E),
            surfaceContainerHigh: const Color(0xFF101016),
            surfaceContainerHighest: const Color(0xFF17171F),
            outlineVariant: const Color(0xFF262630),
          )
        : baseScheme;
    final ext = EchoChatThemeData.fromScheme(scheme, oled: isOled);
    final textTheme = _buildTextTheme(brightness);

    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      textTheme: textTheme,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: ext.chatBackground,
      visualDensity: VisualDensity.compact,
      splashFactory: InkRipple.splashFactory,
      extensions: <ThemeExtension<dynamic>>[ext],
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EchoChatSizing.cardRadius),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: EchoChatSizing.tileShape(),
        contentPadding: EchoChatSizing.tilePadding,
        titleAlignment: ListTileTitleAlignment.center,
        titleTextStyle: textTheme.bodyLarge?.copyWith(
          fontSize: 13.5,
          height: uiLineHeight,
          leadingDistribution: TextLeadingDistribution.even,
          color: scheme.onSurface,
        ),
        subtitleTextStyle: textTheme.bodyMedium?.copyWith(
          fontSize: 12,
          height: 1.25,
          leadingDistribution: TextLeadingDistribution.even,
          color: scheme.onSurfaceVariant,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: EchoChatSizing.rowButtonStyle(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: EchoChatSizing.rowButtonStyle(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: EchoChatSizing.rowButtonStyle(),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          alignment: Alignment.center,
          minimumSize: const WidgetStatePropertyAll<Size>(
            Size(0, EchoChatSizing.controlHeight),
          ),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 14),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            EchoChatSizing.controlShape(),
          ),
          splashFactory: InkRipple.splashFactory,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: EchoChatSizing.rowIconButtonStyle(
          size: EchoChatSizing.compactHeight,
          radius: EchoChatSizing.compactRadius,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          splashFactory: InkRipple.splashFactory,
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EchoChatSizing.controlRadius),
            ),
          ),
          side: WidgetStatePropertyAll<BorderSide>(
            BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
          ),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        splashFactory: InkRipple.splashFactory,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        labelStyle: textTheme.labelLarge?.copyWith(
          fontSize: 12,
          height: uiLineHeight,
          leadingDistribution: TextLeadingDistribution.even,
          color: scheme.onSurface,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.3),
        thickness: 1,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ext.inputSurface,
        floatingLabelBehavior: FloatingLabelBehavior.never,
        hintStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          height: uiLineHeight,
          leadingDistribution: TextLeadingDistribution.even,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
        ),
        constraints: const BoxConstraints(minHeight: EchoChatSizing.inputHeight),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EchoChatSizing.inputRadius),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.38),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EchoChatSizing.inputRadius),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.38),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EchoChatSizing.inputRadius),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 350),
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onInverseSurface,
          fontSize: 12,
          height: uiLineHeight,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll<double>(6),
        radius: const Radius.circular(6),
        thumbColor: WidgetStateProperty.resolveWith<Color>((states) {
          final alpha = states.contains(WidgetState.hovered) ? 0.45 : 0.25;
          return scheme.onSurface.withValues(alpha: alpha);
        }),
      ),
    );
  }
}

extension EchoChatThemeContext on BuildContext {
  EchoChatThemeData get echoChatTheme =>
      Theme.of(this).extension<EchoChatThemeData>()!;
}

/// Consistent rounded icon container for ListTile and settings row leading icons.
class EchoChatLeadingIcon extends StatelessWidget {
  const EchoChatLeadingIcon({
    super.key,
    required this.icon,
    this.color,
    this.backgroundColor,
    this.size = 20,
    this.containerSize = 34,
  });

  final IconData icon;
  final Color? color;
  final Color? backgroundColor;
  final double size;
  final double containerSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = color ?? scheme.primary;
    final bg =
        backgroundColor ??
        scheme.surfaceContainerHighest.withValues(alpha: 0.7);
    return Container(
      width: containerSize,
      height: containerSize,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: size, color: fg),
    );
  }
}
