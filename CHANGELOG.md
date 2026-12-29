# Changelog

All notable changes to EchoChat will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.0] - 2026-12-29

### Added
- **Multiple Twitch accounts:** Sign in with multiple Twitch accounts via Device Code Grant, switch accounts from the top-bar account menu or Settings → Account, store isolated per-account OAuth tokens securely, and optionally assign a specific account per channel tab (`en`, `ru`, `uk`, `lt`).
- **Emote hover preview in User Card:** Hovering emotes inside a user's message history in the User Card now displays the high-resolution emote hover preview popup.

### Fixed
- **Twitch, 7TV, BTTV & FFZ badges:** Reworked badge loading to fetch Twitch Helix global and channel badge sets with on-disk caching and reliable fallbacks alongside 7TV, BetterTTV, and FrankerFaceZ badges.
- **Own channel roles from `USERSTATE`:** Parse the signed-in user's roles from Twitch `USERSTATE` so the role-based hover moderation toolbar and chatter list immediately reflect broadcaster/moderator/VIP status.
- **Account menu, tab unread dot & close button glitch:** Fixed layout/interaction glitches around the top-bar account menu, tab close button, and unread indicator dot, and added a smooth animation for the unread dot.

## [0.3.1] - 2026-12-29

### Fixed / Changed
- **Settings sidebar tiles:** Restored the previous static rounded Settings sidebar tiles without the sliding selection animation.

## [0.3.0] - 2026-12-29

### Added
- **App-wide animations pass & Animations setting:** Cohesive, lightweight motion across tabs, banners, dialogs, hover previews, panels, and chat messages, plus a dedicated **Animations** toggle in Settings (`en`, `ru`, `uk`, `lt`) while preserving < 4 ms p95 chat frame times at 100 msg/s.
- **Scrollable channel tab bar & All Tabs menu:** Horizontally scrollable channel tab bar with smooth mouse-wheel/arrow scrolling, animated left/right scroll arrow buttons, and an **All Tabs** dropdown menu for jumping between many open channels without overflow.
- **Compact "Avatar only" inactive tabs:** New **Compact inactive tabs** setting showing only the channel avatar for inactive tabs and expanding the active tab with its full label (`en`, `ru`, `uk`, `lt`).

### Changed
- **Pixel-accurate icon–text vertical alignment:** Bundled patched **Manrope EchoChat** font metrics (`hhea` / `OS/2` typo ascender/descender and `USE_TYPO_METRICS`) for crisp vertical centering of icons and text across tabs, buttons, headers, badges, and settings.
- **Friendly moderation error messages:** Attempting to ban or time out another moderator or broadcaster now displays a clear, friendly localized message instead of a raw API error.

### Fixed
- **Chatter list stability & loading jumps:** Eliminated unnecessary chatter list reloads and layout jumps when switching channels or refreshing chatter counts.
- **Twitch auth session persistence & token refresh hardening:** Hardened device-code sign-in and session persistence with single-flight token refresh, atomic persist-before-use for rotating refresh tokens, crash-safe locked storage with `.bak` fallback, and redacted diagnostic logging.

## [0.2.1] - 2026-12-28

### Fixed
- **Account sign-out when switching channels & unreliable token refresh:** Introduced a single shared `AuthController` with single-flight token refresh (concurrent callers share one refresh request), atomic persist-before-use for rotating Twitch refresh tokens, one-time storage re-read + retry after a refresh rejection, permission/broadcaster-mismatch 401 filtering on Helix endpoints, automatic IRC `"Login authentication failed"` single-flight refresh + reconnect, and non-destructive "Reconnecting session…" backoff state on transient network/5xx errors.
- **More robust session storage & support diagnostics:** Hardened `SecureTokenStorage` and `AppStorage` with serialized locking, atomic temp-file + flush + rename writes, `.bak` backup fallback with self-healing on corruption, decoupled tab/settings saves from token storage, and added a redacted local auth event log (`echochat_auth.log`) with a **Copy diagnostic log** button in Settings → Account.
- **Simpler, reliable Twitch sign-in (Device Code Grant):** Replaced the fragile `localhost:3000` redirect server with Twitch's public-client Device Code Grant flow (`twitch.tv/activate`), complete with automatic code copy, live countdown, animated waiting indicator, secure storage of access and refresh tokens (Windows DPAPI / Linux `0600`), and automatic token refresh before expiry and on HTTP 401.
- **Built-in Client ID & streamlined Account UI:** Compiled the built-in Twitch Client ID into all release/installer builds without `--dart-define` and removed the manual OAuth token and Client ID override fields from Settings → Account (developers building from source can still override via `--dart-define=ECHOCHAT_TWITCH_CLIENT_ID=...`).
- **Clearer localized auth errors:** Added specific localized messages (`en`, `ru`, `uk`, `lt`) with "Try again" and safe "Copy details" actions inside the sign-in dialog for network errors, expired codes, denied access, rejected Client IDs, and unexpected responses.

### Changed
- **Cleaner release builds:** Excluded the internal benchmark button, benchmark HUD screen, and `--profile-bench` / `--home-bench` harnesses from release builds (kept available in debug and profile builds for development).

## [0.2.0] - 2026-12-24

### Added
- **Emote & badge hover preview:** Chatterino-style hover tooltip for Twitch, 7TV, BTTV, FFZ emotes and badges in both chat messages and the emote picker, showing high-res/animated previews, emote name, provider, author, and zero-width indicators, with dedicated settings and localized strings (`en`, `ru`, `uk`, `lt`).
- **Desktop smooth scrolling:** Custom desktop smooth scroll engine applied across chat, settings, chatter list, emote picker, and dialogs, with a toggleable Smooth Scrolling setting in Settings (`en`, `ru`, `uk`, `lt`).
- **Chat pause modes:** Configurable chat pause behavior in Settings — pause chat on mouse hover or pause only when scrolled up (`en`, `ru`, `uk`, `lt`).

## [0.1.0] - 2026-12-21

### Added
- Initial public release of EchoChat for Windows (Inno Setup 6 installer + portable zip) and Linux desktop.
- Multi-tab Twitch and Kick chat with Twitch, 7TV, BetterTTV, and FrankerFaceZ emotes (static & animated), 7TV username paints, and channel/global badges.
- Floating hover moderation toolbar, user card with message history, AutoMod/Helix integration, and 28 Twitch slash commands with autocomplete.
- Precompiled highlight filters, ignore lists, local banwords, Blocked Terms sync, and JSON import/export.
- Chatterino-style chatter list panel, pinned message banners, selectable chat text with emote-name copy, and customizable hotkeys with conflict detection.
- System, Dark, OLED, and Light themes with customizable accent color and localization in English, Russian, Ukrainian, and Lithuanian.
