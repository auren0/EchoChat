import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_lt.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_uk.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('lt'),
    Locale('ru'),
    Locale('uk'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'EchoChat'**
  String get appTitle;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to EchoChat'**
  String get welcomeTitle;

  /// No description provided for @welcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Native Twitch & Kick desktop chat with 7TV, BTTV, FFZ, and locked 60fps animated emotes.'**
  String get welcomeSubtitle;

  /// No description provided for @joinChannelShortcut.
  ///
  /// In en, this message translates to:
  /// **'Join a Channel (Ctrl+T)'**
  String get joinChannelShortcut;

  /// No description provided for @twitchLogin.
  ///
  /// In en, this message translates to:
  /// **'Twitch Login'**
  String get twitchLogin;

  /// No description provided for @benchmarkSpike.
  ///
  /// In en, this message translates to:
  /// **'60fps Spike'**
  String get benchmarkSpike;

  /// No description provided for @joinChannelTooltip.
  ///
  /// In en, this message translates to:
  /// **'Join channel (Ctrl+T)'**
  String get joinChannelTooltip;

  /// No description provided for @benchmarkTooltip.
  ///
  /// In en, this message translates to:
  /// **'Phase 0 Benchmark (5500 msgs @ 100 msg/s)'**
  String get benchmarkTooltip;

  /// No description provided for @settingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Settings & Account'**
  String get settingsTooltip;

  /// No description provided for @statusAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Anonymous'**
  String get statusAnonymous;

  /// No description provided for @statusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get statusConnecting;

  /// No description provided for @statusReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting'**
  String get statusReconnecting;

  /// No description provided for @statusOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get statusOffline;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @sectionAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get sectionAccount;

  /// No description provided for @sectionAccountDesc.
  ///
  /// In en, this message translates to:
  /// **'Connect your Twitch account to chat, moderate, and sync personal emotes.'**
  String get sectionAccountDesc;

  /// No description provided for @sectionAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get sectionAppearance;

  /// No description provided for @sectionAppearanceDesc.
  ///
  /// In en, this message translates to:
  /// **'Customize theme, accent color, language, and chat typography.'**
  String get sectionAppearanceDesc;

  /// No description provided for @sectionChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get sectionChat;

  /// No description provided for @sectionChatDesc.
  ///
  /// In en, this message translates to:
  /// **'Control message layout, timestamps, and hover behavior.'**
  String get sectionChatDesc;

  /// No description provided for @sectionModeration.
  ///
  /// In en, this message translates to:
  /// **'Moderation'**
  String get sectionModeration;

  /// No description provided for @sectionModerationDesc.
  ///
  /// In en, this message translates to:
  /// **'Configure quick inline moderation buttons shown next to messages.'**
  String get sectionModerationDesc;

  /// No description provided for @twitchCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Twitch'**
  String get twitchCardTitle;

  /// No description provided for @twitchCardDesc.
  ///
  /// In en, this message translates to:
  /// **'Reading chat works without signing in; sign in to chat and moderate.'**
  String get twitchCardDesc;

  /// No description provided for @signInWithTwitch.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Twitch'**
  String get signInWithTwitch;

  /// No description provided for @signingIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get signingIn;

  /// No description provided for @connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connected;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @advanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced (usually not needed)'**
  String get advanced;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @waitingForBrowserLogin.
  ///
  /// In en, this message translates to:
  /// **'Waiting for browser login on http://localhost:3000…'**
  String get waitingForBrowserLogin;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {login}'**
  String signedInAs(String login);

  /// No description provided for @loginCancelled.
  ///
  /// In en, this message translates to:
  /// **'Login cancelled.'**
  String get loginCancelled;

  /// No description provided for @themeLabel.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeLabel;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeOled.
  ///
  /// In en, this message translates to:
  /// **'OLED'**
  String get themeOled;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @accentLabel.
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get accentLabel;

  /// No description provided for @accentSystem.
  ///
  /// In en, this message translates to:
  /// **'System accent'**
  String get accentSystem;

  /// No description provided for @languageLabel.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageLabel;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @fontSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Font size'**
  String get fontSizeLabel;

  /// No description provided for @showTimestamps.
  ///
  /// In en, this message translates to:
  /// **'Show timestamps'**
  String get showTimestamps;

  /// No description provided for @showTimestampsDesc.
  ///
  /// In en, this message translates to:
  /// **'Display HH:MM before each chat message'**
  String get showTimestampsDesc;

  /// No description provided for @alternatingRows.
  ///
  /// In en, this message translates to:
  /// **'Alternating row shading'**
  String get alternatingRows;

  /// No description provided for @alternatingRowsDesc.
  ///
  /// In en, this message translates to:
  /// **'Subtle contrast on every second message row'**
  String get alternatingRowsDesc;

  /// No description provided for @pauseOnHover.
  ///
  /// In en, this message translates to:
  /// **'Pause chat on mouse hover'**
  String get pauseOnHover;

  /// No description provided for @pauseOnHoverDesc.
  ///
  /// In en, this message translates to:
  /// **'Freeze scrolling while hovering over messages'**
  String get pauseOnHoverDesc;

  /// No description provided for @chatPauseModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Chat pause mode'**
  String get chatPauseModeLabel;

  /// No description provided for @chatPauseModeOnHover.
  ///
  /// In en, this message translates to:
  /// **'On hover'**
  String get chatPauseModeOnHover;

  /// No description provided for @chatPauseModeOnlyWhenScrolledUp.
  ///
  /// In en, this message translates to:
  /// **'Only when scrolled up'**
  String get chatPauseModeOnlyWhenScrolledUp;

  /// No description provided for @chatPauseModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Choose whether hovering pauses chat or only scrolling up does'**
  String get chatPauseModeDesc;

  /// No description provided for @showModButtons.
  ///
  /// In en, this message translates to:
  /// **'Show inline moderation buttons'**
  String get showModButtons;

  /// No description provided for @showModButtonsDesc.
  ///
  /// In en, this message translates to:
  /// **'Quick delete, timeout, and ban actions next to each message'**
  String get showModButtonsDesc;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @emotePickerTooltip.
  ///
  /// In en, this message translates to:
  /// **'Emote picker'**
  String get emotePickerTooltip;

  /// No description provided for @kickReadOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Kick chat (read-only)'**
  String get kickReadOnlyHint;

  /// No description provided for @sendMessageHint.
  ///
  /// In en, this message translates to:
  /// **'Send a message to #{channel}… (Tab for emotes/@user)'**
  String sendMessageHint(String channel);

  /// No description provided for @readOnlySignInHint.
  ///
  /// In en, this message translates to:
  /// **'Read-only — sign in to Twitch to chat in #{channel}'**
  String readOnlySignInHint(String channel);

  /// No description provided for @tabToComplete.
  ///
  /// In en, this message translates to:
  /// **'Tab to complete'**
  String get tabToComplete;

  /// No description provided for @replyingTo.
  ///
  /// In en, this message translates to:
  /// **'Replying to @{user}: {body}'**
  String replyingTo(String user, String body);

  /// No description provided for @waitingForMessages.
  ///
  /// In en, this message translates to:
  /// **'Waiting for messages…'**
  String get waitingForMessages;

  /// No description provided for @newMessagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new message} other{{count} new messages}}'**
  String newMessagesCount(int count);

  /// No description provided for @scrollToBottom.
  ///
  /// In en, this message translates to:
  /// **'Scroll to bottom'**
  String get scrollToBottom;

  /// No description provided for @chatPausedOnHover.
  ///
  /// In en, this message translates to:
  /// **'Chat paused on hover'**
  String get chatPausedOnHover;

  /// No description provided for @joinChannelTitle.
  ///
  /// In en, this message translates to:
  /// **'Join Channel'**
  String get joinChannelTitle;

  /// No description provided for @twitchChannelLabel.
  ///
  /// In en, this message translates to:
  /// **'Twitch channel login'**
  String get twitchChannelLabel;

  /// No description provided for @kickChannelLabel.
  ///
  /// In en, this message translates to:
  /// **'Kick channel slug'**
  String get kickChannelLabel;

  /// No description provided for @channelExampleHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. forsen, xqc, caedrel, sodapoppin'**
  String get channelExampleHint;

  /// No description provided for @join.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get join;

  /// No description provided for @searchEmotesHint.
  ///
  /// In en, this message translates to:
  /// **'Search emotes…'**
  String get searchEmotesHint;

  /// No description provided for @pickerFav.
  ///
  /// In en, this message translates to:
  /// **'★ Fav'**
  String get pickerFav;

  /// No description provided for @pickerChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel'**
  String get pickerChannel;

  /// No description provided for @pickerPersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get pickerPersonal;

  /// No description provided for @noFavEmotes.
  ///
  /// In en, this message translates to:
  /// **'Right-click any emote to favorite it'**
  String get noFavEmotes;

  /// No description provided for @noMatchingEmotes.
  ///
  /// In en, this message translates to:
  /// **'No matching emotes'**
  String get noMatchingEmotes;

  /// No description provided for @pickerFooterHint.
  ///
  /// In en, this message translates to:
  /// **'Click to insert • Right-click to favorite'**
  String get pickerFooterHint;

  /// No description provided for @signInToModerate.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Twitch to run moderation actions.'**
  String get signInToModerate;

  /// No description provided for @waitingRoomId.
  ///
  /// In en, this message translates to:
  /// **'Waiting for channel room ID…'**
  String get waitingRoomId;

  /// No description provided for @missingTargetUserId.
  ///
  /// In en, this message translates to:
  /// **'Missing target user ID.'**
  String get missingTargetUserId;

  /// No description provided for @channelHistory.
  ///
  /// In en, this message translates to:
  /// **'Channel History ({count})'**
  String channelHistory(int count);

  /// No description provided for @noMessagesInSession.
  ///
  /// In en, this message translates to:
  /// **'No messages recorded in this session.'**
  String get noMessagesInSession;

  /// No description provided for @optionalModReason.
  ///
  /// In en, this message translates to:
  /// **'Optional moderation reason…'**
  String get optionalModReason;

  /// No description provided for @timeoutLabel.
  ///
  /// In en, this message translates to:
  /// **'Timeout: {duration}'**
  String timeoutLabel(String duration);

  /// No description provided for @timeoutAction.
  ///
  /// In en, this message translates to:
  /// **'Timeout {duration}'**
  String timeoutAction(String duration);

  /// No description provided for @firstTimeChatter.
  ///
  /// In en, this message translates to:
  /// **'First time chatter'**
  String get firstTimeChatter;

  /// No description provided for @liveBadge.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get liveBadge;

  /// No description provided for @offlineBadge.
  ///
  /// In en, this message translates to:
  /// **'OFFLINE'**
  String get offlineBadge;

  /// No description provided for @channelPointsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Channel points balance'**
  String get channelPointsTooltip;

  /// No description provided for @claimBonusTooltip.
  ///
  /// In en, this message translates to:
  /// **'Claim channel points bonus'**
  String get claimBonusTooltip;

  /// No description provided for @bonusClaimed.
  ///
  /// In en, this message translates to:
  /// **'Bonus claimed!'**
  String get bonusClaimed;

  /// No description provided for @openStreamTooltip.
  ///
  /// In en, this message translates to:
  /// **'Open stream in browser'**
  String get openStreamTooltip;

  /// No description provided for @pinnedByLabel.
  ///
  /// In en, this message translates to:
  /// **'Pinned by {user}'**
  String pinnedByLabel(String user);

  /// No description provided for @collapsePinnedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Collapse pinned message'**
  String get collapsePinnedTooltip;

  /// No description provided for @expandPinnedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Expand pinned message'**
  String get expandPinnedTooltip;

  /// No description provided for @dismissPinnedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Dismiss pinned message'**
  String get dismissPinnedTooltip;

  /// No description provided for @quickSwitcherTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch channel (Ctrl+K)'**
  String get quickSwitcherTooltip;

  /// No description provided for @quickSwitcherHint.
  ///
  /// In en, this message translates to:
  /// **'Switch to open channel or join…'**
  String get quickSwitcherHint;

  /// No description provided for @quickSwitcherEmpty.
  ///
  /// In en, this message translates to:
  /// **'No open channels'**
  String get quickSwitcherEmpty;

  /// No description provided for @quickSwitcherJoinChannel.
  ///
  /// In en, this message translates to:
  /// **'Join #{channel}'**
  String quickSwitcherJoinChannel(String channel);

  /// No description provided for @searchChatHint.
  ///
  /// In en, this message translates to:
  /// **'Search messages or usernames…'**
  String get searchChatHint;

  /// No description provided for @searchNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get searchNoMatches;

  /// No description provided for @searchPrevTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous match (Shift+Enter)'**
  String get searchPrevTooltip;

  /// No description provided for @searchNextTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next match (Enter)'**
  String get searchNextTooltip;

  /// No description provided for @closeSearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close search (Esc)'**
  String get closeSearchTooltip;

  /// No description provided for @sectionHotkeys.
  ///
  /// In en, this message translates to:
  /// **'Hotkeys'**
  String get sectionHotkeys;

  /// No description provided for @sectionHotkeysDesc.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts for fast desktop navigation.'**
  String get sectionHotkeysDesc;

  /// No description provided for @hotkeyCatTabs.
  ///
  /// In en, this message translates to:
  /// **'Tabs'**
  String get hotkeyCatTabs;

  /// No description provided for @hotkeyCatNavigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get hotkeyCatNavigation;

  /// No description provided for @hotkeyCatChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get hotkeyCatChat;

  /// No description provided for @hotkeyNewChannel.
  ///
  /// In en, this message translates to:
  /// **'Join a new channel'**
  String get hotkeyNewChannel;

  /// No description provided for @hotkeyCloseTab.
  ///
  /// In en, this message translates to:
  /// **'Close current tab'**
  String get hotkeyCloseTab;

  /// No description provided for @hotkeyNextTab.
  ///
  /// In en, this message translates to:
  /// **'Next tab'**
  String get hotkeyNextTab;

  /// No description provided for @hotkeyPrevTab.
  ///
  /// In en, this message translates to:
  /// **'Previous tab'**
  String get hotkeyPrevTab;

  /// No description provided for @hotkeyJumpTab.
  ///
  /// In en, this message translates to:
  /// **'Jump to tab 1–8 (9 = last)'**
  String get hotkeyJumpTab;

  /// No description provided for @hotkeyQuickSwitcher.
  ///
  /// In en, this message translates to:
  /// **'Quick channel switcher'**
  String get hotkeyQuickSwitcher;

  /// No description provided for @hotkeySearchChat.
  ///
  /// In en, this message translates to:
  /// **'Search in active chat'**
  String get hotkeySearchChat;

  /// No description provided for @hotkeyEmotePicker.
  ///
  /// In en, this message translates to:
  /// **'Toggle emote picker'**
  String get hotkeyEmotePicker;

  /// No description provided for @hotkeyRecallHistory.
  ///
  /// In en, this message translates to:
  /// **'Recall sent messages'**
  String get hotkeyRecallHistory;

  /// No description provided for @hotkeyOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get hotkeyOpenSettings;

  /// No description provided for @hotkeyClosePopups.
  ///
  /// In en, this message translates to:
  /// **'Close popups, search, or reply'**
  String get hotkeyClosePopups;

  /// No description provided for @autoModQueueHeader.
  ///
  /// In en, this message translates to:
  /// **'AutoMod queue ({count})'**
  String autoModQueueHeader(int count);

  /// No description provided for @autoModApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get autoModApprove;

  /// No description provided for @autoModDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get autoModDeny;

  /// No description provided for @modLogTitle.
  ///
  /// In en, this message translates to:
  /// **'Moderation Action Log'**
  String get modLogTitle;

  /// No description provided for @modLogTooltip.
  ///
  /// In en, this message translates to:
  /// **'Moderation action log'**
  String get modLogTooltip;

  /// No description provided for @modLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No moderation actions in this session.'**
  String get modLogEmpty;

  /// No description provided for @clearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearAll;

  /// No description provided for @undoAction.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoAction;

  /// No description provided for @undoneBadge.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get undoneBadge;

  /// No description provided for @reloginRequiredScopes.
  ///
  /// In en, this message translates to:
  /// **'Re-login required — missing Twitch scopes: {scopes}'**
  String reloginRequiredScopes(String scopes);

  /// No description provided for @reloginAction.
  ///
  /// In en, this message translates to:
  /// **'Re-login'**
  String get reloginAction;

  /// No description provided for @shiftLongerTimeoutHint.
  ///
  /// In en, this message translates to:
  /// **'Shift+click = longer timeout'**
  String get shiftLongerTimeoutHint;

  /// No description provided for @unbanTooltip.
  ///
  /// In en, this message translates to:
  /// **'Unban / remove timeout'**
  String get unbanTooltip;

  /// No description provided for @unbanLabel.
  ///
  /// In en, this message translates to:
  /// **'Unban'**
  String get unbanLabel;

  /// No description provided for @replyTooltip.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get replyTooltip;

  /// No description provided for @copyMessageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy message'**
  String get copyMessageTooltip;

  /// No description provided for @copyLabel.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copyLabel;

  /// No description provided for @copiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copiedToClipboard;

  /// No description provided for @cmdTwitchOnly.
  ///
  /// In en, this message translates to:
  /// **'Slash commands are only supported on Twitch channels.'**
  String get cmdTwitchOnly;

  /// No description provided for @cmdSignInRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Twitch to use slash commands.'**
  String get cmdSignInRequired;

  /// No description provided for @cmdUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown command: {cmd}'**
  String cmdUnknown(String cmd);

  /// No description provided for @cmdUsageError.
  ///
  /// In en, this message translates to:
  /// **'Usage: {usage}'**
  String cmdUsageError(String usage);

  /// No description provided for @cmdUserNotFound.
  ///
  /// In en, this message translates to:
  /// **'User \"{user}\" not found.'**
  String cmdUserNotFound(String user);

  /// No description provided for @cmdSuccess.
  ///
  /// In en, this message translates to:
  /// **'Command {cmd} succeeded.'**
  String cmdSuccess(String cmd);

  /// No description provided for @cmdFailed.
  ///
  /// In en, this message translates to:
  /// **'Command failed: {error}'**
  String cmdFailed(String error);

  /// No description provided for @cmdDescBan.
  ///
  /// In en, this message translates to:
  /// **'Permanently ban a user'**
  String get cmdDescBan;

  /// No description provided for @cmdDescUnban.
  ///
  /// In en, this message translates to:
  /// **'Unban a user'**
  String get cmdDescUnban;

  /// No description provided for @cmdDescTimeout.
  ///
  /// In en, this message translates to:
  /// **'Temporarily time out a user'**
  String get cmdDescTimeout;

  /// No description provided for @cmdDescUntimeout.
  ///
  /// In en, this message translates to:
  /// **'Remove a user\'s timeout'**
  String get cmdDescUntimeout;

  /// No description provided for @cmdDescDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete a message by ID'**
  String get cmdDescDelete;

  /// No description provided for @cmdDescClear.
  ///
  /// In en, this message translates to:
  /// **'Clear all messages in chat'**
  String get cmdDescClear;

  /// No description provided for @cmdDescSlow.
  ///
  /// In en, this message translates to:
  /// **'Enable slow mode (3–120s)'**
  String get cmdDescSlow;

  /// No description provided for @cmdDescSlowoff.
  ///
  /// In en, this message translates to:
  /// **'Disable slow mode'**
  String get cmdDescSlowoff;

  /// No description provided for @cmdDescFollowers.
  ///
  /// In en, this message translates to:
  /// **'Enable follower-only chat'**
  String get cmdDescFollowers;

  /// No description provided for @cmdDescFollowersoff.
  ///
  /// In en, this message translates to:
  /// **'Disable follower-only chat'**
  String get cmdDescFollowersoff;

  /// No description provided for @cmdDescSubscribers.
  ///
  /// In en, this message translates to:
  /// **'Enable subscriber-only chat'**
  String get cmdDescSubscribers;

  /// No description provided for @cmdDescSubscribersoff.
  ///
  /// In en, this message translates to:
  /// **'Disable subscriber-only chat'**
  String get cmdDescSubscribersoff;

  /// No description provided for @cmdDescEmoteonly.
  ///
  /// In en, this message translates to:
  /// **'Enable emote-only chat'**
  String get cmdDescEmoteonly;

  /// No description provided for @cmdDescEmoteonlyoff.
  ///
  /// In en, this message translates to:
  /// **'Disable emote-only chat'**
  String get cmdDescEmoteonlyoff;

  /// No description provided for @cmdDescUniquechat.
  ///
  /// In en, this message translates to:
  /// **'Enable unique chat (R9K)'**
  String get cmdDescUniquechat;

  /// No description provided for @cmdDescUniquechatoff.
  ///
  /// In en, this message translates to:
  /// **'Disable unique chat'**
  String get cmdDescUniquechatoff;

  /// No description provided for @cmdDescVip.
  ///
  /// In en, this message translates to:
  /// **'Grant VIP status to a user'**
  String get cmdDescVip;

  /// No description provided for @cmdDescUnvip.
  ///
  /// In en, this message translates to:
  /// **'Revoke VIP status from a user'**
  String get cmdDescUnvip;

  /// No description provided for @cmdDescMod.
  ///
  /// In en, this message translates to:
  /// **'Grant moderator status'**
  String get cmdDescMod;

  /// No description provided for @cmdDescUnmod.
  ///
  /// In en, this message translates to:
  /// **'Revoke moderator status'**
  String get cmdDescUnmod;

  /// No description provided for @cmdDescRaid.
  ///
  /// In en, this message translates to:
  /// **'Start a raid to another channel'**
  String get cmdDescRaid;

  /// No description provided for @cmdDescUnraid.
  ///
  /// In en, this message translates to:
  /// **'Cancel an active raid'**
  String get cmdDescUnraid;

  /// No description provided for @cmdDescAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Send a highlighted announcement'**
  String get cmdDescAnnounce;

  /// No description provided for @cmdDescShoutout.
  ///
  /// In en, this message translates to:
  /// **'Give a shoutout to a channel'**
  String get cmdDescShoutout;

  /// No description provided for @cmdDescMarker.
  ///
  /// In en, this message translates to:
  /// **'Create a stream marker'**
  String get cmdDescMarker;

  /// No description provided for @cmdDescMe.
  ///
  /// In en, this message translates to:
  /// **'Send an italicized action message'**
  String get cmdDescMe;

  /// No description provided for @cmdDescBlock.
  ///
  /// In en, this message translates to:
  /// **'Block a Twitch user'**
  String get cmdDescBlock;

  /// No description provided for @cmdDescUnblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock a Twitch user'**
  String get cmdDescUnblock;

  /// No description provided for @sectionFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters & Banwords'**
  String get sectionFilters;

  /// No description provided for @sectionFiltersDesc.
  ///
  /// In en, this message translates to:
  /// **'Highlight, hide, mute mentions, ignore users, and censor banwords.'**
  String get sectionFiltersDesc;

  /// No description provided for @filtersRulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter Rules'**
  String get filtersRulesTitle;

  /// No description provided for @filtersIgnoreListTitle.
  ///
  /// In en, this message translates to:
  /// **'Ignore List'**
  String get filtersIgnoreListTitle;

  /// No description provided for @filtersBanwordsTitle.
  ///
  /// In en, this message translates to:
  /// **'Banwords & Blocked Terms'**
  String get filtersBanwordsTitle;

  /// No description provided for @filtersJsonTitle.
  ///
  /// In en, this message translates to:
  /// **'Import / Export JSON'**
  String get filtersJsonTitle;

  /// No description provided for @filtersPatternHint.
  ///
  /// In en, this message translates to:
  /// **'Pattern (user, phrase, regex, badge)…'**
  String get filtersPatternHint;

  /// No description provided for @filtersChannelOptionalHint.
  ///
  /// In en, this message translates to:
  /// **'#channel (optional)'**
  String get filtersChannelOptionalHint;

  /// No description provided for @filtersIgnoreHint.
  ///
  /// In en, this message translates to:
  /// **'Username to ignore…'**
  String get filtersIgnoreHint;

  /// No description provided for @filtersBanwordHint.
  ///
  /// In en, this message translates to:
  /// **'Banned word or regex…'**
  String get filtersBanwordHint;

  /// No description provided for @filtersGlobalScope.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get filtersGlobalScope;

  /// No description provided for @addLabel.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addLabel;

  /// No description provided for @filterTypeUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get filterTypeUser;

  /// No description provided for @filterTypePhrase.
  ///
  /// In en, this message translates to:
  /// **'Phrase'**
  String get filterTypePhrase;

  /// No description provided for @filterTypeBadge.
  ///
  /// In en, this message translates to:
  /// **'Badge'**
  String get filterTypeBadge;

  /// No description provided for @filterActionHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get filterActionHide;

  /// No description provided for @filterActionHighlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight'**
  String get filterActionHighlight;

  /// No description provided for @filterActionSound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get filterActionSound;

  /// No description provided for @filterActionMuteMentions.
  ///
  /// In en, this message translates to:
  /// **'Mute mentions'**
  String get filterActionMuteMentions;

  /// No description provided for @banwordReplaceStars.
  ///
  /// In en, this message translates to:
  /// **'Replace with ***'**
  String get banwordReplaceStars;

  /// No description provided for @banwordHideMessage.
  ///
  /// In en, this message translates to:
  /// **'Hide message'**
  String get banwordHideMessage;

  /// No description provided for @filtersSyncBlockedTerms.
  ///
  /// In en, this message translates to:
  /// **'Sync channel Blocked Terms (mods)'**
  String get filtersSyncBlockedTerms;

  /// No description provided for @filtersSyncBlockedTermsDesc.
  ///
  /// In en, this message translates to:
  /// **'Pull channel Blocked Terms from Twitch Helix into local banwords'**
  String get filtersSyncBlockedTermsDesc;

  /// No description provided for @filtersSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync active channel'**
  String get filtersSyncNow;

  /// No description provided for @filtersExportJson.
  ///
  /// In en, this message translates to:
  /// **'Copy JSON'**
  String get filtersExportJson;

  /// No description provided for @filtersImportJson.
  ///
  /// In en, this message translates to:
  /// **'Import JSON'**
  String get filtersImportJson;

  /// No description provided for @filtersImportAction.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get filtersImportAction;

  /// No description provided for @filtersExportedClipboard.
  ///
  /// In en, this message translates to:
  /// **'Filters JSON copied to clipboard.'**
  String get filtersExportedClipboard;

  /// No description provided for @filtersImportedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Filters imported successfully.'**
  String get filtersImportedSuccess;

  /// No description provided for @filtersImportError.
  ///
  /// In en, this message translates to:
  /// **'Invalid JSON'**
  String get filtersImportError;

  /// No description provided for @filtersOpenTwitchChannelFirst.
  ///
  /// In en, this message translates to:
  /// **'Open a Twitch channel tab first to sync Blocked Terms.'**
  String get filtersOpenTwitchChannelFirst;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings…'**
  String get settingsSearchHint;

  /// No description provided for @sectionAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get sectionAbout;

  /// No description provided for @sectionAboutDesc.
  ///
  /// In en, this message translates to:
  /// **'Application version, platform support, and credits.'**
  String get sectionAboutDesc;

  /// No description provided for @emoteSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Emote size'**
  String get emoteSizeLabel;

  /// No description provided for @timestampFormatLabel.
  ///
  /// In en, this message translates to:
  /// **'Timestamp format'**
  String get timestampFormatLabel;

  /// No description provided for @timestampOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get timestampOff;

  /// No description provided for @timestamp12h.
  ///
  /// In en, this message translates to:
  /// **'12h'**
  String get timestamp12h;

  /// No description provided for @showBadgesLabel.
  ///
  /// In en, this message translates to:
  /// **'Show chat badges'**
  String get showBadgesLabel;

  /// No description provided for @showBadgesDesc.
  ///
  /// In en, this message translates to:
  /// **'Display broadcaster, mod, VIP, subscriber, and 7TV badges'**
  String get showBadgesDesc;

  /// No description provided for @replyThreadsLabel.
  ///
  /// In en, this message translates to:
  /// **'Show reply threads'**
  String get replyThreadsLabel;

  /// No description provided for @replyThreadsDesc.
  ///
  /// In en, this message translates to:
  /// **'Display the parent message context above replies'**
  String get replyThreadsDesc;

  /// No description provided for @mentionSoundLabel.
  ///
  /// In en, this message translates to:
  /// **'Mention sound'**
  String get mentionSoundLabel;

  /// No description provided for @mentionSoundDesc.
  ///
  /// In en, this message translates to:
  /// **'Play a subtle alert sound when someone mentions you'**
  String get mentionSoundDesc;

  /// No description provided for @deletedMessagesLabel.
  ///
  /// In en, this message translates to:
  /// **'Messages deleted by a moderator'**
  String get deletedMessagesLabel;

  /// No description provided for @clearedChatMessagesLabel.
  ///
  /// In en, this message translates to:
  /// **'Banned or timed-out user messages (CLEARCHAT)'**
  String get clearedChatMessagesLabel;

  /// No description provided for @deletedStrikeThrough.
  ///
  /// In en, this message translates to:
  /// **'Show dimmed with strikethrough'**
  String get deletedStrikeThrough;

  /// No description provided for @deletedHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get deletedHide;

  /// No description provided for @deletedShowNormally.
  ///
  /// In en, this message translates to:
  /// **'Show normally'**
  String get deletedShowNormally;

  /// No description provided for @msgLabelDeleted.
  ///
  /// In en, this message translates to:
  /// **'deleted'**
  String get msgLabelDeleted;

  /// No description provided for @msgLabelBanned.
  ///
  /// In en, this message translates to:
  /// **'banned'**
  String get msgLabelBanned;

  /// No description provided for @msgLabelTimedOut.
  ///
  /// In en, this message translates to:
  /// **'timed out {duration}'**
  String msgLabelTimedOut(String duration);

  /// No description provided for @messageLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Message history limit per tab'**
  String get messageLimitLabel;

  /// No description provided for @cmdDescChatters.
  ///
  /// In en, this message translates to:
  /// **'Open the channel chatter list'**
  String get cmdDescChatters;

  /// No description provided for @hotkeyChatterList.
  ///
  /// In en, this message translates to:
  /// **'Toggle chatter list'**
  String get hotkeyChatterList;

  /// No description provided for @chattersTooltip.
  ///
  /// In en, this message translates to:
  /// **'Chatter list (Ctrl+L)'**
  String get chattersTooltip;

  /// No description provided for @chattersTitle.
  ///
  /// In en, this message translates to:
  /// **'Chatters - {channel}'**
  String chattersTitle(String channel);

  /// No description provided for @chattersRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get chattersRefresh;

  /// No description provided for @chattersSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Filter chatters…'**
  String get chattersSearchHint;

  /// No description provided for @chattersUpdatedAt.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String chattersUpdatedAt(String time);

  /// No description provided for @chattersLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading chatters…'**
  String get chattersLoading;

  /// No description provided for @chattersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No chatters seen yet.'**
  String get chattersEmpty;

  /// No description provided for @chattersNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching chatters.'**
  String get chattersNoMatches;

  /// No description provided for @chattersCopyName.
  ///
  /// In en, this message translates to:
  /// **'Copy username'**
  String get chattersCopyName;

  /// No description provided for @chattersMention.
  ///
  /// In en, this message translates to:
  /// **'Mention in chat'**
  String get chattersMention;

  /// No description provided for @chattersRoleBroadcaster.
  ///
  /// In en, this message translates to:
  /// **'Broadcaster'**
  String get chattersRoleBroadcaster;

  /// No description provided for @chattersRoleStaff.
  ///
  /// In en, this message translates to:
  /// **'Staff / Admins'**
  String get chattersRoleStaff;

  /// No description provided for @chattersRoleModerators.
  ///
  /// In en, this message translates to:
  /// **'Moderators'**
  String get chattersRoleModerators;

  /// No description provided for @chattersRoleVips.
  ///
  /// In en, this message translates to:
  /// **'VIPs'**
  String get chattersRoleVips;

  /// No description provided for @chattersRoleChatters.
  ///
  /// In en, this message translates to:
  /// **'Chatters'**
  String get chattersRoleChatters;

  /// No description provided for @chattersFallbackKick.
  ///
  /// In en, this message translates to:
  /// **'Showing recent chatters from this session. Kick does not provide a full chatter list API.'**
  String get chattersFallbackKick;

  /// No description provided for @chattersFallbackSignIn.
  ///
  /// In en, this message translates to:
  /// **'Showing recent chatters from this session. Sign in to Twitch to load the full list if you moderate this channel.'**
  String get chattersFallbackSignIn;

  /// No description provided for @chattersFallbackMissingScope.
  ///
  /// In en, this message translates to:
  /// **'Re-login required for moderator:read:chatters scope. Showing recent chatters from this session.'**
  String get chattersFallbackMissingScope;

  /// No description provided for @chattersFallbackNotMod.
  ///
  /// In en, this message translates to:
  /// **'Showing recent chatters from this session. Full Twitch chatter list is only available to the broadcaster and moderators.'**
  String get chattersFallbackNotMod;

  /// No description provided for @chattersFallbackError.
  ///
  /// In en, this message translates to:
  /// **'Could not load full chatter list ({error}). Showing recent chatters.'**
  String chattersFallbackError(String error);

  /// No description provided for @hotkeyPressKeys.
  ///
  /// In en, this message translates to:
  /// **'Press keys…'**
  String get hotkeyPressKeys;

  /// No description provided for @hotkeyRecordHint.
  ///
  /// In en, this message translates to:
  /// **'Click an action, then press a new key combination. Press Esc to cancel.'**
  String get hotkeyRecordHint;

  /// No description provided for @hotkeyConflict.
  ///
  /// In en, this message translates to:
  /// **'{shortcut} is already bound to \"{action}\".'**
  String hotkeyConflict(String shortcut, String action);

  /// No description provided for @hotkeyRequiresModifier.
  ///
  /// In en, this message translates to:
  /// **'Include Ctrl or Alt (or use a Function key) so typing in text fields isn\'t interrupted.'**
  String get hotkeyRequiresModifier;

  /// No description provided for @hotkeyReservedShortcut.
  ///
  /// In en, this message translates to:
  /// **'{shortcut} is reserved for text editing and cannot be reassigned.'**
  String hotkeyReservedShortcut(String shortcut);

  /// No description provided for @hotkeyResetAction.
  ///
  /// In en, this message translates to:
  /// **'Reset shortcut'**
  String get hotkeyResetAction;

  /// No description provided for @hotkeyResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all'**
  String get hotkeyResetAll;

  /// No description provided for @hotkeyFixedShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Built-in shortcuts'**
  String get hotkeyFixedShortcuts;

  /// No description provided for @closeEmotePickerOutside.
  ///
  /// In en, this message translates to:
  /// **'Close emote picker when clicking outside'**
  String get closeEmotePickerOutside;

  /// No description provided for @closeEmotePickerOutsideDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically close the emote picker when you click anywhere outside it'**
  String get closeEmotePickerOutsideDesc;

  /// No description provided for @smoothScrollingLabel.
  ///
  /// In en, this message translates to:
  /// **'Smooth scrolling'**
  String get smoothScrollingLabel;

  /// No description provided for @smoothScrollingDesc.
  ///
  /// In en, this message translates to:
  /// **'Interpolate mouse-wheel, keyboard, and auto-scroll motion. Touchpad scrolling and scrollbar dragging stay direct.'**
  String get smoothScrollingDesc;

  /// No description provided for @smoothScrollingOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get smoothScrollingOff;

  /// No description provided for @smoothScrollingSmooth.
  ///
  /// In en, this message translates to:
  /// **'Smooth'**
  String get smoothScrollingSmooth;

  /// No description provided for @smoothScrollingVerySmooth.
  ///
  /// In en, this message translates to:
  /// **'Very smooth'**
  String get smoothScrollingVerySmooth;

  /// No description provided for @emoteHoverPreviewLabel.
  ///
  /// In en, this message translates to:
  /// **'Emote preview on hover'**
  String get emoteHoverPreviewLabel;

  /// No description provided for @emoteHoverPreviewDesc.
  ///
  /// In en, this message translates to:
  /// **'Show a floating preview card when hovering emotes in chat and the emote picker'**
  String get emoteHoverPreviewDesc;

  /// No description provided for @emotePreviewSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Preview size'**
  String get emotePreviewSizeLabel;

  /// No description provided for @emotePreviewSizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get emotePreviewSizeSmall;

  /// No description provided for @emotePreviewSizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get emotePreviewSizeMedium;

  /// No description provided for @emotePreviewSizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get emotePreviewSizeLarge;

  /// No description provided for @emotePreviewDelayLabel.
  ///
  /// In en, this message translates to:
  /// **'Preview delay'**
  String get emotePreviewDelayLabel;

  /// No description provided for @emotePreviewDelayInstant.
  ///
  /// In en, this message translates to:
  /// **'Instant'**
  String get emotePreviewDelayInstant;

  /// No description provided for @emotePreviewDelayShort.
  ///
  /// In en, this message translates to:
  /// **'Short'**
  String get emotePreviewDelayShort;

  /// No description provided for @emotePreviewDelayNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get emotePreviewDelayNormal;

  /// No description provided for @emoteTypeChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel {provider} Emote'**
  String emoteTypeChannel(String provider);

  /// No description provided for @emoteTypeGlobal.
  ///
  /// In en, this message translates to:
  /// **'Global {provider} Emote'**
  String emoteTypeGlobal(String provider);

  /// No description provided for @emoteTypePersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal {provider} Emote'**
  String emoteTypePersonal(String provider);

  /// No description provided for @emoteTypeGeneric.
  ///
  /// In en, this message translates to:
  /// **'{provider} Emote'**
  String emoteTypeGeneric(String provider);

  /// No description provided for @emotePreviewBy.
  ///
  /// In en, this message translates to:
  /// **'By: {author}'**
  String emotePreviewBy(String author);

  /// No description provided for @deviceLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Twitch'**
  String get deviceLoginTitle;

  /// No description provided for @deviceLoginStepHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the code, press Authorize, come back.'**
  String get deviceLoginStepHint;

  /// No description provided for @deviceLoginRequestingCode.
  ///
  /// In en, this message translates to:
  /// **'Requesting sign-in code from Twitch…'**
  String get deviceLoginRequestingCode;

  /// No description provided for @deviceLoginCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Your activation code'**
  String get deviceLoginCodeLabel;

  /// No description provided for @deviceLoginCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get deviceLoginCopyCode;

  /// No description provided for @deviceLoginCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied to clipboard'**
  String get deviceLoginCodeCopied;

  /// No description provided for @deviceLoginOpenActivate.
  ///
  /// In en, this message translates to:
  /// **'Open twitch.tv/activate'**
  String get deviceLoginOpenActivate;

  /// No description provided for @deviceLoginWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for authorization…'**
  String get deviceLoginWaiting;

  /// No description provided for @deviceLoginExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'Expires in {time}'**
  String deviceLoginExpiresIn(String time);

  /// No description provided for @deviceLoginTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get deviceLoginTryAgain;

  /// No description provided for @deviceLoginCopyDetails.
  ///
  /// In en, this message translates to:
  /// **'Copy details'**
  String get deviceLoginCopyDetails;

  /// No description provided for @deviceLoginDetailsCopied.
  ///
  /// In en, this message translates to:
  /// **'Details copied'**
  String get deviceLoginDetailsCopied;

  /// No description provided for @authErrNoInternet.
  ///
  /// In en, this message translates to:
  /// **'Could not reach Twitch. Check your internet connection and try again.'**
  String get authErrNoInternet;

  /// No description provided for @authErrCodeExpired.
  ///
  /// In en, this message translates to:
  /// **'The sign-in code expired before authorization completed.'**
  String get authErrCodeExpired;

  /// No description provided for @authErrAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'Authorization was denied on Twitch.'**
  String get authErrAccessDenied;

  /// No description provided for @authErrInvalidClientId.
  ///
  /// In en, this message translates to:
  /// **'Twitch rejected the Client ID. Check that the Client ID is registered as a Public client.'**
  String get authErrInvalidClientId;

  /// No description provided for @authErrUnexpected.
  ///
  /// In en, this message translates to:
  /// **'Twitch returned an unexpected response.'**
  String get authErrUnexpected;

  /// No description provided for @authErrRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Your Twitch session expired. Please sign in again.'**
  String get authErrRefreshFailed;

  /// No description provided for @authErrTransient.
  ///
  /// In en, this message translates to:
  /// **'Twitch is temporarily unavailable. EchoChat will keep your session and retry automatically.'**
  String get authErrTransient;

  /// No description provided for @authReconnectingStatus.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting session…'**
  String get authReconnectingStatus;

  /// No description provided for @authCopyDiagnosticLog.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic log'**
  String get authCopyDiagnosticLog;

  /// No description provided for @authDiagnosticLogCopied.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic log copied'**
  String get authDiagnosticLogCopied;

  /// No description provided for @animationsLabel.
  ///
  /// In en, this message translates to:
  /// **'Animations'**
  String get animationsLabel;

  /// No description provided for @animationsFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get animationsFull;

  /// No description provided for @animationsReduced.
  ///
  /// In en, this message translates to:
  /// **'Reduced'**
  String get animationsReduced;

  /// No description provided for @animationsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get animationsOff;

  /// No description provided for @animationsDesc.
  ///
  /// In en, this message translates to:
  /// **'Controls UI transitions and live chat setting animations. Respects the OS reduce-motion preference.'**
  String get animationsDesc;

  /// No description provided for @inactiveTabsLabel.
  ///
  /// In en, this message translates to:
  /// **'Inactive tabs'**
  String get inactiveTabsLabel;

  /// No description provided for @inactiveTabsFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get inactiveTabsFull;

  /// No description provided for @inactiveTabsAvatarOnly.
  ///
  /// In en, this message translates to:
  /// **'Avatar only'**
  String get inactiveTabsAvatarOnly;

  /// No description provided for @inactiveTabsDesc.
  ///
  /// In en, this message translates to:
  /// **'Show only the channel avatar on inactive tabs to fit more channels in the tab bar.'**
  String get inactiveTabsDesc;

  /// No description provided for @modCannotBanModOrBroadcaster.
  ///
  /// In en, this message translates to:
  /// **'You can\'t ban or time out a moderator or the broadcaster'**
  String get modCannotBanModOrBroadcaster;

  /// No description provided for @modLogFailedBadge.
  ///
  /// In en, this message translates to:
  /// **'FAILED'**
  String get modLogFailedBadge;

  /// No description provided for @accountAdd.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get accountAdd;

  /// No description provided for @accountSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get accountSwitch;

  /// No description provided for @accountActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get accountActive;

  /// No description provided for @accountSwitching.
  ///
  /// In en, this message translates to:
  /// **'Switching account…'**
  String get accountSwitching;

  /// No description provided for @accountSwitchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch or manage Twitch accounts'**
  String get accountSwitchTooltip;

  /// No description provided for @accountRememberPerChannelLabel.
  ///
  /// In en, this message translates to:
  /// **'Remember which account each channel uses'**
  String get accountRememberPerChannelLabel;

  /// No description provided for @accountRememberPerChannelDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically switch to the account last used in a channel when selecting its tab.'**
  String get accountRememberPerChannelDesc;

  /// No description provided for @deviceLoginCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get deviceLoginCopyLink;

  /// No description provided for @deviceLoginLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get deviceLoginLinkCopied;

  /// No description provided for @deviceLoginOtherAccountNote.
  ///
  /// In en, this message translates to:
  /// **'Twitch signs in with the account currently logged in in your browser. To add another account, first log in to it on twitch.tv or open the activation link in a private window.'**
  String get deviceLoginOtherAccountNote;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'lt', 'ru', 'uk'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'lt':
      return AppLocalizationsLt();
    case 'ru':
      return AppLocalizationsRu();
    case 'uk':
      return AppLocalizationsUk();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
