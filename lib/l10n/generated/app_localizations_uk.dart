// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Ukrainian (`uk`).
class AppLocalizationsUk extends AppLocalizations {
  AppLocalizationsUk([String locale = 'uk']) : super(locale);

  @override
  String get appTitle => 'EchoChat';

  @override
  String get welcomeTitle => 'Ласкаво просимо до EchoChat';

  @override
  String get welcomeSubtitle =>
      'Нативний десктопний чат для Twitch і Kick із 7TV, BTTV, FFZ та плавними 60fps емоутами.';

  @override
  String get joinChannelShortcut => 'Відкрити канал (Ctrl+T)';

  @override
  String get twitchLogin => 'Вхід у Twitch';

  @override
  String get benchmarkSpike => 'Тест 60fps';

  @override
  String get joinChannelTooltip => 'Відкрити канал (Ctrl+T)';

  @override
  String get benchmarkTooltip => 'Бенчмарк Phase 0 (5500 повід. @ 100/с)';

  @override
  String get settingsTooltip => 'Налаштування та акаунт';

  @override
  String get statusAnonymous => 'Анонім';

  @override
  String get statusConnecting => 'Підключення';

  @override
  String get statusReconnecting => 'Перепідключення';

  @override
  String get statusOffline => 'Офлайн';

  @override
  String get settingsTitle => 'Налаштування';

  @override
  String get sectionAccount => 'Акаунт';

  @override
  String get sectionAccountDesc =>
      'Підключіть Twitch, щоб писати в чат, модерувати та використовувати особисті емоути.';

  @override
  String get sectionAppearance => 'Вигляд';

  @override
  String get sectionAppearanceDesc =>
      'Налаштуйте тему, акцентний колір, мову та розмір шрифту чату.';

  @override
  String get sectionChat => 'Чат';

  @override
  String get sectionChatDesc =>
      'Оформлення повідомлень, час надсилання та пауза при наведенні.';

  @override
  String get sectionModeration => 'Модерація';

  @override
  String get sectionModerationDesc =>
      'Налаштуйте швидкі кнопки модерації поруч із повідомленнями.';

  @override
  String get twitchCardTitle => 'Увійти в Twitch';

  @override
  String get twitchCardDesc =>
      'Читання чату працює без входу; увійдіть, щоб писати й модерувати.';

  @override
  String get signInWithTwitch => 'Увійти через Twitch';

  @override
  String get signingIn => 'Виконується вхід…';

  @override
  String get connected => 'Підключено';

  @override
  String get signOut => 'Вийти';

  @override
  String get advanced => 'Додатково (зазвичай не потрібно)';

  @override
  String get cancel => 'Скасувати';

  @override
  String get waitingForBrowserLogin =>
      'Очікування входу у браузері (http://localhost:3000)…';

  @override
  String signedInAs(String login) {
    return 'Ви увійшли як $login';
  }

  @override
  String get loginCancelled => 'Вхід скасовано.';

  @override
  String get themeLabel => 'Тема';

  @override
  String get themeSystem => 'Системна';

  @override
  String get themeDark => 'Темна';

  @override
  String get themeOled => 'OLED';

  @override
  String get themeLight => 'Світла';

  @override
  String get accentLabel => 'Акцентний колір';

  @override
  String get accentSystem => 'Системний акцент';

  @override
  String get languageLabel => 'Мова';

  @override
  String get languageSystem => 'Системна';

  @override
  String get fontSizeLabel => 'Розмір шрифту';

  @override
  String get showTimestamps => 'Показувати час';

  @override
  String get showTimestampsDesc =>
      'Відображати ГГ:ХХ перед кожним повідомленням';

  @override
  String get alternatingRows => 'Чергування фону рядків';

  @override
  String get alternatingRowsDesc =>
      'Легке виділення кожного другого рядка чату';

  @override
  String get pauseOnHover => 'Пауза при наведенні';

  @override
  String get pauseOnHoverDesc => 'Призупиняти прокрутку, поки курсор над чатом';

  @override
  String get chatPauseModeLabel => 'Режим паузи чату';

  @override
  String get chatPauseModeOnHover => 'При наведенні';

  @override
  String get chatPauseModeOnlyWhenScrolledUp => 'Лише при прокрутці вгору';

  @override
  String get chatPauseModeDesc =>
      'Виберіть, чи ставити чат на паузу при наведенні, чи лише при прокрутці вгору';

  @override
  String get showModButtons => 'Кнопки модерації у рядках';

  @override
  String get showModButtonsDesc =>
      'Швидке видалення, таймаут і бан поруч із повідомленням';

  @override
  String get send => 'Надіслати';

  @override
  String get signIn => 'Увійти';

  @override
  String get emotePickerTooltip => 'Вибір емоутів';

  @override
  String get kickReadOnlyHint => 'Чат Kick (лише читання)';

  @override
  String sendMessageHint(String channel) {
    return 'Написати в #$channel… (Tab — емоути/@ніки)';
  }

  @override
  String readOnlySignInHint(String channel) {
    return 'Лише читання — увійдіть у Twitch, щоб писати в #$channel';
  }

  @override
  String get tabToComplete => 'Tab для вставки';

  @override
  String replyingTo(String user, String body) {
    return 'Відповідь @$user: $body';
  }

  @override
  String get waitingForMessages => 'Очікування повідомлень…';

  @override
  String newMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count нових повідомлень',
      many: '$count нових повідомлень',
      few: '$count нові повідомлення',
      one: '$count нове повідомлення',
    );
    return '$_temp0';
  }

  @override
  String get scrollToBottom => 'До останніх повідомлень';

  @override
  String get chatPausedOnHover => 'Чат на паузі (наведення)';

  @override
  String get joinChannelTitle => 'Відкрити канал';

  @override
  String get twitchChannelLabel => 'Логін каналу Twitch';

  @override
  String get kickChannelLabel => 'Назва каналу Kick';

  @override
  String get channelExampleHint => 'напр. forsen, xqc, caedrel, sodapoppin';

  @override
  String get join => 'Відкрити';

  @override
  String get searchEmotesHint => 'Пошук емоутів…';

  @override
  String get pickerFav => '★ Обр.';

  @override
  String get pickerChannel => 'Канал';

  @override
  String get pickerPersonal => 'Особисті';

  @override
  String get noFavEmotes => 'ПКМ по емоуту, щоб додати до обраного';

  @override
  String get noMatchingEmotes => 'Емоутів не знайдено';

  @override
  String get pickerFooterHint => 'ЛКМ — вставити • ПКМ — в обране';

  @override
  String get signInToModerate => 'Увійдіть у Twitch для модерації.';

  @override
  String get waitingRoomId => 'Очікування ID кімнати каналу…';

  @override
  String get missingTargetUserId => 'Відсутній ID користувача.';

  @override
  String channelHistory(int count) {
    return 'Історія в каналі ($count)';
  }

  @override
  String get noMessagesInSession => 'У цій сесії повідомлень поки немає.';

  @override
  String get optionalModReason => 'Причина модерації (необов\'язково)…';

  @override
  String timeoutLabel(String duration) {
    return 'Таймаут: $duration';
  }

  @override
  String timeoutAction(String duration) {
    return 'Таймаут $duration';
  }

  @override
  String get firstTimeChatter => 'Перше повідомлення в чаті';

  @override
  String get liveBadge => 'НАЖИВО';

  @override
  String get offlineBadge => 'ОФЛАЙН';

  @override
  String get channelPointsTooltip => 'Баланс балів каналу';

  @override
  String get claimBonusTooltip => 'Забрати бонус балів каналу';

  @override
  String get bonusClaimed => 'Бонус отримано!';

  @override
  String get openStreamTooltip => 'Відкрити стрім у браузері';

  @override
  String pinnedByLabel(String user) {
    return 'Закріпив $user';
  }

  @override
  String get collapsePinnedTooltip => 'Згорнути закріплене повідомлення';

  @override
  String get expandPinnedTooltip => 'Розгорнути закріплене повідомлення';

  @override
  String get dismissPinnedTooltip => 'Приховати закріплене повідомлення';

  @override
  String get quickSwitcherTooltip => 'Перемкнути канал (Ctrl+K)';

  @override
  String get quickSwitcherHint =>
      'Перейти до відкритого каналу або приєднатись…';

  @override
  String get quickSwitcherEmpty => 'Немає відкритих каналів';

  @override
  String quickSwitcherJoinChannel(String channel) {
    return 'Приєднатися до #$channel';
  }

  @override
  String get searchChatHint => 'Пошук повідомлень або користувачів…';

  @override
  String get searchNoMatches => 'Збігів немає';

  @override
  String get searchPrevTooltip => 'Попередній збіг (Shift+Enter)';

  @override
  String get searchNextTooltip => 'Наступний збіг (Enter)';

  @override
  String get closeSearchTooltip => 'Закрити пошук (Esc)';

  @override
  String get sectionHotkeys => 'Гарячі клавіші';

  @override
  String get sectionHotkeysDesc => 'Комбінації клавіш для швидкої навігації.';

  @override
  String get hotkeyCatTabs => 'Вкладки';

  @override
  String get hotkeyCatNavigation => 'Навігація';

  @override
  String get hotkeyCatChat => 'Чат';

  @override
  String get hotkeyNewChannel => 'Приєднатися до нового каналу';

  @override
  String get hotkeyCloseTab => 'Закрити поточну вкладку';

  @override
  String get hotkeyNextTab => 'Наступна вкладка';

  @override
  String get hotkeyPrevTab => 'Попередня вкладка';

  @override
  String get hotkeyJumpTab => 'Перейти на вкладку 1–8 (9 = остання)';

  @override
  String get hotkeyQuickSwitcher => 'Швидкий перемикач каналів';

  @override
  String get hotkeySearchChat => 'Пошук у поточному чаті';

  @override
  String get hotkeyEmotePicker => 'Відкрити/закрити вибір емоутів';

  @override
  String get hotkeyRecallHistory => 'Історія надісланих повідомлень';

  @override
  String get hotkeyOpenSettings => 'Відкрити налаштування';

  @override
  String get hotkeyClosePopups => 'Закрити вікна, пошук або відповідь';

  @override
  String autoModQueueHeader(int count) {
    return 'Черга AutoMod ($count)';
  }

  @override
  String get autoModApprove => 'Схвалити';

  @override
  String get autoModDeny => 'Відхилити';

  @override
  String get modLogTitle => 'Журнал модерації';

  @override
  String get modLogTooltip => 'Журнал дій модерації';

  @override
  String get modLogEmpty => 'У цій сесії дій модерації не було.';

  @override
  String get clearAll => 'Очистити';

  @override
  String get undoAction => 'Скасувати';

  @override
  String get undoneBadge => 'Скасовано';

  @override
  String reloginRequiredScopes(String scopes) {
    return 'Потрібен повторний вхід — бракує дозволів Twitch: $scopes';
  }

  @override
  String get reloginAction => 'Переувійти';

  @override
  String get shiftLongerTimeoutHint => 'Shift+клік = довший таймаут';

  @override
  String get unbanTooltip => 'Розбанити / зняти таймаут';

  @override
  String get unbanLabel => 'Розбан';

  @override
  String get replyTooltip => 'Відповісти';

  @override
  String get copyMessageTooltip => 'Копіювати повідомлення';

  @override
  String get copyLabel => 'Копіювати';

  @override
  String get copiedToClipboard => 'Скопійовано в буфер';

  @override
  String get cmdTwitchOnly =>
      'Слеш-команди підтримуються лише на каналах Twitch.';

  @override
  String get cmdSignInRequired =>
      'Увійдіть у Twitch, щоб використовувати команди.';

  @override
  String cmdUnknown(String cmd) {
    return 'Невідома команда: $cmd';
  }

  @override
  String cmdUsageError(String usage) {
    return 'Використання: $usage';
  }

  @override
  String cmdUserNotFound(String user) {
    return 'Користувача «$user» не знайдено.';
  }

  @override
  String cmdSuccess(String cmd) {
    return 'Команду $cmd виконано.';
  }

  @override
  String cmdFailed(String error) {
    return 'Помилка команди: $error';
  }

  @override
  String get cmdDescBan => 'Забанити користувача назавжди';

  @override
  String get cmdDescUnban => 'Розбанити користувача';

  @override
  String get cmdDescTimeout => 'Видати тимчасовий таймаут';

  @override
  String get cmdDescUntimeout => 'Зняти таймаут з користувача';

  @override
  String get cmdDescDelete => 'Видалити повідомлення за ID';

  @override
  String get cmdDescClear => 'Очистити весь чат';

  @override
  String get cmdDescSlow => 'Увімкнути повільний режим (3–120с)';

  @override
  String get cmdDescSlowoff => 'Вимкнути повільний режим';

  @override
  String get cmdDescFollowers => 'Режим лише для фоловерів';

  @override
  String get cmdDescFollowersoff => 'Вимкнути режим фоловерів';

  @override
  String get cmdDescSubscribers => 'Режим лише для підписників';

  @override
  String get cmdDescSubscribersoff => 'Вимкнути режим підписників';

  @override
  String get cmdDescEmoteonly => 'Режим лише емоутів';

  @override
  String get cmdDescEmoteonlyoff => 'Вимкнути режим емоутів';

  @override
  String get cmdDescUniquechat => 'Режим унікальних повідомлень';

  @override
  String get cmdDescUniquechatoff => 'Вимкнути режим унікальних повідомлень';

  @override
  String get cmdDescVip => 'Надати статус VIP';

  @override
  String get cmdDescUnvip => 'Зняти статус VIP';

  @override
  String get cmdDescMod => 'Призначити модератором';

  @override
  String get cmdDescUnmod => 'Зняти модератора';

  @override
  String get cmdDescRaid => 'Почати рейд на канал';

  @override
  String get cmdDescUnraid => 'Скасувати активний рейд';

  @override
  String get cmdDescAnnounce => 'Надіслати оголошення у чат';

  @override
  String get cmdDescShoutout => 'Зробити шаутаут каналу';

  @override
  String get cmdDescMarker => 'Створити маркер трансляції';

  @override
  String get cmdDescMe => 'Надіслати повідомлення-дію курсивом';

  @override
  String get cmdDescBlock => 'Заблокувати користувача Twitch';

  @override
  String get cmdDescUnblock => 'Розблокувати користувача Twitch';

  @override
  String get sectionFilters => 'Фільтри та банворди';

  @override
  String get sectionFiltersDesc =>
      'Підсвічування, приховування, ігнор-лист та цензура заборонених слів.';

  @override
  String get filtersRulesTitle => 'Правила фільтрів';

  @override
  String get filtersIgnoreListTitle => 'Ігнор-лист';

  @override
  String get filtersBanwordsTitle => 'Банворди та Blocked Terms';

  @override
  String get filtersJsonTitle => 'Імпорт / Експорт JSON';

  @override
  String get filtersPatternHint => 'Шаблон (нік, фраза, regex, значок)…';

  @override
  String get filtersChannelOptionalHint => '#канал (необов\'язково)';

  @override
  String get filtersIgnoreHint => 'Ім\'я користувача для ігнору…';

  @override
  String get filtersBanwordHint => 'Заборонене слово або regex…';

  @override
  String get filtersGlobalScope => 'Глобально';

  @override
  String get addLabel => 'Додати';

  @override
  String get filterTypeUser => 'Користувач';

  @override
  String get filterTypePhrase => 'Фраза';

  @override
  String get filterTypeBadge => 'Значок';

  @override
  String get filterActionHide => 'Приховати';

  @override
  String get filterActionHighlight => 'Підсвітити';

  @override
  String get filterActionSound => 'Звук';

  @override
  String get filterActionMuteMentions => 'Без згадок';

  @override
  String get banwordReplaceStars => 'Замінити на ***';

  @override
  String get banwordHideMessage => 'Приховати повідомлення';

  @override
  String get filtersSyncBlockedTerms =>
      'Синхронізація Blocked Terms (модераторам)';

  @override
  String get filtersSyncBlockedTermsDesc =>
      'Завантажити Blocked Terms каналу з Twitch Helix у локальні банворди';

  @override
  String get filtersSyncNow => 'Синхронізувати активний канал';

  @override
  String get filtersExportJson => 'Копіювати JSON';

  @override
  String get filtersImportJson => 'Імпорт JSON';

  @override
  String get filtersImportAction => 'Імпортувати';

  @override
  String get filtersExportedClipboard => 'JSON фільтрів скопійовано в буфер.';

  @override
  String get filtersImportedSuccess => 'Фільтри успішно імпортовано.';

  @override
  String get filtersImportError => 'Невірний JSON';

  @override
  String get filtersOpenTwitchChannelFirst =>
      'Спочатку відкрийте вкладку каналу Twitch.';

  @override
  String get settingsSearchHint => 'Пошук налаштувань…';

  @override
  String get sectionAbout => 'Про програму';

  @override
  String get sectionAboutDesc =>
      'Версія застосунку та інформація про платформу.';

  @override
  String get emoteSizeLabel => 'Розмір емоутів';

  @override
  String get timestampFormatLabel => 'Формат часу';

  @override
  String get timestampOff => 'Вимк';

  @override
  String get timestamp12h => '12г';

  @override
  String get showBadgesLabel => 'Показувати значки';

  @override
  String get showBadgesDesc =>
      'Відображати значки стримера, модератора, VIP, підписки та 7TV';

  @override
  String get replyThreadsLabel => 'Показувати гілки відповідей';

  @override
  String get replyThreadsDesc =>
      'Відображати контекст початкового повідомлення над відповідями';

  @override
  String get mentionSoundLabel => 'Звук згадок';

  @override
  String get mentionSoundDesc =>
      'Відтворювати системний звук, коли вас згадують у чаті';

  @override
  String get deletedMessagesLabel => 'Повідомлення, видалені модератором';

  @override
  String get clearedChatMessagesLabel =>
      'Повідомлення забанених і з таймаутом (CLEARCHAT)';

  @override
  String get deletedStrikeThrough => 'Показати тьмяно із закресленням';

  @override
  String get deletedHide => 'Приховати';

  @override
  String get deletedShowNormally => 'Показати звичайно';

  @override
  String get msgLabelDeleted => 'видалено';

  @override
  String get msgLabelBanned => 'бан';

  @override
  String msgLabelTimedOut(String duration) {
    return 'таймаут $duration';
  }

  @override
  String get messageLimitLabel => 'Ліміт повідомлень на вкладку';

  @override
  String get cmdDescChatters => 'Відкрити список глядачів каналу';

  @override
  String get hotkeyChatterList => 'Показати/сховати список глядачів';

  @override
  String get chattersTooltip => 'Список глядачів (Ctrl+L)';

  @override
  String chattersTitle(String channel) {
    return 'Глядачі - $channel';
  }

  @override
  String get chattersRefresh => 'Оновити';

  @override
  String get chattersSearchHint => 'Фільтр глядачів…';

  @override
  String chattersUpdatedAt(String time) {
    return 'Оновлено $time';
  }

  @override
  String get chattersLoading => 'Завантаження списку…';

  @override
  String get chattersEmpty => 'Поки що немає активних глядачів.';

  @override
  String get chattersNoMatches => 'Збігів не знайдено.';

  @override
  String get chattersCopyName => 'Копіювати нік';

  @override
  String get chattersMention => 'Згадати в чаті';

  @override
  String get chattersRoleBroadcaster => 'Стример';

  @override
  String get chattersRoleStaff => 'Персонал / Адміни';

  @override
  String get chattersRoleModerators => 'Модератори';

  @override
  String get chattersRoleVips => 'VIP';

  @override
  String get chattersRoleChatters => 'Глядачі';

  @override
  String get chattersFallbackKick =>
      'Показано недавніх глядачів за цю сесію. Kick не надає API повного списку глядачів.';

  @override
  String get chattersFallbackSignIn =>
      'Показано недавніх глядачів за цю сесію. Увійдіть у Twitch, щоб завантажити повний список, якщо ви модератор каналу.';

  @override
  String get chattersFallbackMissingScope =>
      'Потрібен повторний вхід для дозволу moderator:read:chatters. Показано недавніх глядачів за сесію.';

  @override
  String get chattersFallbackNotMod =>
      'Показано недавніх глядачів за цю сесію. Повний список Twitch доступний лише стримеру та модераторам.';

  @override
  String chattersFallbackError(String error) {
    return 'Не вдалося завантажити повний список ($error). Показано недавніх глядачів.';
  }

  @override
  String get hotkeyPressKeys => 'Натисніть клавіші…';

  @override
  String get hotkeyRecordHint =>
      'Натисніть на дію, потім введіть нове поєднання клавіш. Esc — скасувати.';

  @override
  String hotkeyConflict(String shortcut, String action) {
    return '$shortcut вже призначено для «$action».';
  }

  @override
  String get hotkeyRequiresModifier =>
      'Використовуйте Ctrl або Alt (або функціональну клавішу), щоб не заважати введенню тексту.';

  @override
  String hotkeyReservedShortcut(String shortcut) {
    return '$shortcut зарезервовано для редагування тексту і не може бути перепризначено.';
  }

  @override
  String get hotkeyResetAction => 'Скинути поєднання';

  @override
  String get hotkeyResetAll => 'Скинути всі';

  @override
  String get hotkeyFixedShortcuts => 'Вбудовані поєднання';

  @override
  String get closeEmotePickerOutside =>
      'Закривати вибір емоутів при кліку зовні';

  @override
  String get closeEmotePickerOutsideDesc =>
      'Автоматично закривати вікно емоутів при кліку будь-де за його межами';

  @override
  String get smoothScrollingLabel => 'Плавна прокрутка';

  @override
  String get smoothScrollingDesc =>
      'Згладжує прокрутку колесом миші, клавішами та автопрокрутку. Тачпад і перетягування повзунка залишаються прямими.';

  @override
  String get smoothScrollingOff => 'Вимк';

  @override
  String get smoothScrollingSmooth => 'Плавна';

  @override
  String get smoothScrollingVerySmooth => 'Дуже плавна';

  @override
  String get emoteHoverPreviewLabel =>
      'Попередній перегляд емоутів при наведенні';

  @override
  String get emoteHoverPreviewDesc =>
      'Показувати спливаючу картку при наведенні на емоути в чаті та вікні вибору';

  @override
  String get emotePreviewSizeLabel => 'Розмір перегляду';

  @override
  String get emotePreviewSizeSmall => 'Малий';

  @override
  String get emotePreviewSizeMedium => 'Середній';

  @override
  String get emotePreviewSizeLarge => 'Великий';

  @override
  String get emotePreviewDelayLabel => 'Затримка перегляду';

  @override
  String get emotePreviewDelayInstant => 'Миттєво';

  @override
  String get emotePreviewDelayShort => 'Коротка';

  @override
  String get emotePreviewDelayNormal => 'Звичайна';

  @override
  String emoteTypeChannel(String provider) {
    return 'Емоут каналу $provider';
  }

  @override
  String emoteTypeGlobal(String provider) {
    return 'Глобальний емоут $provider';
  }

  @override
  String emoteTypePersonal(String provider) {
    return 'Особистий емоут $provider';
  }

  @override
  String emoteTypeGeneric(String provider) {
    return 'Емоут $provider';
  }

  @override
  String emotePreviewBy(String author) {
    return 'Автор: $author';
  }

  @override
  String get deviceLoginTitle => 'Вхід через Twitch';

  @override
  String get deviceLoginStepHint =>
      'Введіть код, натисніть «Авторизувати» та поверніться сюди.';

  @override
  String get deviceLoginRequestingCode => 'Запитуємо код входу у Twitch…';

  @override
  String get deviceLoginCodeLabel => 'Ваш код активації';

  @override
  String get deviceLoginCopyCode => 'Скопіювати код';

  @override
  String get deviceLoginCodeCopied => 'Код скопійовано в буфер обміну';

  @override
  String get deviceLoginOpenActivate => 'Відкрити twitch.tv/activate';

  @override
  String get deviceLoginWaiting => 'Очікування підтвердження…';

  @override
  String deviceLoginExpiresIn(String time) {
    return 'Закінчується через $time';
  }

  @override
  String get deviceLoginTryAgain => 'Спробувати ще раз';

  @override
  String get deviceLoginCopyDetails => 'Скопіювати деталі';

  @override
  String get deviceLoginDetailsCopied => 'Деталі скопійовано';

  @override
  String get authErrNoInternet =>
      'Не вдалося зв\'язатися з Twitch. Перевірте підключення до інтернету та спробуйте ще раз.';

  @override
  String get authErrCodeExpired =>
      'Термін дії коду закінчився до завершення авторизації.';

  @override
  String get authErrAccessDenied => 'Доступ було відхилено на стороні Twitch.';

  @override
  String get authErrInvalidClientId =>
      'Twitch відхилив Client ID. Переконайтеся, що він зареєстрований як Public-клієнт.';

  @override
  String get authErrUnexpected => 'Twitch повернув неочікувану відповідь.';

  @override
  String get authErrRefreshFailed =>
      'Сесія Twitch закінчилася. Увійдіть знову.';

  @override
  String get authErrTransient =>
      'Twitch тимчасово недоступний. EchoChat збереже сесію та повторить спробу автоматично.';

  @override
  String get authReconnectingStatus => 'Перепідключення сесії…';

  @override
  String get authCopyDiagnosticLog => 'Скопіювати лог діагностики';

  @override
  String get authDiagnosticLogCopied => 'Лог діагностики скопійовано';

  @override
  String get animationsLabel => 'Анімації';

  @override
  String get animationsFull => 'Повні';

  @override
  String get animationsReduced => 'Зменшені';

  @override
  String get animationsOff => 'Вимк';

  @override
  String get animationsDesc =>
      'Керує переходами інтерфейсу та анімаціями налаштувань у чаті. Враховує системне налаштування зменшення руху.';

  @override
  String get inactiveTabsLabel => 'Неактивні вкладки';

  @override
  String get inactiveTabsFull => 'Повні';

  @override
  String get inactiveTabsAvatarOnly => 'Лише аватар';

  @override
  String get inactiveTabsDesc =>
      'Показувати на неактивних вкладках лише аватар каналу, щоб на панелі вміщувалося більше каналів.';

  @override
  String get modCannotBanModOrBroadcaster =>
      'Не можна заблокувати або видати таймаут модератору чи стрімеру';

  @override
  String get modLogFailedBadge => 'ПОМИЛКА';

  @override
  String get accountAdd => 'Додати акаунт';

  @override
  String get accountSwitch => 'Перемкнути';

  @override
  String get accountActive => 'Активний';

  @override
  String get accountSwitching => 'Перемикання акаунта…';

  @override
  String get accountSwitchTooltip =>
      'Перемикання та керування акаунтами Twitch';

  @override
  String get accountRememberPerChannelLabel =>
      'Запам\'ятовувати акаунт для кожного каналу';

  @override
  String get accountRememberPerChannelDesc =>
      'Автоматично перемикатися на акаунт, використаний на каналі, при виборі його вкладки.';

  @override
  String get deviceLoginCopyLink => 'Копіювати посилання';

  @override
  String get deviceLoginLinkCopied => 'Посилання скопійовано';

  @override
  String get deviceLoginOtherAccountNote =>
      'Twitch входить під акаунтом, який зараз авторизовано у вашому браузері. Щоб додати інший акаунт, спочатку увійдіть у нього на twitch.tv або відкрийте посилання активації у приватному вікні.';
}
