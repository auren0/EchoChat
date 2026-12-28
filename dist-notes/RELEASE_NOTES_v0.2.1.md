## EchoChat v0.2.1

### What's New
- **Simpler, reliable Twitch sign-in (Device Code Grant):** Replaced the local `localhost:3000` redirect server with Twitch's public-client Device Code Grant flow (`twitch.tv/activate`). Clicking **Sign in with Twitch** automatically copies your activation code, opens `twitch.tv/activate`, shows a live countdown and waiting indicator, stores tokens securely (Windows DPAPI / Linux `0600`), and refreshes them automatically before expiry and on HTTP 401.
- **Built-in Client ID & cleaner Account UI:** The Twitch Public Client ID is compiled into release builds out of the box with no extra configuration. Removed the manual OAuth token and Client ID override fields from **Settings → Account** so signing in is a single button.
- **Clearer localized auth errors:** Added clear localized messages (`en`, `ru`, `uk`, `lt`) inside the sign-in dialog with **Try again** and safe **Copy details** actions (never exposing tokens).
- **Cleaner release builds:** Excluded internal benchmark UI and `--profile-bench` / `--home-bench` harnesses from release builds (still available in debug and profile builds for development).

### Downloads
- **Windows Installer (recommended):** `EchoChat-Setup-0.2.1.exe`
- **Windows Portable:** `EchoChat-0.2.1-windows-portable.zip`

---

## EchoChat v0.2.1 (Русский)

### Что нового
- **Простой и надёжный вход в Twitch (Device Code Grant):** Локальный сервер редиректа `localhost:3000` заменён на официальный поток Twitch Device Code Grant (`twitch.tv/activate`). При нажатии **Войти через Twitch** код активации копируется автоматически, открывается `twitch.tv/activate`, отображаются таймер и индикатор ожидания, а токены сохраняются защищённо (Windows DPAPI / Linux `0600`) и автоматически обновляются до истечения срока действия и при HTTP 401.
- **Встроенный Client ID и чистый экран аккаунта:** Публичный Twitch Client ID встроен в релизные сборки по умолчанию без дополнительной настройки. Поля ручного ввода OAuth-токена и Client ID удалены из **Настройки → Аккаунт** — для входа осталась одна кнопка.
- **Понятные локализованные ошибки входа:** Добавлены локализованные сообщения (`en`, `ru`, `uk`, `lt`) в диалоге входа с кнопками **Повторить** и безопасного **Копировать детали** (без утечки токенов).
- **Чистые релизные сборки:** Внутренняя кнопка бенчмарка, экран HUD бенчмарка и флаги `--profile-bench` / `--home-bench` исключены из релизных сборок (сохранены в debug- и profile-сборках для разработки).

### Загрузки
- **Установщик Windows (рекомендуется):** `EchoChat-Setup-0.2.1.exe`
- **Портативная версия Windows:** `EchoChat-0.2.1-windows-portable.zip`
