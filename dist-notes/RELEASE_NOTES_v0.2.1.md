# EchoChat v0.2.1

## Fixes

- **Simpler and more reliable Twitch sign-in (Device Code Grant):** Replaced the `localhost:3000` browser redirect flow with Twitch's public-client Device Code flow (`twitch.tv/activate`). Press **Sign in with Twitch**, click **Open twitch.tv/activate** (the code is copied automatically), authorize, and return to EchoChat. Access and refresh tokens are stored securely and refreshed automatically.
- **Built-in Client ID:** Guaranteed EchoChat's built-in Twitch Client ID is compiled into all release and installer builds without extra build flags, with a simplified one-button signed-out Account screen and an optional collapsed **Advanced (usually not needed)** section.
- **Clearer errors & diagnostics:** Added specific localized error messages (`en`, `ru`, `uk`, `lt`) with **Try again** and safe **Copy details** actions (no internet, expired code, access denied, rejected Client ID, unexpected response), plus sign-in diagnostics in Advanced.

## Downloads

- **Windows Installer (recommended):** `EchoChat-Setup-0.2.1.exe` (11.14 MB) — per-user install by default (no admin required), Start Menu & optional Desktop shortcut, bundled VC++ runtime DLLs.
- **Windows Portable Zip:** `EchoChat-0.2.1-windows-portable.zip` (12.96 MB) — extract and run `echochat.exe`.

---

# EchoChat v0.2.1

## Исправления

- **Более простой и надёжный вход в Twitch (Device Code):** Локальный редирект `localhost:3000` заменён на официальный поток входа по коду устройства (`twitch.tv/activate`). Нажмите **Войти через Twitch**, затем **Открыть twitch.tv/activate** (код копируется автоматически), подтвердите вход и вернитесь в EchoChat. Токены доступа и обновления хранятся защищённо и обновляются автоматически.
- **Встроенный Client ID:** Встроенный Twitch Client ID гарантированно включён во все релизные сборки и установщик; экран входа упрощён до одной основной кнопки, а ручной ввод токена и свой Client ID скрыты в свёрнутом разделе **Дополнительно (обычно не требуется)**.
- **Понятные сообщения об ошибках и диагностика:** Добавлены локализованные сообщения об ошибках (`en`, `ru`, `uk`, `lt`) с кнопками **Повторить** и **Скопировать детали** (нет интернета, код истёк, доступ отклонён, отклонён Client ID, неожиданный ответ), а также блок диагностики в «Дополнительно».

## Файлы для скачивания

- **Установщик Windows (рекомендуется):** `EchoChat-Setup-0.2.1.exe` (11.14 МБ) — установка для текущего пользователя по умолчанию (без прав администратора), ярлык в меню «Пуск», опциональный ярлык на рабочем столе и встроенные DLL Visual C++.
- **Портативный архив Windows:** `EchoChat-0.2.1-windows-portable.zip` (12.96 МБ) — распакуйте и запустите `echochat.exe`.
