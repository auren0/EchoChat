import 'dart:io';

import 'package:echochat/app.dart';
import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/chatter_list.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/chat/widgets/chatter_list_panel.dart';
import 'package:echochat/chat/widgets/echochat_text_field.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/motion/echochat_motion.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

bool _realFontsLoaded = false;

/// Loads the real bundled Manrope EchoChat weights and FluentIcons TTFs into
/// the test engine so [RenderRepaintBoundary.toImage] rasterizes true glyphs
/// rather than the default Ahem test font.
Future<void> _loadRealFonts() async {
  if (_realFontsLoaded) return;
  _realFontsLoaded = true;

  final fontLoader = FontLoader(EchoChatTheme.fontFamily);
  for (final path in const <String>[
    'assets/fonts/Manrope/Manrope-Regular.ttf',
    'assets/fonts/Manrope/Manrope-Medium.ttf',
    'assets/fonts/Manrope/Manrope-SemiBold.ttf',
    'assets/fonts/Manrope/Manrope-Bold.ttf',
    'assets/fonts/Manrope/Manrope-ExtraBold.ttf',
  ]) {
    final bytes = File(path).readAsBytesSync();
    fontLoader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await fontLoader.load();

  for (final entry in const <(String, String)>[
    (
      'packages/fluentui_system_icons/FluentSystemIcons-Regular',
      'packages/fluentui_system_icons/fonts/FluentSystemIcons-Regular.ttf',
    ),
    (
      'packages/fluentui_system_icons/FluentSystemIcons-Filled',
      'packages/fluentui_system_icons/fonts/FluentSystemIcons-Filled.ttf',
    ),
  ]) {
    final data = await rootBundle.load(entry.$2);
    final loader = FontLoader(entry.$1)
      ..addFont(Future<ByteData>.value(data));
    await loader.load();
  }
}

class _InkMeasurement {
  const _InkMeasurement({
    required this.inkTop,
    required this.inkBottom,
    required this.baselineBottom,
    required this.opticalCenterY,
  });

  final double inkTop;
  final double inkBottom;
  final double baselineBottom;
  final double opticalCenterY;

  double get inkCenterY => (inkTop + inkBottom) / 2.0;
}

/// Measures the rendered ink bounding box and optical center inside [rect].
///
/// For text (`isText: true`), sparse descender rows below the baseline (< 30%
/// of the peak horizontal ink weight) are excluded, and [opticalCenterY] is the
/// ink-weighted vertical centroid between the cap/ascender top and the baseline.
_InkMeasurement _measureInk(
  ByteData rgba,
  int imgWidth,
  int imgHeight,
  Rect logicalRect,
  Offset boundaryTopLeft,
  double pixelRatio, {
  bool isText = false,
}) {
  final left = ((logicalRect.left - boundaryTopLeft.dx) * pixelRatio)
      .floor()
      .clamp(0, imgWidth - 1);
  final right = ((logicalRect.right - boundaryTopLeft.dx) * pixelRatio)
      .ceil()
      .clamp(left + 1, imgWidth);
  final top = ((logicalRect.top - boundaryTopLeft.dy) * pixelRatio)
      .floor()
      .clamp(0, imgHeight - 1);
  final bottom = ((logicalRect.bottom - boundaryTopLeft.dy) * pixelRatio)
      .ceil()
      .clamp(top + 1, imgHeight);

  // Estimate the local background color as the mode quantized RGB in the rect.
  final hist = <int, int>{};
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      final idx = (y * imgWidth + x) * 4;
      final r = rgba.getUint8(idx) & 0xFC;
      final g = rgba.getUint8(idx + 1) & 0xFC;
      final b = rgba.getUint8(idx + 2) & 0xFC;
      final key = (r << 16) | (g << 8) | b;
      hist[key] = (hist[key] ?? 0) + 1;
    }
  }
  var bgKey = 0;
  var bgCount = -1;
  hist.forEach((k, v) {
    if (v > bgCount) {
      bgCount = v;
      bgKey = k;
    }
  });
  final bgR = (bgKey >> 16) & 0xFF;
  final bgG = (bgKey >> 8) & 0xFF;
  final bgB = bgKey & 0xFF;

  final rowWeights = List<double>.filled(bottom - top, 0.0);
  var peakRow = 0.0;
  for (var y = top; y < bottom; y++) {
    var rowSum = 0.0;
    for (var x = left; x < right; x++) {
      final idx = (y * imgWidth + x) * 4;
      final diff =
          (rgba.getUint8(idx) - bgR).abs() +
          (rgba.getUint8(idx + 1) - bgG).abs() +
          (rgba.getUint8(idx + 2) - bgB).abs();
      if (diff > 36) {
        rowSum += diff / 255.0;
      }
    }
    rowWeights[y - top] = rowSum;
    if (rowSum > peakRow) peakRow = rowSum;
  }

  if (peakRow <= 0) {
    throw StateError('No rendered ink found inside $logicalRect');
  }

  final minThresh = peakRow * 0.05;
  var firstInk = 0;
  while (firstInk < rowWeights.length && rowWeights[firstInk] <= minThresh) {
    firstInk++;
  }
  var lastInk = rowWeights.length - 1;
  while (lastInk > firstInk && rowWeights[lastInk] <= minThresh) {
    lastInk--;
  }

  final bodyThresh = isText ? peakRow * 0.30 : minThresh;
  var baselineIdx = lastInk;
  while (baselineIdx > firstInk && rowWeights[baselineIdx] < bodyThresh) {
    baselineIdx--;
  }

  var wSum = 0.0;
  var wySum = 0.0;
  for (var i = firstInk; i <= baselineIdx; i++) {
    final yCenter = (top + i + 0.5) / pixelRatio + boundaryTopLeft.dy;
    wSum += rowWeights[i];
    wySum += rowWeights[i] * yCenter;
  }

  return _InkMeasurement(
    inkTop: (top + firstInk) / pixelRatio + boundaryTopLeft.dy,
    inkBottom: (top + lastInk + 1) / pixelRatio + boundaryTopLeft.dy,
    baselineBottom: (top + baselineIdx + 1) / pixelRatio + boundaryTopLeft.dy,
    opticalCenterY: wySum / wSum,
  );
}

Future<({ByteData rgba, int width, int height, Offset topLeft})> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey, {
  double pixelRatio = 2.0,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final topLeft = boundary.localToGlobal(Offset.zero);
  final captured = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData();
    final w = image.width;
    final h = image.height;
    image.dispose();
    return (rgba: bytes!, width: w, height: h, topLeft: topLeft);
  });
  return captured!;
}

void _expectPixelAligned(
  WidgetTester tester,
  ({ByteData rgba, int width, int height, Offset topLeft}) cap,
  Finder iconFinder,
  Finder textFinder, {
  required String label,
  double maxDeltaPx = 0.5,
  double pixelRatio = 2.0,
}) {
  final iconInk = _measureInk(
    cap.rgba,
    cap.width,
    cap.height,
    tester.getRect(iconFinder),
    cap.topLeft,
    pixelRatio,
  );
  final textInk = _measureInk(
    cap.rgba,
    cap.width,
    cap.height,
    tester.getRect(textFinder),
    cap.topLeft,
    pixelRatio,
    isText: true,
  );
  final delta = textInk.opticalCenterY - iconInk.inkCenterY;
  expect(
    delta.abs(),
    lessThanOrEqualTo(maxDeltaPx),
    reason:
        '$label: icon ink center (${iconInk.inkCenterY.toStringAsFixed(2)}) vs '
        'text optical center (${textInk.opticalCenterY.toStringAsFixed(2)}) '
        'delta=${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(2)}px '
        '(max ${maxDeltaPx}px)',
  );
}

Widget _wrapApp(
  GlobalKey boundaryKey,
  Widget child, {
  Locale locale = const Locale('ru'),
}) {
  return ProviderScope(
    child: EchoChatMotionScope(
      level: AnimationLevel.off,
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        builder: (context, inner) => DefaultTextHeightBehavior(
          textHeightBehavior: EchoChatTheme.textHeightBehavior,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: RepaintBoundary(
          key: boundaryKey,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    ),
  );
}

void main() {
  group('Pixel-based vertical alignment of icons and text glyphs', () {
    setUpAll(() async {
      await _loadRealFonts();
    });

    testWidgets(
      'EchoChatTheme uses patched Manrope EchoChat with even leading distribution and balanced TextHeightBehavior',
      (tester) async {
        final dark = EchoChatTheme.build(brightness: Brightness.dark);
        expect(EchoChatTheme.fontFamily, 'Manrope EchoChat');
        expect(
          dark.textTheme.bodyMedium?.leadingDistribution,
          TextLeadingDistribution.even,
        );
        expect(
          dark.textTheme.labelLarge?.leadingDistribution,
          TextLeadingDistribution.even,
        );
        expect(
          EchoChatTheme.textHeightBehavior.applyHeightToFirstAscent,
          isTrue,
        );
        expect(
          EchoChatTheme.textHeightBehavior.applyHeightToLastDescent,
          isTrue,
        );
        expect(
          EchoChatTheme.textHeightBehavior.leadingDistribution,
          TextLeadingDistribution.even,
        );
        expect(
          dark.listTileTheme.titleAlignment,
          ListTileTitleAlignment.center,
        );

        late TextHeightBehavior? installedBehavior;
        await tester.pumpWidget(
          ProviderScope(
            child: EchoChatApp(
              home: Builder(
                builder: (context) {
                  installedBehavior = DefaultTextHeightBehavior.maybeOf(
                    context,
                  );
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pump();
        expect(installedBehavior, EchoChatTheme.textHeightBehavior);
      },
    );

    testWidgets(
      'icon ink and text optical centers align across Cyrillic, Latin, descenders, digits, and sizes 12-20px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final boundaryKey = GlobalKey();
        final cases = <(String, String, double, IconData, double)>[
          ('12px Cyrillic Аккаунт', 'Аккаунт', 12, FluentIcons.person_20_regular, 0.5),
          ('13px Cyrillic Внешний вид', 'Внешний вид', 13, FluentIcons.color_20_filled, 0.5),
          ('14px Cyrillic Модерация', 'Модерация', 14, FluentIcons.shield_20_regular, 0.5),
          ('16px Cyrillic Чаты', 'Чаты', 16, FluentIcons.chat_20_regular, 0.5),
          ('20px Cyrillic Настройки', 'Настройки', 20, FluentIcons.settings_20_regular, 0.5),
          ('13px Latin Appearance', 'Appearance', 13, FluentIcons.color_20_regular, 0.5),
          ('14px Descenders gpyдщ', 'gpyдщ', 14, FluentIcons.search_20_regular, 0.5),
          ('13px Accents Ёжик Київ', 'Ёжик Київ', 13, FluentIcons.star_20_regular, 0.75),
          // Pure cap-height digits sit ~0.07em higher than x-height body; tolerate 1.0px.
          ('11.5px Digits 12345', '12345', 11.5, FluentIcons.number_symbol_20_regular, 1.0),
        ];

        await tester.pumpWidget(
          _wrapApp(
            boundaryKey,
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < cases.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          cases[i].$4,
                          key: ValueKey<String>('row-icon-$i'),
                          size: (cases[i].$3 + 4).roundToDouble(),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          cases[i].$2,
                          key: ValueKey<String>('row-text-$i'),
                          style: TextStyle(fontSize: cases[i].$3),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        final cap = await _capture(tester, boundaryKey);

        for (var i = 0; i < cases.length; i++) {
          _expectPixelAligned(
            tester,
            cap,
            find.byKey(ValueKey<String>('row-icon-$i')),
            find.byKey(ValueKey<String>('row-text-$i')),
            label: cases[i].$1,
            maxDeltaPx: cases[i].$5,
          );
        }
      },
    );

    testWidgets(
      'settings sidebar items ("Аккаунт", "Внешний вид") align icon and glyph ink within 0.5 px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapApp(
            boundaryKey,
            const SettingsDialog(initialPage: SettingsPage.appearance),
          ),
        );
        await tester.pumpAndSettle();
        final cap = await _capture(tester, boundaryKey);

        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.person_20_regular).first,
          find.text('Аккаунт').first,
          label: 'Settings sidebar "Аккаунт"',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.color_20_filled).first,
          find.text('Внешний вид').first,
          label: 'Settings sidebar "Внешний вид"',
        );
      },
    );

    testWidgets(
      'buttons, ListTile, ChoiceChip, menu item, and EchoChatTextField align icon & glyph ink within 0.5 px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final boundaryKey = GlobalKey();
        final ctrl = TextEditingController(text: 'Внешний вид');
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          _wrapApp(
            boundaryKey,
            SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: () {},
                    icon: const Icon(FluentIcons.color_20_regular, size: 18),
                    label: const Text('Внешний вид'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {},
                    icon: const Icon(FluentIcons.options_20_regular, size: 18),
                    label: const Text('Настройки'),
                  ),
                  const SizedBox(height: 12),
                  const ListTile(
                    leading: Icon(FluentIcons.shield_20_regular, size: 20),
                    title: Text('Модерация'),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    children: <Widget>[
                      ChoiceChip(
                        avatar: const Icon(
                          FluentIcons.star_20_regular,
                          size: 16,
                        ),
                        label: const Text('Избранное'),
                        selected: true,
                        onSelected: (_) {},
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.centerLeft,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(FluentIcons.copy_20_regular, size: 18),
                        SizedBox(width: 10),
                        Text('Копировать'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  EchoChatTextField(
                    controller: ctrl,
                    prefixIcon: const Icon(
                      FluentIcons.search_20_regular,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final cap = await _capture(tester, boundaryKey);

        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.color_20_regular),
          find.text('Внешний вид').first,
          label: 'FilledButton.icon',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.options_20_regular),
          find.text('Настройки'),
          label: 'OutlinedButton.icon',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.shield_20_regular),
          find.text('Модерация'),
          label: 'ListTile',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.star_20_regular),
          find.text('Избранное'),
          label: 'ChoiceChip',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.copy_20_regular),
          find.text('Копировать'),
          label: 'MenuItem row',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.search_20_regular),
          find.byType(EditableText),
          label: 'EchoChatTextField',
        );
      },
    );

    testWidgets(
      'ChannelTabBar tab chip and ChatterListPanel header/rows align icon & glyph ink within 0.5 px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final boundaryKey = GlobalKey();
        final tab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'forsen',
        );
        addTearDown(tab.buffer.dispose);

        final snap = ChatterListSnapshot(
          entries: const <ChatterEntry>[
            ChatterEntry(
              login: 'pajbot',
              displayName: 'pajbot',
              role: ChatterRole.moderator,
            ),
          ],
          source: ChatterListSource.helix,
          updatedAt: DateTime(2026, 1, 1, 12),
        );

        await tester.pumpWidget(
          _wrapApp(
            boundaryKey,
            Column(
              children: <Widget>[
                ChannelTabBar(
                  tabs: <ChannelTabSession>[tab],
                  activeIndex: 0,
                  twitchStatus: ConnectionStatus.connected,
                  loggedInUser: 'tester',
                  onSelectTab: (_) {},
                  onCloseTab: (_) {},
                  onAddChannel: () {},
                  onOpenSettings: () {},
                ),
                Expanded(
                  child: SizedBox(
                    width: 280,
                    child: ChatterListPanel(
                      tab: tab,
                      initialSnapshot: snap,
                      onClose: () {},
                      onSelectUser: (_) {},
                      onMentionUser: (_) {},
                      onCopyUsername: (_) {},
                      onOpenAccountSettings: () {},
                    ),
                  ),
                ),
              ],
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        final cap = await _capture(tester, boundaryKey);

        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.dismiss_20_regular).first,
          find.text('forsen').first,
          label: 'ChannelTabBar tab chip',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.people_20_regular),
          find.text('Chatters - forsen'),
          label: 'ChatterListPanel header',
        );
        _expectPixelAligned(
          tester,
          cap,
          find.byIcon(FluentIcons.shield_20_regular).last,
          find.text('pajbot'),
          label: 'ChatterListPanel row',
        );
      },
    );
  });
}
