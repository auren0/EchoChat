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
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(Widget child, {Locale locale = const Locale('ru')}) {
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
        home: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

void _expectVerticallyAligned(
  WidgetTester tester,
  Finder iconFinder,
  Finder textFinder, {
  String? reason,
}) {
  final iconCenterY = tester.getCenter(iconFinder).dy;
  final textCenterY = tester.getCenter(textFinder).dy;
  expect(
    (iconCenterY - textCenterY).abs(),
    lessThanOrEqualTo(1.0),
    reason:
        '${reason ?? 'Icon and text'} centers should be within 1px '
        '(icon=$iconCenterY, text=$textCenterY, delta=${(iconCenterY - textCenterY).abs()})',
  );
}

void main() {
  group('App-wide vertical alignment of text next to icons', () {
    testWidgets(
      'EchoChatTheme sets even leading distribution and EchoChatApp installs DefaultTextHeightBehavior',
      (tester) async {
        final dark = EchoChatTheme.build(brightness: Brightness.dark);
        expect(
          dark.textTheme.bodyMedium?.leadingDistribution,
          TextLeadingDistribution.even,
        );
        expect(
          dark.textTheme.labelLarge?.leadingDistribution,
          TextLeadingDistribution.even,
        );
        expect(dark.textTheme.bodyMedium?.height, EchoChatTheme.uiLineHeight);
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
      'settings sidebar item ("Внешний вид" + palette icon) centers within 1 px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapApp(
            const SettingsDialog(initialPage: SettingsPage.appearance),
          ),
        );
        await tester.pumpAndSettle();

        final textFinder = find.text('Внешний вид').first;
        final iconFinder = find.byIcon(FluentIcons.color_20_filled).first;
        _expectVerticallyAligned(
          tester,
          iconFinder,
          textFinder,
          reason: 'Settings sidebar "Внешний вид"',
        );
      },
    );

    testWidgets(
      'buttons with icons, ListTile, ChoiceChip, and EchoChatTextField align icon & text within 1 px',
      (tester) async {
        final ctrl = TextEditingController(text: 'Внешний вид');
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          _wrapApp(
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

        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.color_20_regular),
          find.text('Внешний вид').first,
          reason: 'FilledButton.icon',
        );
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.options_20_regular),
          find.text('Настройки'),
          reason: 'OutlinedButton.icon',
        );
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.shield_20_regular),
          find.text('Модерация'),
          reason: 'ListTile',
        );
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.star_20_regular),
          find.text('Избранное'),
          reason: 'ChoiceChip',
        );
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.search_20_regular),
          find.byType(EditableText),
          reason: 'EchoChatTextField prefixIcon + EditableText',
        );
      },
    );

    testWidgets(
      'ChannelTabBar tab chip and ChatterListPanel header/rows align icon & text within 1 px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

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

        // Tab chip: close icon vs channel name
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.dismiss_20_regular).first,
          find.text('forsen').first,
          reason: 'ChannelTabBar tab chip',
        );
        // ChatterListPanel header: people icon vs title
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.people_20_regular),
          find.text('Chatters - forsen'),
          reason: 'ChatterListPanel header',
        );
        // ChatterListPanel row: shield icon vs username
        _expectVerticallyAligned(
          tester,
          find.byIcon(FluentIcons.shield_20_regular).last,
          find.text('pajbot'),
          reason: 'ChatterListPanel row',
        );
      },
    );
  });
}
