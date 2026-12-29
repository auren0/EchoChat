# EchoChat v0.3.1

## Fixes / Changes
- **Settings sidebar tiles:** Restored the previous static rounded Settings sidebar tiles without the sliding selection animation.

## Downloads
- **Windows Installer (recommended):** `EchoChat-Setup-0.3.1.exe`
- **Windows Portable:** `EchoChat-0.3.1-windows-portable.zip`

## Notes
- **Windows SmartScreen:** The installer is currently unsigned, so Windows Defender SmartScreen may show a warning on first run — choose **More info → Run anyway** (or build from source).
- **Twitch sign-in:** Uses Twitch's Device Code Grant flow at `twitch.tv/activate` with a built-in Client ID (no manual token or Client ID setup required).
- **Twitch pinned messages & chatter list:** Due to Twitch API restrictions, viewing the full chatter list and managing/receiving pinned messages are only available to broadcasters and moderators.
- **Channel points:** Twitch Channel Points redemptions are not supported.
- **Kick chat:** Connects via an unofficial Pusher WebSocket endpoint and may be affected by upstream changes.
- **Linux build:** Linux desktop support is planned and implemented in code, but release builds have not yet been verified on Linux distributions.
- **Disclaimer:** EchoChat is an independent open-source project and is not affiliated with Twitch, Kick, 7TV, BetterTTV, or FrankerFaceZ.

---

# EchoChat v0.3.1 (Русский)

## Исправления / Изменения
- **Боковая панель настроек:** Возвращены прежние статичные скруглённые плитки вкладок в боковой панели настроек без анимации скольжения.

## Загрузки
- **Установщик Windows (рекомендуется):** `EchoChat-Setup-0.3.1.exe`
- **Портативная версия Windows:** `EchoChat-0.3.1-windows-portable.zip`

## Примечания
- **Windows SmartScreen:** Установщик не подписан коммерческим сертификатом, поэтому Windows Defender SmartScreen может показать предупреждение при первом запуске — нажмите **Подробнее → Выполнить в любом случае** (или соберите приложение из исходников).
- **Вход в Twitch:** Выполняется через официальный поток Device Code на `twitch.tv/activate` со встроенным Client ID (ручной ввод токена или Client ID не требуется).
- **Закреплённые сообщения и список зрителей Twitch:** Из-за ограничений API Twitch полный список зрителей и закреплённые сообщения доступны только стримерам и модераторам канала.
- **Баллы канала (Channel Points):** Награды за баллы канала не поддерживаются.
- **Чат Kick:** Работает через неофициальное WebSocket-подключение Pusher и может зависеть от изменений со стороны Kick.
- **Сборка под Linux:** Поддержка Linux запланирована и реализована в коде, но релизные сборки пока не проверялись на дистрибутивах Linux.
- **Отказ от ответственности:** EchoChat — независимый open-source проект, не связанный с Twitch, Kick, 7TV, BetterTTV или FrankerFaceZ.
