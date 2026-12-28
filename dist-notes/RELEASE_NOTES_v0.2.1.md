## EchoChat v0.2.1

### Fixes
- **Fixes: account sign-out when switching channels, unreliable sign-in after token refresh, more robust session storage.**
- **Reliable Twitch sign-in (Device Code Grant):** Replaced the local `localhost:3000` redirect server with Twitch's public-client Device Code Grant flow (`twitch.tv/activate`) with built-in Client ID, automatic code copy, live countdown, and clear localized errors (`en`, `ru`, `uk`, `lt`).
- **Stable sessions across channel switches & token rotation:** Shared `AuthController` with single-flight token refresh, atomic persist-before-use for rotating refresh tokens, storage re-read retry on conflicts, permission-401 filtering on Helix requests, IRC auth-failure refresh/reconnect, and a non-destructive "Reconnecting…" state on transient network/Twitch outages.
- **Crash-safe token storage & support diagnostics:** Locked atomic writes (temp file → flush → rename) with `.bak` corruption fallback, tab/settings persistence fully decoupled from token storage, and a redacted **Copy diagnostic log** button in **Settings → Account**.
- **Cleaner release builds:** Excluded internal benchmark UI and `--profile-bench` / `--home-bench` harnesses from release builds.

### Downloads
- **Windows Installer (recommended):** `EchoChat-Setup-0.2.1.exe`
- **Windows Portable:** `EchoChat-0.2.1-windows-portable.zip`

---

## EchoChat v0.2.1 (Русский)

### Исправления
- **Исправления: выход из аккаунта при переключении каналов, нестабильный вход после обновления токена, более надёжное хранение сессии.**
- **Надёжный вход через Twitch (Device Code Grant):** Локальный сервер редиректа `localhost:3000` заменён на официальный поток Twitch Device Code Grant (`twitch.tv/activate`) со встроенным Client ID, автокопированием кода, таймером и понятными локализованными ошибками (`en`, `ru`, `uk`, `lt`).
- **Стабильная сессия при переключении вкладок и обновлении токена:** Единый `AuthController` с single-flight обновлением токена, атомарным сохранением нового refresh-токена до его использования, повторным чтением хранилища при конфликте, фильтрацией 401-ошибок прав доступа в Helix, автоматическим обновлением при ошибке входа IRC и неразрушающим статусом «Переподключение…» при временных сбоях сети или Twitch.
- **Устойчивое хранение токенов и диагностика:** Атомарная запись с блокировкой (временный файл → flush → переименование) и резервной копией `.bak` на случай повреждения, разделение сохранения вкладок/настроек и токенов, а также кнопка **Скопировать лог диагностики** (без утечки токенов) в **Настройки → Аккаунт**.
- **Чистые релизные сборки:** Внутренний интерфейс и флаги бенчмарка исключены из релизных сборок.

### Загрузки
- **Установщик Windows (рекомендуется):** `EchoChat-Setup-0.2.1.exe`
- **Портативная версия Windows:** `EchoChat-0.2.1-windows-portable.zip`
