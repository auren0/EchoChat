// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'EchoChat';

  @override
  String get welcomeTitle => 'Добро пожаловать в EchoChat';

  @override
  String get welcomeSubtitle =>
      'Нативный десктопный чат для Twitch и Kick с 7TV, BTTV, FFZ и плавными 60fps эмоутами.';

  @override
  String get joinChannelShortcut => 'Открыть канал (Ctrl+T)';

  @override
  String get twitchLogin => 'Вход в Twitch';

  @override
  String get benchmarkSpike => 'Тест 60fps';

  @override
  String get joinChannelTooltip => 'Открыть канал (Ctrl+T)';

  @override
  String get benchmarkTooltip => 'Бенчмарк Phase 0 (5500 сообщ. @ 100/с)';

  @override
  String get settingsTooltip => 'Настройки и аккаунт';

  @override
  String get statusAnonymous => 'Аноним';

  @override
  String get statusConnecting => 'Подключение';

  @override
  String get statusReconnecting => 'Переподключение';

  @override
  String get statusOffline => 'Офлайн';

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get sectionAccount => 'Аккаунт';

  @override
  String get sectionAccountDesc =>
      'Подключите Twitch, чтобы писать в чат, модерировать и видеть личные эмоуты.';

  @override
  String get sectionAppearance => 'Внешний вид';

  @override
  String get sectionAppearanceDesc =>
      'Настройте тему, акцентный цвет, язык и размер шрифта чата.';

  @override
  String get sectionChat => 'Чат';

  @override
  String get sectionChatDesc =>
      'Оформление сообщений, время отправки и пауза при наведении.';

  @override
  String get sectionModeration => 'Модерация';

  @override
  String get sectionModerationDesc =>
      'Настройте быстрые кнопки модерации рядом с каждым сообщением.';

  @override
  String get twitchCardTitle => 'Войти в Twitch';

  @override
  String get twitchCardDesc =>
      'Чтение чата работает без входа; войдите, чтобы писать и модерировать.';

  @override
  String get signInWithTwitch => 'Войти через Twitch';

  @override
  String get signingIn => 'Выполняется вход…';

  @override
  String get connected => 'Подключено';

  @override
  String get signOut => 'Выйти';

  @override
  String get advanced => 'Дополнительно (обычно не требуется)';

  @override
  String get cancel => 'Отмена';

  @override
  String get waitingForBrowserLogin =>
      'Ожидание входа в браузере (http://localhost:3000)…';

  @override
  String signedInAs(String login) {
    return 'Вы вошли как $login';
  }

  @override
  String get loginCancelled => 'Вход отменён.';

  @override
  String get themeLabel => 'Тема';

  @override
  String get themeSystem => 'Системная';

  @override
  String get themeDark => 'Тёмная';

  @override
  String get themeOled => 'OLED';

  @override
  String get themeLight => 'Светлая';

  @override
  String get accentLabel => 'Акцентный цвет';

  @override
  String get accentSystem => 'Системный акцент';

  @override
  String get languageLabel => 'Язык';

  @override
  String get languageSystem => 'Системный';

  @override
  String get fontSizeLabel => 'Размер шрифта';

  @override
  String get showTimestamps => 'Показывать время';

  @override
  String get showTimestampsDesc => 'Отображать ЧЧ:ММ перед каждым сообщением';

  @override
  String get alternatingRows => 'Чередование фона строк';

  @override
  String get alternatingRowsDesc =>
      'Лёгкое выделение каждой второй строки чата';

  @override
  String get pauseOnHover => 'Пауза при наведении';

  @override
  String get pauseOnHoverDesc =>
      'Приостанавливать прокрутку, пока курсор над чатом';

  @override
  String get chatPauseModeLabel => 'Режим паузы чата';

  @override
  String get chatPauseModeOnHover => 'При наведении';

  @override
  String get chatPauseModeOnlyWhenScrolledUp => 'Только при прокрутке вверх';

  @override
  String get chatPauseModeDesc =>
      'Выберите, ставить ли чат на паузу при наведении или только при прокрутке вверх';

  @override
  String get showModButtons => 'Кнопки модерации в строках';

  @override
  String get showModButtonsDesc =>
      'Быстрое удаление, таймаут и бан рядом с сообщением';

  @override
  String get send => 'Отправить';

  @override
  String get signIn => 'Войти';

  @override
  String get emotePickerTooltip => 'Выбор эмоутов';

  @override
  String get kickReadOnlyHint => 'Чат Kick (только чтение)';

  @override
  String sendMessageHint(String channel) {
    return 'Написать в #$channel… (Tab — эмоуты/@ники)';
  }

  @override
  String readOnlySignInHint(String channel) {
    return 'Только чтение — войдите в Twitch, чтобы писать в #$channel';
  }

  @override
  String get tabToComplete => 'Tab для вставки';

  @override
  String replyingTo(String user, String body) {
    return 'Ответ @$user: $body';
  }

  @override
  String get waitingForMessages => 'Ожидание сообщений…';

  @override
  String newMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count новых сообщений',
      many: '$count новых сообщений',
      few: '$count новых сообщения',
      one: '$count новое сообщение',
    );
    return '$_temp0';
  }

  @override
  String get scrollToBottom => 'К последним сообщениям';

  @override
  String get chatPausedOnHover => 'Чат на паузе (наведение)';

  @override
  String get joinChannelTitle => 'Открыть канал';

  @override
  String get twitchChannelLabel => 'Логин канала Twitch';

  @override
  String get kickChannelLabel => 'Имя канала Kick';

  @override
  String get channelExampleHint => 'напр. forsen, xqc, caedrel, sodapoppin';

  @override
  String get join => 'Открыть';

  @override
  String get searchEmotesHint => 'Поиск эмоутов…';

  @override
  String get pickerFav => '★ Избр.';

  @override
  String get pickerChannel => 'Канал';

  @override
  String get pickerPersonal => 'Личные';

  @override
  String get noFavEmotes => 'ПКМ по эмоуту, чтобы добавить в избранное';

  @override
  String get noMatchingEmotes => 'Эмоуты не найдены';

  @override
  String get pickerFooterHint => 'ЛКМ — вставить • ПКМ — в избранное';

  @override
  String get signInToModerate => 'Войдите в Twitch для модерации.';

  @override
  String get waitingRoomId => 'Ожидание ID комнаты канала…';

  @override
  String get missingTargetUserId => 'Отсутствует ID пользователя.';

  @override
  String channelHistory(int count) {
    return 'История в канале ($count)';
  }

  @override
  String get noMessagesInSession => 'В этой сессии сообщений пока нет.';

  @override
  String get optionalModReason => 'Причина модерации (необязательно)…';

  @override
  String timeoutLabel(String duration) {
    return 'Таймаут: $duration';
  }

  @override
  String timeoutAction(String duration) {
    return 'Таймаут $duration';
  }

  @override
  String get firstTimeChatter => 'Первое сообщение в чате';

  @override
  String get liveBadge => 'В ЭФИРЕ';

  @override
  String get offlineBadge => 'ОФЛАЙН';

  @override
  String get channelPointsTooltip => 'Баланс баллов канала';

  @override
  String get claimBonusTooltip => 'Забрать бонус баллов канала';

  @override
  String get bonusClaimed => 'Бонус получен!';

  @override
  String get openStreamTooltip => 'Открыть стрим в браузере';

  @override
  String pinnedByLabel(String user) {
    return 'Закрепил $user';
  }

  @override
  String get collapsePinnedTooltip => 'Свернуть закреплённое сообщение';

  @override
  String get expandPinnedTooltip => 'Развернуть закреплённое сообщение';

  @override
  String get dismissPinnedTooltip => 'Скрыть закреплённое сообщение';

  @override
  String get quickSwitcherTooltip => 'Переключить канал (Ctrl+K)';

  @override
  String get quickSwitcherHint =>
      'Перейти на открытый канал или открыть новый…';

  @override
  String get quickSwitcherEmpty => 'Нет открытых каналов';

  @override
  String quickSwitcherJoinChannel(String channel) {
    return 'Открыть #$channel';
  }

  @override
  String get searchChatHint => 'Поиск сообщений или пользователей…';

  @override
  String get searchNoMatches => 'Нет совпадений';

  @override
  String get searchPrevTooltip => 'Предыдущее совпадение (Shift+Enter)';

  @override
  String get searchNextTooltip => 'Следующее совпадение (Enter)';

  @override
  String get closeSearchTooltip => 'Закрыть поиск (Esc)';

  @override
  String get sectionHotkeys => 'Горячие клавиши';

  @override
  String get sectionHotkeysDesc => 'Сочетания клавиш для быстрой навигации.';

  @override
  String get hotkeyCatTabs => 'Вкладки';

  @override
  String get hotkeyCatNavigation => 'Навигация';

  @override
  String get hotkeyCatChat => 'Чат';

  @override
  String get hotkeyNewChannel => 'Открыть новый канал';

  @override
  String get hotkeyCloseTab => 'Закрыть текущую вкладку';

  @override
  String get hotkeyNextTab => 'Следующая вкладка';

  @override
  String get hotkeyPrevTab => 'Предыдущая вкладка';

  @override
  String get hotkeyJumpTab => 'Перейти на вкладку 1–8 (9 = последняя)';

  @override
  String get hotkeyQuickSwitcher => 'Быстрый переключатель каналов';

  @override
  String get hotkeySearchChat => 'Поиск в текущем чате';

  @override
  String get hotkeyEmotePicker => 'Открыть/закрыть выбор эмоутов';

  @override
  String get hotkeyRecallHistory => 'История отправленных сообщений';

  @override
  String get hotkeyOpenSettings => 'Открыть настройки';

  @override
  String get hotkeyClosePopups => 'Закрыть окна, поиск или ответ';

  @override
  String autoModQueueHeader(int count) {
    return 'Очередь AutoMod ($count)';
  }

  @override
  String get autoModApprove => 'Одобрить';

  @override
  String get autoModDeny => 'Отклонить';

  @override
  String get modLogTitle => 'Журнал модерации';

  @override
  String get modLogTooltip => 'Журнал действий модерации';

  @override
  String get modLogEmpty => 'В этой сессии действий модерации не было.';

  @override
  String get clearAll => 'Очистить';

  @override
  String get undoAction => 'Отменить';

  @override
  String get undoneBadge => 'Отменено';

  @override
  String reloginRequiredScopes(String scopes) {
    return 'Требуется повторный вход — нет разрешений Twitch: $scopes';
  }

  @override
  String get reloginAction => 'Перевойти';

  @override
  String get shiftLongerTimeoutHint => 'Shift+клик = дольше таймаут';

  @override
  String get unbanTooltip => 'Разбанить / снять таймаут';

  @override
  String get unbanLabel => 'Разбан';

  @override
  String get replyTooltip => 'Ответить';

  @override
  String get copyMessageTooltip => 'Копировать сообщение';

  @override
  String get copyLabel => 'Копировать';

  @override
  String get copiedToClipboard => 'Скопировано в буфер';

  @override
  String get cmdTwitchOnly =>
      'Слэш-команды поддерживаются только на каналах Twitch.';

  @override
  String get cmdSignInRequired =>
      'Войдите в Twitch, чтобы использовать команды.';

  @override
  String cmdUnknown(String cmd) {
    return 'Неизвестная команда: $cmd';
  }

  @override
  String cmdUsageError(String usage) {
    return 'Использование: $usage';
  }

  @override
  String cmdUserNotFound(String user) {
    return 'Пользователь «$user» не найден.';
  }

  @override
  String cmdSuccess(String cmd) {
    return 'Команда $cmd выполнена.';
  }

  @override
  String cmdFailed(String error) {
    return 'Ошибка команды: $error';
  }

  @override
  String get cmdDescBan => 'Забанить пользователя навсегда';

  @override
  String get cmdDescUnban => 'Разбанить пользователя';

  @override
  String get cmdDescTimeout => 'Выдать временный таймаут';

  @override
  String get cmdDescUntimeout => 'Снять таймаут с пользователя';

  @override
  String get cmdDescDelete => 'Удалить сообщение по ID';

  @override
  String get cmdDescClear => 'Очистить весь чат';

  @override
  String get cmdDescSlow => 'Включить медленный режим (3–120с)';

  @override
  String get cmdDescSlowoff => 'Выключить медленный режим';

  @override
  String get cmdDescFollowers => 'Режим только для фолловеров';

  @override
  String get cmdDescFollowersoff => 'Выключить режим фолловеров';

  @override
  String get cmdDescSubscribers => 'Режим только для подписчиков';

  @override
  String get cmdDescSubscribersoff => 'Выключить режим подписчиков';

  @override
  String get cmdDescEmoteonly => 'Режим только смайлов';

  @override
  String get cmdDescEmoteonlyoff => 'Выключить режим смайлов';

  @override
  String get cmdDescUniquechat => 'Режим уникальных сообщений';

  @override
  String get cmdDescUniquechatoff => 'Выключить режим уникальных сообщений';

  @override
  String get cmdDescVip => 'Выдать статус VIP';

  @override
  String get cmdDescUnvip => 'Снять статус VIP';

  @override
  String get cmdDescMod => 'Назначить модератором';

  @override
  String get cmdDescUnmod => 'Снять модератора';

  @override
  String get cmdDescRaid => 'Начать рейд на канал';

  @override
  String get cmdDescUnraid => 'Отменить активный рейд';

  @override
  String get cmdDescAnnounce => 'Отправить объявление в чат';

  @override
  String get cmdDescShoutout => 'Сделать шаутаут каналу';

  @override
  String get cmdDescMarker => 'Создать маркер трансляции';

  @override
  String get cmdDescMe => 'Отправить сообщение-действие курсивом';

  @override
  String get cmdDescBlock => 'Заблокировать пользователя Twitch';

  @override
  String get cmdDescUnblock => 'Разблокировать пользователя Twitch';

  @override
  String get sectionFilters => 'Фильтры и банворды';

  @override
  String get sectionFiltersDesc =>
      'Подсветка, скрытие, игнор-лист и цензура запрещённых слов.';

  @override
  String get filtersRulesTitle => 'Правила фильтров';

  @override
  String get filtersIgnoreListTitle => 'Игнор-лист';

  @override
  String get filtersBanwordsTitle => 'Банворды и Blocked Terms';

  @override
  String get filtersJsonTitle => 'Импорт / Экспорт JSON';

  @override
  String get filtersPatternHint => 'Шаблон (ник, фраза, regex, значок)…';

  @override
  String get filtersChannelOptionalHint => '#канал (необязательно)';

  @override
  String get filtersIgnoreHint => 'Имя пользователя для игнора…';

  @override
  String get filtersBanwordHint => 'Запрещённое слово или regex…';

  @override
  String get filtersGlobalScope => 'Глобально';

  @override
  String get addLabel => 'Добавить';

  @override
  String get filterTypeUser => 'Пользователь';

  @override
  String get filterTypePhrase => 'Фраза';

  @override
  String get filterTypeBadge => 'Значок';

  @override
  String get filterActionHide => 'Скрыть';

  @override
  String get filterActionHighlight => 'Подсветить';

  @override
  String get filterActionSound => 'Звук';

  @override
  String get filterActionMuteMentions => 'Без упоминаний';

  @override
  String get banwordReplaceStars => 'Заменить на ***';

  @override
  String get banwordHideMessage => 'Скрыть сообщение';

  @override
  String get filtersSyncBlockedTerms =>
      'Синхронизация Blocked Terms (модераторам)';

  @override
  String get filtersSyncBlockedTermsDesc =>
      'Загрузить Blocked Terms канала из Twitch Helix в локальные банворды';

  @override
  String get filtersSyncNow => 'Синхронизировать активный канал';

  @override
  String get filtersExportJson => 'Копировать JSON';

  @override
  String get filtersImportJson => 'Импорт JSON';

  @override
  String get filtersImportAction => 'Импортировать';

  @override
  String get filtersExportedClipboard => 'JSON фильтров скопирован в буфер.';

  @override
  String get filtersImportedSuccess => 'Фильтры успешно импортированы.';

  @override
  String get filtersImportError => 'Неверный JSON';

  @override
  String get filtersOpenTwitchChannelFirst =>
      'Сначала откройте вкладку канала Twitch.';

  @override
  String get settingsSearchHint => 'Поиск настроек…';

  @override
  String get sectionAbout => 'О программе';

  @override
  String get sectionAboutDesc => 'Версия приложения и информация о платформе.';

  @override
  String get emoteSizeLabel => 'Размер эмоутов';

  @override
  String get timestampFormatLabel => 'Формат времени';

  @override
  String get timestampOff => 'Выкл';

  @override
  String get timestamp12h => '12ч';

  @override
  String get showBadgesLabel => 'Показывать значки';

  @override
  String get showBadgesDesc =>
      'Отображать значки стримера, модератора, VIP, подписки и 7TV';

  @override
  String get replyThreadsLabel => 'Показывать ветки ответов';

  @override
  String get replyThreadsDesc =>
      'Отображать цитату исходного сообщения над ответами';

  @override
  String get mentionSoundLabel => 'Звук упоминаний';

  @override
  String get mentionSoundDesc =>
      'Воспроизводить системный звук при упоминании вас в чате';

  @override
  String get deletedMessagesLabel => 'Сообщения, удалённые модератором';

  @override
  String get clearedChatMessagesLabel =>
      'Сообщения забаненных и с таймаутом (CLEARCHAT)';

  @override
  String get deletedStrikeThrough => 'Показать тускло с зачёркиванием';

  @override
  String get deletedHide => 'Скрыть';

  @override
  String get deletedShowNormally => 'Показать обычно';

  @override
  String get msgLabelDeleted => 'удалено';

  @override
  String get msgLabelBanned => 'бан';

  @override
  String msgLabelTimedOut(String duration) {
    return 'таймаут $duration';
  }

  @override
  String get messageLimitLabel => 'Лимит сообщений на вкладку';

  @override
  String get cmdDescChatters => 'Открыть список зрителей канала';

  @override
  String get hotkeyChatterList => 'Показать/скрыть список зрителей';

  @override
  String get chattersTooltip => 'Список зрителей (Ctrl+L)';

  @override
  String chattersTitle(String channel) {
    return 'Зрители - $channel';
  }

  @override
  String get chattersRefresh => 'Обновить';

  @override
  String get chattersSearchHint => 'Поиск по нику…';

  @override
  String chattersUpdatedAt(String time) {
    return 'Обновлено $time';
  }

  @override
  String get chattersLoading => 'Загрузка списка…';

  @override
  String get chattersEmpty => 'Пока нет активных зрителей.';

  @override
  String get chattersNoMatches => 'Никого не найдено.';

  @override
  String get chattersCopyName => 'Копировать ник';

  @override
  String get chattersMention => 'Упомянуть в чате';

  @override
  String get chattersRoleBroadcaster => 'Стример';

  @override
  String get chattersRoleStaff => 'Персонал / Админы';

  @override
  String get chattersRoleModerators => 'Модераторы';

  @override
  String get chattersRoleVips => 'VIP';

  @override
  String get chattersRoleChatters => 'Зрители';

  @override
  String get chattersFallbackKick =>
      'Показаны недавние зрители за эту сессию. Kick не предоставляет API полного списка зрителей.';

  @override
  String get chattersFallbackSignIn =>
      'Показаны недавние зрители за эту сессию. Войдите в Twitch, чтобы загрузить полный список, если вы модератор канала.';

  @override
  String get chattersFallbackMissingScope =>
      'Требуется повторный вход для права moderator:read:chatters. Показаны недавние зрители за сессию.';

  @override
  String get chattersFallbackNotMod =>
      'Показаны недавние зрители за эту сессию. Полный список Twitch доступен только стримеру и модераторам.';

  @override
  String chattersFallbackError(String error) {
    return 'Не удалось загрузить полный список ($error). Показаны недавние зрители.';
  }

  @override
  String get hotkeyPressKeys => 'Нажмите клавиши…';

  @override
  String get hotkeyRecordHint =>
      'Нажмите на действие, затем введите новое сочетание клавиш. Esc — отмена.';

  @override
  String hotkeyConflict(String shortcut, String action) {
    return '$shortcut уже назначено на «$action».';
  }

  @override
  String get hotkeyRequiresModifier =>
      'Используйте Ctrl или Alt (либо функциональную клавишу), чтобы не мешать вводу текста.';

  @override
  String hotkeyReservedShortcut(String shortcut) {
    return '$shortcut зарезервировано для редактирования текста и не может быть переназначено.';
  }

  @override
  String get hotkeyResetAction => 'Сбросить сочетание';

  @override
  String get hotkeyResetAll => 'Сбросить все';

  @override
  String get hotkeyFixedShortcuts => 'Встроенные сочетания';

  @override
  String get closeEmotePickerOutside =>
      'Закрывать выбор эмоутов при клике снаружи';

  @override
  String get closeEmotePickerOutsideDesc =>
      'Автоматически закрывать окно эмоутов при клике в любом месте за его пределами';

  @override
  String get smoothScrollingLabel => 'Плавная прокрутка';

  @override
  String get smoothScrollingDesc =>
      'Сглаживает прокрутку колесом мыши, клавишами и автопрокрутку. Тачпад и перетаскивание ползунка остаются прямыми.';

  @override
  String get smoothScrollingOff => 'Выкл';

  @override
  String get smoothScrollingSmooth => 'Плавная';

  @override
  String get smoothScrollingVerySmooth => 'Очень плавная';

  @override
  String get emoteHoverPreviewLabel => 'Предпросмотр эмоутов при наведении';

  @override
  String get emoteHoverPreviewDesc =>
      'Показывать всплывающую карточку при наведении на эмоуты в чате и окне выбора';

  @override
  String get emotePreviewSizeLabel => 'Размер предпросмотра';

  @override
  String get emotePreviewSizeSmall => 'Маленький';

  @override
  String get emotePreviewSizeMedium => 'Средний';

  @override
  String get emotePreviewSizeLarge => 'Большой';

  @override
  String get emotePreviewDelayLabel => 'Задержка предпросмотра';

  @override
  String get emotePreviewDelayInstant => 'Мгновенно';

  @override
  String get emotePreviewDelayShort => 'Короткая';

  @override
  String get emotePreviewDelayNormal => 'Обычная';

  @override
  String emoteTypeChannel(String provider) {
    return 'Эмоут канала $provider';
  }

  @override
  String emoteTypeGlobal(String provider) {
    return 'Глобальный эмоут $provider';
  }

  @override
  String emoteTypePersonal(String provider) {
    return 'Личный эмоут $provider';
  }

  @override
  String emoteTypeGeneric(String provider) {
    return 'Эмоут $provider';
  }

  @override
  String emotePreviewBy(String author) {
    return 'Автор: $author';
  }

  @override
  String get deviceLoginTitle => 'Вход через Twitch';

  @override
  String get deviceLoginStepHint =>
      'Введите код, нажмите «Авторизовать» и вернитесь сюда.';

  @override
  String get deviceLoginRequestingCode => 'Запрашиваем код входа у Twitch…';

  @override
  String get deviceLoginCodeLabel => 'Ваш код активации';

  @override
  String get deviceLoginCopyCode => 'Скопировать код';

  @override
  String get deviceLoginCodeCopied => 'Код скопирован в буфер обмена';

  @override
  String get deviceLoginOpenActivate => 'Открыть twitch.tv/activate';

  @override
  String get deviceLoginWaiting => 'Ожидание подтверждения…';

  @override
  String deviceLoginExpiresIn(String time) {
    return 'Истекает через $time';
  }

  @override
  String get deviceLoginTryAgain => 'Повторить';

  @override
  String get deviceLoginCopyDetails => 'Скопировать детали';

  @override
  String get deviceLoginDetailsCopied => 'Детали скопированы';

  @override
  String get authErrNoInternet =>
      'Не удалось связаться с Twitch. Проверьте подключение к интернету и попробуйте снова.';

  @override
  String get authErrCodeExpired =>
      'Срок действия кода истёк до завершения авторизации.';

  @override
  String get authErrAccessDenied => 'Доступ был отклонён на стороне Twitch.';

  @override
  String get authErrInvalidClientId =>
      'Twitch отклонил Client ID. Убедитесь, что он зарегистрирован как Public-клиент.';

  @override
  String get authErrUnexpected => 'Twitch вернул неожиданный ответ.';

  @override
  String get authErrRefreshFailed => 'Сессия Twitch истекла. Войдите снова.';

  @override
  String get authErrTransient =>
      'Twitch временно недоступен. EchoChat сохранит сессию и повторит попытку автоматически.';

  @override
  String get authReconnectingStatus => 'Переподключение сессии…';

  @override
  String get authCopyDiagnosticLog => 'Скопировать лог диагностики';

  @override
  String get authDiagnosticLogCopied => 'Лог диагностики скопирован';

  @override
  String get animationsLabel => 'Анимации';

  @override
  String get animationsFull => 'Полные';

  @override
  String get animationsReduced => 'Уменьшенные';

  @override
  String get animationsOff => 'Выкл';

  @override
  String get animationsDesc =>
      'Управляет переходами интерфейса и анимациями настроек в чате. Учитывает системную настройку уменьшения движения.';

  @override
  String get inactiveTabsLabel => 'Неактивные вкладки';

  @override
  String get inactiveTabsFull => 'Полные';

  @override
  String get inactiveTabsAvatarOnly => 'Только аватар';

  @override
  String get inactiveTabsDesc =>
      'Показывать на неактивных вкладках только аватар канала, чтобы на панели помещалось больше каналов.';

  @override
  String get modCannotBanModOrBroadcaster =>
      'Нельзя забанить или выдать таймаут модератору или стримеру';

  @override
  String get modLogFailedBadge => 'ОШИБКА';

  @override
  String get accountAdd => 'Добавить аккаунт';

  @override
  String get accountSwitch => 'Переключить';

  @override
  String get accountActive => 'Активный';

  @override
  String get accountSwitching => 'Переключение аккаунта…';

  @override
  String get accountSwitchTooltip =>
      'Переключение и управление аккаунтами Twitch';

  @override
  String get accountRememberPerChannelLabel =>
      'Запоминать аккаунт для каждого канала';

  @override
  String get accountRememberPerChannelDesc =>
      'Автоматически переключаться на аккаунт, использованный на канале, при выборе его вкладки.';

  @override
  String get deviceLoginCopyLink => 'Копировать ссылку';

  @override
  String get deviceLoginLinkCopied => 'Ссылка скопирована';

  @override
  String get deviceLoginOtherAccountNote =>
      'Twitch выполняет вход под аккаунтом, который сейчас открыт в браузере. Чтобы добавить другой аккаунт, сначала войдите в него на twitch.tv или откройте ссылку активации в приватном окне.';
}
