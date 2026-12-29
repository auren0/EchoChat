// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'EchoChat';

  @override
  String get welcomeTitle => 'Welcome to EchoChat';

  @override
  String get welcomeSubtitle =>
      'Native Twitch & Kick desktop chat with 7TV, BTTV, FFZ, and locked 60fps animated emotes.';

  @override
  String get joinChannelShortcut => 'Join a Channel (Ctrl+T)';

  @override
  String get twitchLogin => 'Twitch Login';

  @override
  String get benchmarkSpike => '60fps Spike';

  @override
  String get joinChannelTooltip => 'Join channel (Ctrl+T)';

  @override
  String get benchmarkTooltip => 'Phase 0 Benchmark (5500 msgs @ 100 msg/s)';

  @override
  String get settingsTooltip => 'Settings & Account';

  @override
  String get statusAnonymous => 'Anonymous';

  @override
  String get statusConnecting => 'Connecting';

  @override
  String get statusReconnecting => 'Reconnecting';

  @override
  String get statusOffline => 'Offline';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get sectionAccount => 'Account';

  @override
  String get sectionAccountDesc =>
      'Connect your Twitch account to chat, moderate, and sync personal emotes.';

  @override
  String get sectionAppearance => 'Appearance';

  @override
  String get sectionAppearanceDesc =>
      'Customize theme, accent color, language, and chat typography.';

  @override
  String get sectionChat => 'Chat';

  @override
  String get sectionChatDesc =>
      'Control message layout, timestamps, and hover behavior.';

  @override
  String get sectionModeration => 'Moderation';

  @override
  String get sectionModerationDesc =>
      'Configure quick inline moderation buttons shown next to messages.';

  @override
  String get twitchCardTitle => 'Sign in to Twitch';

  @override
  String get twitchCardDesc =>
      'Reading chat works without signing in; sign in to chat and moderate.';

  @override
  String get signInWithTwitch => 'Sign in with Twitch';

  @override
  String get signingIn => 'Signing in…';

  @override
  String get connected => 'Connected';

  @override
  String get signOut => 'Sign out';

  @override
  String get advanced => 'Advanced (usually not needed)';

  @override
  String get cancel => 'Cancel';

  @override
  String get waitingForBrowserLogin =>
      'Waiting for browser login on http://localhost:3000…';

  @override
  String signedInAs(String login) {
    return 'Signed in as $login';
  }

  @override
  String get loginCancelled => 'Login cancelled.';

  @override
  String get themeLabel => 'Theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeOled => 'OLED';

  @override
  String get themeLight => 'Light';

  @override
  String get accentLabel => 'Accent color';

  @override
  String get accentSystem => 'System accent';

  @override
  String get languageLabel => 'Language';

  @override
  String get languageSystem => 'System';

  @override
  String get fontSizeLabel => 'Font size';

  @override
  String get showTimestamps => 'Show timestamps';

  @override
  String get showTimestampsDesc => 'Display HH:MM before each chat message';

  @override
  String get alternatingRows => 'Alternating row shading';

  @override
  String get alternatingRowsDesc =>
      'Subtle contrast on every second message row';

  @override
  String get pauseOnHover => 'Pause chat on mouse hover';

  @override
  String get pauseOnHoverDesc =>
      'Freeze scrolling while hovering over messages';

  @override
  String get chatPauseModeLabel => 'Chat pause mode';

  @override
  String get chatPauseModeOnHover => 'On hover';

  @override
  String get chatPauseModeOnlyWhenScrolledUp => 'Only when scrolled up';

  @override
  String get chatPauseModeDesc =>
      'Choose whether hovering pauses chat or only scrolling up does';

  @override
  String get showModButtons => 'Show inline moderation buttons';

  @override
  String get showModButtonsDesc =>
      'Quick delete, timeout, and ban actions next to each message';

  @override
  String get send => 'Send';

  @override
  String get signIn => 'Sign in';

  @override
  String get emotePickerTooltip => 'Emote picker';

  @override
  String get kickReadOnlyHint => 'Kick chat (read-only)';

  @override
  String sendMessageHint(String channel) {
    return 'Send a message to #$channel… (Tab for emotes/@user)';
  }

  @override
  String readOnlySignInHint(String channel) {
    return 'Read-only — sign in to Twitch to chat in #$channel';
  }

  @override
  String get tabToComplete => 'Tab to complete';

  @override
  String replyingTo(String user, String body) {
    return 'Replying to @$user: $body';
  }

  @override
  String get waitingForMessages => 'Waiting for messages…';

  @override
  String newMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '1 new message',
    );
    return '$_temp0';
  }

  @override
  String get scrollToBottom => 'Scroll to bottom';

  @override
  String get chatPausedOnHover => 'Chat paused on hover';

  @override
  String get joinChannelTitle => 'Join Channel';

  @override
  String get twitchChannelLabel => 'Twitch channel login';

  @override
  String get kickChannelLabel => 'Kick channel slug';

  @override
  String get channelExampleHint => 'e.g. forsen, xqc, caedrel, sodapoppin';

  @override
  String get join => 'Join';

  @override
  String get searchEmotesHint => 'Search emotes…';

  @override
  String get pickerFav => '★ Fav';

  @override
  String get pickerChannel => 'Channel';

  @override
  String get pickerPersonal => 'Personal';

  @override
  String get noFavEmotes => 'Right-click any emote to favorite it';

  @override
  String get noMatchingEmotes => 'No matching emotes';

  @override
  String get pickerFooterHint => 'Click to insert • Right-click to favorite';

  @override
  String get signInToModerate => 'Sign in to Twitch to run moderation actions.';

  @override
  String get waitingRoomId => 'Waiting for channel room ID…';

  @override
  String get missingTargetUserId => 'Missing target user ID.';

  @override
  String channelHistory(int count) {
    return 'Channel History ($count)';
  }

  @override
  String get noMessagesInSession => 'No messages recorded in this session.';

  @override
  String get optionalModReason => 'Optional moderation reason…';

  @override
  String timeoutLabel(String duration) {
    return 'Timeout: $duration';
  }

  @override
  String timeoutAction(String duration) {
    return 'Timeout $duration';
  }

  @override
  String get firstTimeChatter => 'First time chatter';

  @override
  String get liveBadge => 'LIVE';

  @override
  String get offlineBadge => 'OFFLINE';

  @override
  String get channelPointsTooltip => 'Channel points balance';

  @override
  String get claimBonusTooltip => 'Claim channel points bonus';

  @override
  String get bonusClaimed => 'Bonus claimed!';

  @override
  String get openStreamTooltip => 'Open stream in browser';

  @override
  String pinnedByLabel(String user) {
    return 'Pinned by $user';
  }

  @override
  String get collapsePinnedTooltip => 'Collapse pinned message';

  @override
  String get expandPinnedTooltip => 'Expand pinned message';

  @override
  String get dismissPinnedTooltip => 'Dismiss pinned message';

  @override
  String get quickSwitcherTooltip => 'Switch channel (Ctrl+K)';

  @override
  String get quickSwitcherHint => 'Switch to open channel or join…';

  @override
  String get quickSwitcherEmpty => 'No open channels';

  @override
  String quickSwitcherJoinChannel(String channel) {
    return 'Join #$channel';
  }

  @override
  String get searchChatHint => 'Search messages or usernames…';

  @override
  String get searchNoMatches => 'No matches';

  @override
  String get searchPrevTooltip => 'Previous match (Shift+Enter)';

  @override
  String get searchNextTooltip => 'Next match (Enter)';

  @override
  String get closeSearchTooltip => 'Close search (Esc)';

  @override
  String get sectionHotkeys => 'Hotkeys';

  @override
  String get sectionHotkeysDesc =>
      'Keyboard shortcuts for fast desktop navigation.';

  @override
  String get hotkeyCatTabs => 'Tabs';

  @override
  String get hotkeyCatNavigation => 'Navigation';

  @override
  String get hotkeyCatChat => 'Chat';

  @override
  String get hotkeyNewChannel => 'Join a new channel';

  @override
  String get hotkeyCloseTab => 'Close current tab';

  @override
  String get hotkeyNextTab => 'Next tab';

  @override
  String get hotkeyPrevTab => 'Previous tab';

  @override
  String get hotkeyJumpTab => 'Jump to tab 1–8 (9 = last)';

  @override
  String get hotkeyQuickSwitcher => 'Quick channel switcher';

  @override
  String get hotkeySearchChat => 'Search in active chat';

  @override
  String get hotkeyEmotePicker => 'Toggle emote picker';

  @override
  String get hotkeyRecallHistory => 'Recall sent messages';

  @override
  String get hotkeyOpenSettings => 'Open Settings';

  @override
  String get hotkeyClosePopups => 'Close popups, search, or reply';

  @override
  String autoModQueueHeader(int count) {
    return 'AutoMod queue ($count)';
  }

  @override
  String get autoModApprove => 'Approve';

  @override
  String get autoModDeny => 'Deny';

  @override
  String get modLogTitle => 'Moderation Action Log';

  @override
  String get modLogTooltip => 'Moderation action log';

  @override
  String get modLogEmpty => 'No moderation actions in this session.';

  @override
  String get clearAll => 'Clear';

  @override
  String get undoAction => 'Undo';

  @override
  String get undoneBadge => 'Undone';

  @override
  String reloginRequiredScopes(String scopes) {
    return 'Re-login required — missing Twitch scopes: $scopes';
  }

  @override
  String get reloginAction => 'Re-login';

  @override
  String get shiftLongerTimeoutHint => 'Shift+click = longer timeout';

  @override
  String get unbanTooltip => 'Unban / remove timeout';

  @override
  String get unbanLabel => 'Unban';

  @override
  String get replyTooltip => 'Reply';

  @override
  String get copyMessageTooltip => 'Copy message';

  @override
  String get copyLabel => 'Copy';

  @override
  String get copiedToClipboard => 'Copied to clipboard';

  @override
  String get cmdTwitchOnly =>
      'Slash commands are only supported on Twitch channels.';

  @override
  String get cmdSignInRequired => 'Sign in to Twitch to use slash commands.';

  @override
  String cmdUnknown(String cmd) {
    return 'Unknown command: $cmd';
  }

  @override
  String cmdUsageError(String usage) {
    return 'Usage: $usage';
  }

  @override
  String cmdUserNotFound(String user) {
    return 'User \"$user\" not found.';
  }

  @override
  String cmdSuccess(String cmd) {
    return 'Command $cmd succeeded.';
  }

  @override
  String cmdFailed(String error) {
    return 'Command failed: $error';
  }

  @override
  String get cmdDescBan => 'Permanently ban a user';

  @override
  String get cmdDescUnban => 'Unban a user';

  @override
  String get cmdDescTimeout => 'Temporarily time out a user';

  @override
  String get cmdDescUntimeout => 'Remove a user\'s timeout';

  @override
  String get cmdDescDelete => 'Delete a message by ID';

  @override
  String get cmdDescClear => 'Clear all messages in chat';

  @override
  String get cmdDescSlow => 'Enable slow mode (3–120s)';

  @override
  String get cmdDescSlowoff => 'Disable slow mode';

  @override
  String get cmdDescFollowers => 'Enable follower-only chat';

  @override
  String get cmdDescFollowersoff => 'Disable follower-only chat';

  @override
  String get cmdDescSubscribers => 'Enable subscriber-only chat';

  @override
  String get cmdDescSubscribersoff => 'Disable subscriber-only chat';

  @override
  String get cmdDescEmoteonly => 'Enable emote-only chat';

  @override
  String get cmdDescEmoteonlyoff => 'Disable emote-only chat';

  @override
  String get cmdDescUniquechat => 'Enable unique chat (R9K)';

  @override
  String get cmdDescUniquechatoff => 'Disable unique chat';

  @override
  String get cmdDescVip => 'Grant VIP status to a user';

  @override
  String get cmdDescUnvip => 'Revoke VIP status from a user';

  @override
  String get cmdDescMod => 'Grant moderator status';

  @override
  String get cmdDescUnmod => 'Revoke moderator status';

  @override
  String get cmdDescRaid => 'Start a raid to another channel';

  @override
  String get cmdDescUnraid => 'Cancel an active raid';

  @override
  String get cmdDescAnnounce => 'Send a highlighted announcement';

  @override
  String get cmdDescShoutout => 'Give a shoutout to a channel';

  @override
  String get cmdDescMarker => 'Create a stream marker';

  @override
  String get cmdDescMe => 'Send an italicized action message';

  @override
  String get cmdDescBlock => 'Block a Twitch user';

  @override
  String get cmdDescUnblock => 'Unblock a Twitch user';

  @override
  String get sectionFilters => 'Filters & Banwords';

  @override
  String get sectionFiltersDesc =>
      'Highlight, hide, mute mentions, ignore users, and censor banwords.';

  @override
  String get filtersRulesTitle => 'Filter Rules';

  @override
  String get filtersIgnoreListTitle => 'Ignore List';

  @override
  String get filtersBanwordsTitle => 'Banwords & Blocked Terms';

  @override
  String get filtersJsonTitle => 'Import / Export JSON';

  @override
  String get filtersPatternHint => 'Pattern (user, phrase, regex, badge)…';

  @override
  String get filtersChannelOptionalHint => '#channel (optional)';

  @override
  String get filtersIgnoreHint => 'Username to ignore…';

  @override
  String get filtersBanwordHint => 'Banned word or regex…';

  @override
  String get filtersGlobalScope => 'Global';

  @override
  String get addLabel => 'Add';

  @override
  String get filterTypeUser => 'User';

  @override
  String get filterTypePhrase => 'Phrase';

  @override
  String get filterTypeBadge => 'Badge';

  @override
  String get filterActionHide => 'Hide';

  @override
  String get filterActionHighlight => 'Highlight';

  @override
  String get filterActionSound => 'Sound';

  @override
  String get filterActionMuteMentions => 'Mute mentions';

  @override
  String get banwordReplaceStars => 'Replace with ***';

  @override
  String get banwordHideMessage => 'Hide message';

  @override
  String get filtersSyncBlockedTerms => 'Sync channel Blocked Terms (mods)';

  @override
  String get filtersSyncBlockedTermsDesc =>
      'Pull channel Blocked Terms from Twitch Helix into local banwords';

  @override
  String get filtersSyncNow => 'Sync active channel';

  @override
  String get filtersExportJson => 'Copy JSON';

  @override
  String get filtersImportJson => 'Import JSON';

  @override
  String get filtersImportAction => 'Import';

  @override
  String get filtersExportedClipboard => 'Filters JSON copied to clipboard.';

  @override
  String get filtersImportedSuccess => 'Filters imported successfully.';

  @override
  String get filtersImportError => 'Invalid JSON';

  @override
  String get filtersOpenTwitchChannelFirst =>
      'Open a Twitch channel tab first to sync Blocked Terms.';

  @override
  String get settingsSearchHint => 'Search settings…';

  @override
  String get sectionAbout => 'About';

  @override
  String get sectionAboutDesc =>
      'Application version, platform support, and credits.';

  @override
  String get emoteSizeLabel => 'Emote size';

  @override
  String get timestampFormatLabel => 'Timestamp format';

  @override
  String get timestampOff => 'Off';

  @override
  String get timestamp12h => '12h';

  @override
  String get showBadgesLabel => 'Show chat badges';

  @override
  String get showBadgesDesc =>
      'Display broadcaster, mod, VIP, subscriber, and 7TV badges';

  @override
  String get replyThreadsLabel => 'Show reply threads';

  @override
  String get replyThreadsDesc =>
      'Display the parent message context above replies';

  @override
  String get mentionSoundLabel => 'Mention sound';

  @override
  String get mentionSoundDesc =>
      'Play a subtle alert sound when someone mentions you';

  @override
  String get deletedMessagesLabel => 'Messages deleted by a moderator';

  @override
  String get clearedChatMessagesLabel =>
      'Banned or timed-out user messages (CLEARCHAT)';

  @override
  String get deletedStrikeThrough => 'Show dimmed with strikethrough';

  @override
  String get deletedHide => 'Hide';

  @override
  String get deletedShowNormally => 'Show normally';

  @override
  String get msgLabelDeleted => 'deleted';

  @override
  String get msgLabelBanned => 'banned';

  @override
  String msgLabelTimedOut(String duration) {
    return 'timed out $duration';
  }

  @override
  String get messageLimitLabel => 'Message history limit per tab';

  @override
  String get cmdDescChatters => 'Open the channel chatter list';

  @override
  String get hotkeyChatterList => 'Toggle chatter list';

  @override
  String get chattersTooltip => 'Chatter list (Ctrl+L)';

  @override
  String chattersTitle(String channel) {
    return 'Chatters - $channel';
  }

  @override
  String get chattersRefresh => 'Refresh';

  @override
  String get chattersSearchHint => 'Filter chatters…';

  @override
  String chattersUpdatedAt(String time) {
    return 'Updated $time';
  }

  @override
  String get chattersLoading => 'Loading chatters…';

  @override
  String get chattersEmpty => 'No chatters seen yet.';

  @override
  String get chattersNoMatches => 'No matching chatters.';

  @override
  String get chattersCopyName => 'Copy username';

  @override
  String get chattersMention => 'Mention in chat';

  @override
  String get chattersRoleBroadcaster => 'Broadcaster';

  @override
  String get chattersRoleStaff => 'Staff / Admins';

  @override
  String get chattersRoleModerators => 'Moderators';

  @override
  String get chattersRoleVips => 'VIPs';

  @override
  String get chattersRoleChatters => 'Chatters';

  @override
  String get chattersFallbackKick =>
      'Showing recent chatters from this session. Kick does not provide a full chatter list API.';

  @override
  String get chattersFallbackSignIn =>
      'Showing recent chatters from this session. Sign in to Twitch to load the full list if you moderate this channel.';

  @override
  String get chattersFallbackMissingScope =>
      'Re-login required for moderator:read:chatters scope. Showing recent chatters from this session.';

  @override
  String get chattersFallbackNotMod =>
      'Showing recent chatters from this session. Full Twitch chatter list is only available to the broadcaster and moderators.';

  @override
  String chattersFallbackError(String error) {
    return 'Could not load full chatter list ($error). Showing recent chatters.';
  }

  @override
  String get hotkeyPressKeys => 'Press keys…';

  @override
  String get hotkeyRecordHint =>
      'Click an action, then press a new key combination. Press Esc to cancel.';

  @override
  String hotkeyConflict(String shortcut, String action) {
    return '$shortcut is already bound to \"$action\".';
  }

  @override
  String get hotkeyRequiresModifier =>
      'Include Ctrl or Alt (or use a Function key) so typing in text fields isn\'t interrupted.';

  @override
  String hotkeyReservedShortcut(String shortcut) {
    return '$shortcut is reserved for text editing and cannot be reassigned.';
  }

  @override
  String get hotkeyResetAction => 'Reset shortcut';

  @override
  String get hotkeyResetAll => 'Reset all';

  @override
  String get hotkeyFixedShortcuts => 'Built-in shortcuts';

  @override
  String get closeEmotePickerOutside =>
      'Close emote picker when clicking outside';

  @override
  String get closeEmotePickerOutsideDesc =>
      'Automatically close the emote picker when you click anywhere outside it';

  @override
  String get smoothScrollingLabel => 'Smooth scrolling';

  @override
  String get smoothScrollingDesc =>
      'Interpolate mouse-wheel, keyboard, and auto-scroll motion. Touchpad scrolling and scrollbar dragging stay direct.';

  @override
  String get smoothScrollingOff => 'Off';

  @override
  String get smoothScrollingSmooth => 'Smooth';

  @override
  String get smoothScrollingVerySmooth => 'Very smooth';

  @override
  String get emoteHoverPreviewLabel => 'Emote preview on hover';

  @override
  String get emoteHoverPreviewDesc =>
      'Show a floating preview card when hovering emotes in chat and the emote picker';

  @override
  String get emotePreviewSizeLabel => 'Preview size';

  @override
  String get emotePreviewSizeSmall => 'Small';

  @override
  String get emotePreviewSizeMedium => 'Medium';

  @override
  String get emotePreviewSizeLarge => 'Large';

  @override
  String get emotePreviewDelayLabel => 'Preview delay';

  @override
  String get emotePreviewDelayInstant => 'Instant';

  @override
  String get emotePreviewDelayShort => 'Short';

  @override
  String get emotePreviewDelayNormal => 'Normal';

  @override
  String emoteTypeChannel(String provider) {
    return 'Channel $provider Emote';
  }

  @override
  String emoteTypeGlobal(String provider) {
    return 'Global $provider Emote';
  }

  @override
  String emoteTypePersonal(String provider) {
    return 'Personal $provider Emote';
  }

  @override
  String emoteTypeGeneric(String provider) {
    return '$provider Emote';
  }

  @override
  String emotePreviewBy(String author) {
    return 'By: $author';
  }

  @override
  String get deviceLoginTitle => 'Sign in with Twitch';

  @override
  String get deviceLoginStepHint =>
      'Enter the code, press Authorize, come back.';

  @override
  String get deviceLoginRequestingCode =>
      'Requesting sign-in code from Twitch…';

  @override
  String get deviceLoginCodeLabel => 'Your activation code';

  @override
  String get deviceLoginCopyCode => 'Copy code';

  @override
  String get deviceLoginCodeCopied => 'Code copied to clipboard';

  @override
  String get deviceLoginOpenActivate => 'Open twitch.tv/activate';

  @override
  String get deviceLoginWaiting => 'Waiting for authorization…';

  @override
  String deviceLoginExpiresIn(String time) {
    return 'Expires in $time';
  }

  @override
  String get deviceLoginTryAgain => 'Try again';

  @override
  String get deviceLoginCopyDetails => 'Copy details';

  @override
  String get deviceLoginDetailsCopied => 'Details copied';

  @override
  String get authErrNoInternet =>
      'Could not reach Twitch. Check your internet connection and try again.';

  @override
  String get authErrCodeExpired =>
      'The sign-in code expired before authorization completed.';

  @override
  String get authErrAccessDenied => 'Authorization was denied on Twitch.';

  @override
  String get authErrInvalidClientId =>
      'Twitch rejected the Client ID. Check that the Client ID is registered as a Public client.';

  @override
  String get authErrUnexpected => 'Twitch returned an unexpected response.';

  @override
  String get authErrRefreshFailed =>
      'Your Twitch session expired. Please sign in again.';

  @override
  String get authErrTransient =>
      'Twitch is temporarily unavailable. EchoChat will keep your session and retry automatically.';

  @override
  String get authReconnectingStatus => 'Reconnecting session…';

  @override
  String get authCopyDiagnosticLog => 'Copy diagnostic log';

  @override
  String get authDiagnosticLogCopied => 'Diagnostic log copied';

  @override
  String get animationsLabel => 'Animations';

  @override
  String get animationsFull => 'Full';

  @override
  String get animationsReduced => 'Reduced';

  @override
  String get animationsOff => 'Off';

  @override
  String get animationsDesc =>
      'Controls UI transitions and live chat setting animations. Respects the OS reduce-motion preference.';

  @override
  String get inactiveTabsLabel => 'Inactive tabs';

  @override
  String get inactiveTabsFull => 'Full';

  @override
  String get inactiveTabsAvatarOnly => 'Avatar only';

  @override
  String get inactiveTabsDesc =>
      'Show only the channel avatar on inactive tabs to fit more channels in the tab bar.';

  @override
  String get modCannotBanModOrBroadcaster =>
      'You can\'t ban or time out a moderator or the broadcaster';

  @override
  String get modLogFailedBadge => 'FAILED';

  @override
  String get accountAdd => 'Add account';

  @override
  String get accountSwitch => 'Switch';

  @override
  String get accountActive => 'Active';

  @override
  String get accountSwitching => 'Switching account…';

  @override
  String get accountSwitchTooltip => 'Switch or manage Twitch accounts';

  @override
  String get accountRememberPerChannelLabel =>
      'Remember which account each channel uses';

  @override
  String get accountRememberPerChannelDesc =>
      'Automatically switch to the account last used in a channel when selecting its tab.';

  @override
  String get deviceLoginCopyLink => 'Copy link';

  @override
  String get deviceLoginLinkCopied => 'Link copied';

  @override
  String get deviceLoginOtherAccountNote =>
      'Twitch signs in with the account currently logged in in your browser. To add another account, first log in to it on twitch.tv or open the activation link in a private window.';
}
