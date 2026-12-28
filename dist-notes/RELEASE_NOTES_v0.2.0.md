# EchoChat v0.2.0

## Highlights

- **Chatterino-style emote & badge hover preview** in both chat messages and the emote picker — see enlarged high-res/animated previews with name, provider, author, and zero-width details on hover.
- **Desktop smooth scrolling engine** across chat, settings, chatter list, emote picker, and dialogs, with a toggleable Smooth Scrolling setting.
- **Configurable chat pause modes** — choose whether chat pauses on mouse hover or only when scrolled up.

## New in This Version

- **Emote & Badge Hover Preview:** Hover over Twitch, 7TV, BetterTTV, or FrankerFaceZ emotes and badges in chat or the emote picker to view a Chatterino-style preview tooltip (high-res/animated image, provider badge, author, and zero-width indicator). Includes dedicated Settings options and full localization (`en`, `ru`, `uk`, `lt`).
- **Desktop Smooth Scrolling:** Added a custom desktop smooth scroll engine and a **Smooth scrolling** toggle in **Settings → Chat** (`en`, `ru`, `uk`, `lt`).
- **Chat Pause Modes:** Added a **Chat pause mode** setting in **Settings → Chat** to switch between pausing on mouse hover and pausing only when scrolled up (`en`, `ru`, `uk`, `lt`).
- **Documentation:** Added `CHANGELOG.md` and updated `README.md` / `README.ru.md` feature lists.

## Fixes

- Refined chat selection and hover-pause interaction tests alongside the new chat pause mode behavior.
- Bumped application version to `0.2.0+2` across `pubspec.yaml`, the About page, and Windows packaging.

## Downloads

- **Windows Installer (recommended):** `EchoChat-Setup-0.2.0.exe` (11.12 MB) — per-user install by default (no admin required), Start Menu & optional Desktop shortcut, bundled VC++ runtime DLLs.
- **Windows Portable Zip:** `EchoChat-0.2.0-windows-portable.zip` (12.93 MB) — extract and run `echochat.exe`.

## Notes

- **Windows SmartScreen:** Because EchoChat is an independent open-source release without a commercial code-signing certificate, Windows Defender SmartScreen may show *"Windows protected your PC"* on first launch. Click **More info → Run anyway** to continue, or build from source.
- **Twitch Pinned Messages & Chatter List:** Due to Twitch API restrictions, viewing the full chatter list and receiving/managing pinned messages are only available to broadcasters and moderators of the channel.
- **Channel Points:** Twitch Channel Points redemptions, polls, and predictions are not supported.
- **Kick Support:** Kick chat connects via an unofficial Pusher WebSocket endpoint and may be affected by upstream changes.
- **Linux Builds:** Linux desktop support is implemented in the codebase, but release builds have not yet been verified across Linux distributions.
- **Disclaimer:** EchoChat is an independent open-source project and is not affiliated with, endorsed by, or associated with Twitch Interactive, Inc., Kick Streaming Pty Ltd, 7TV, BetterTTV, or FrankerFaceZ.

---

# EchoChat v0.2.0

## Главное

- **Предпросмотр эмоутов и значков при наведении в стиле Chatterino** в чате и пикере эмоутов — крупное статичное или анимированное превью с названием, провайдером, автором и меткой zero-width.
- **Десктопный движок плавной прокрутки** для чата, настроек, списка зрителей, пикера эмоутов и диалогов с переключателем в настройках.
- **Режимы паузы чата** — выбор между паузой при наведении курсора и паузой только при прокрутке вверх.

## Новое в этой версии

- **Предпросмотр эмоутов и значков при наведении:** наведите курсор на эмоут или значок (Twitch, 7TV, BetterTTV, FrankerFaceZ) в чате или пикере, чтобы увидеть карточку предпросмотра с крупным изображением, провайдером, автором и отметкой zero-width. Добавлены параметры в настройках и переводы (`en`, `ru`, `uk`, `lt`).
- **Плавная прокрутка:** добавлен собственный десктопный движок плавной прокрутки и настройка **Плавная прокрутка** в **Настройки → Чат** (`en`, `ru`, `uk`, `lt`).
- **Режимы паузы чата:** добавлена настройка **Режим паузы чата** в **Настройки → Чат** (пауза при наведении курсора или только при прокрутке вверх) с переводами (`en`, `ru`, `uk`, `lt`).
- **Документация:** добавлен `CHANGELOG.md` и обновлены списки возможностей в `README.md` и `README.ru.md`.

## Исправления

- Уточнена работа выделения текста и автопаузы при наведении с учётом новых режимов паузы чата.
- Версия приложения обновлена до `0.2.0+2` в `pubspec.yaml`, на странице «О программе» и в сценарии сборки установщика Windows.

## Файлы для скачивания

- **Установщик Windows (рекомендуется):** `EchoChat-Setup-0.2.0.exe` (11.12 МБ) — установка для текущего пользователя по умолчанию (без прав администратора), ярлык в меню «Пуск», опциональный ярлык на рабочем столе и встроенные DLL Visual C++.
- **Портативный архив Windows:** `EchoChat-0.2.0-windows-portable.zip` (12.93 МБ) — распакуйте и запустите `echochat.exe`.

## Примечания

- **Windows SmartScreen:** поскольку EchoChat — независимый open-source проект без коммерческого сертификата подписи кода, Windows Defender SmartScreen может показать предупреждение *«Система Windows защитила ваш компьютер»*. Нажмите **Подробнее → Выполнить в любом случае** или соберите приложение из исходников.
- **Закреплённые сообщения и список зрителей на Twitch:** из-за ограничений API Twitch полный список зрителей и закреплённые сообщения доступны только стримеру и модераторам канала.
- **Баллы канала:** награды за баллы канала (Channel Points), опросы и прогнозы не поддерживаются.
- **Подключение к Kick:** чат Kick работает через неофициальный WebSocket-эндпоинт Pusher и может зависеть от изменений на стороне Kick.
- **Сборка под Linux:** поддержка Linux реализована в коде, но релизные сборки пока не проверялись на дистрибутивах Linux.
- **Отказ от ответственности:** EchoChat является независимым open-source проектом и не связан с Twitch Interactive, Inc., Kick Streaming Pty Ltd, 7TV, BetterTTV или FrankerFaceZ и не одобрен ими.
