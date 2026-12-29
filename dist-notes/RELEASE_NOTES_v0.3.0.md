# EchoChat v0.3.0

## Highlights
- Cohesive app-wide animation pass with a dedicated **Animations** toggle in Settings (keeping p95 chat frame times under 4 ms at 100 msg/s).
- Horizontally scrollable channel tab bar with smooth animated scroll arrows, an **All Tabs** menu, and optional **compact "Avatar only"** inactive tabs.
- Pixel-accurate icon–text vertical alignment via custom-metric **Manrope EchoChat** font, plus smoother chatter list loading and hardened Twitch sign-in.

## New
- **Animations setting & UI motion pass:** Smooth, lightweight transitions across tabs, dialogs, banners, panels, hover previews, and chat messages, controllable in Settings (`en`, `ru`, `uk`, `lt`).
- **Scrollable tab bar & All Tabs menu:** Open many channels without overflow using horizontal smooth scrolling, animated left/right scroll arrows, and a quick **All Tabs** dropdown.
- **Compact "Avatar only" inactive tabs:** Show only channel avatars for inactive tabs while expanding the active tab with its full label (`en`, `ru`, `uk`, `lt`).

## Improvements
- **Vertical icon–text alignment:** Patched **Manrope EchoChat** vertical metrics (`hhea` / `OS/2` typo metrics) for crisp optical centering of icons and text across tabs, headers, buttons, badges, and settings.
- **Friendly moderation errors:** Attempting to ban or time out another moderator or broadcaster now shows a clear localized message instead of a raw API error.

## Fixes
- **Chatter list reloads & layout jumps:** Eliminated redundant chatter list reloads and visual jumps when switching channels or refreshing chatter counts.
- **Twitch Device Code sign-in & session persistence:** Hardened token refresh and storage with single-flight refresh, atomic persist-before-use for rotating refresh tokens, crash-safe `.bak` fallback storage, and redacted diagnostic logging.

## Downloads
- **Windows Installer (recommended):** `EchoChat-Setup-0.3.0.exe`
- **Windows Portable:** `EchoChat-0.3.0-windows-portable.zip`

## Notes
- **Windows SmartScreen:** The installer is currently unsigned, so Windows Defender SmartScreen may show a warning on first run — choose **More info → Run anyway** (or build from source).
- **Twitch sign-in:** Uses Twitch's Device Code Grant flow at `twitch.tv/activate` with a built-in Client ID (no manual token or Client ID setup required).
- **Twitch pinned messages & chatter list:** Due to Twitch API restrictions, viewing the full chatter list and managing/receiving pinned messages are only available to broadcasters and moderators.
- **Channel points:** Twitch Channel Points redemptions, predictions, and polls management are not supported.
- **Kick chat:** Connects via an unofficial Pusher WebSocket endpoint and may be affected by upstream changes.
- **Linux build:** Linux desktop support is planned and implemented in code, but release builds have not yet been verified on Linux distributions.
- **Disclaimer:** EchoChat is an independent open-source project and is not affiliated with Twitch, Kick, 7TV, BetterTTV, or FrankerFaceZ.

---

# EchoChat v0.3.0 (Русский)

## Главное
- Единый проход по анимациям всего интерфейса и отдельный переключатель **«Анимации»** в настройках (при сохранении p95 времени кадра чата ниже 4 мс на 100 сообщ./с).
- Горизонтально прокручиваемая панель вкладок каналов с плавными анимированными стрелками, меню **«Все вкладки»** и режимом **компактных неактивных вкладок («Только аватар»)**.
- Точное вертикальное выравнивание иконок и текста благодаря шрифту **Manrope EchoChat** с исправленными метриками, стабильный список зрителей и усиленная авторизация Twitch.

## Новое
- **Настройка «Анимации» и плавные переходы:** Аккуратные анимации вкладок, диалогов, баннеров, панелей, предпросмотра при наведении и сообщений чата с возможностью отключения в настройках (`en`, `ru`, `uk`, `lt`).
- **Прокручиваемая панель вкладок и меню «Все вкладки»:** Открывайте любое количество каналов без переполнения с помощью плавной горизонтальной прокрутки, анимированных стрелок влево/вправо и выпадающего списка всех вкладок.
- **Компактные неактивные вкладки («Только аватар»):** Отображение только аватара канала для неактивных вкладок и полного названия для активной (`en`, `ru`, `uk`, `lt`).

## Улучшения
- **Выравнивание иконок и текста:** Шрифт **Manrope EchoChat** с выровненными вертикальными метриками (`hhea` / `OS/2`) обеспечивает точное центрирование иконок и текста во вкладках, шапке, кнопках, значках и настройках.
- **Понятные ошибки модерации:** При попытке забанить или выдать таймаут другому модератору или стримеру теперь показывается понятное локализованное сообщение вместо сырой ошибки API.

## Исправления
- **Перезагрузки и скачки списка зрителей:** Устранены лишние перезагрузки списка зрителей и скачки верстки при переключении каналов и обновлении счётчика.
- **Вход через Device Code и сохранность сессии Twitch:** Усилено обновление и хранение токенов (single-flight refresh, атомарное сохранение нового refresh-токена до использования, резервное копирование `.bak` при сбоях и очищенный от токенов диагностический лог).

## Загрузки
- **Установщик Windows (рекомендуется):** `EchoChat-Setup-0.3.0.exe`
- **Портативная версия Windows:** `EchoChat-0.3.0-windows-portable.zip`

## Примечания
- **Windows SmartScreen:** Установщик не подписан коммерческим сертификатом, поэтому Windows Defender SmartScreen может показать предупреждение при первом запуске — нажмите **Подробнее → Выполнить в любом случае** (или соберите приложение из исходников).
- **Вход в Twitch:** Выполняется через официальный поток Device Code на `twitch.tv/activate` со встроенным Client ID (ручной ввод токена или Client ID не требуется).
- **Закреплённые сообщения и список зрителей Twitch:** Из-за ограничений API Twitch полный список зрителей и закреплённые сообщения доступны только стримерам и модераторам канала.
- **Баллы канала (Channel Points):** Награды за баллы канала не поддерживаются.
- **Чат Kick:** Работает через неофициальное WebSocket-подключение Pusher и может зависеть от изменений со стороны Kick.
- **Сборка под Linux:** Поддержка Linux запланирована и реализована в коде, но релизные сборки пока не проверялись на дистрибутивах Linux.
- **Отказ от ответственности:** EchoChat — независимый open-source проект, не связанный с Twitch, Kick, 7TV, BetterTTV или FrankerFaceZ.
