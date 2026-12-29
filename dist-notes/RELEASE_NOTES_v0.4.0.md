# EchoChat v0.4.0

EchoChat v0.4.0 brings **multiple Twitch account support** with optional per-tab accounts, **reworked Twitch/7TV/BTTV/FFZ badges** backed by Helix badge sets and disk caching, immediate **USERSTATE role detection**, **emote hover previews in the User Card**, and tab bar polish.

## Highlights
- **Multiple Twitch accounts:** Sign in with multiple Twitch accounts via Device Code Grant, switch active accounts from the top-bar account menu or **Settings → Account**, keep isolated per-account OAuth tokens in secure storage, and optionally assign a specific account per channel tab (`en`, `ru`, `uk`, `lt`).
- **Twitch, 7TV, BTTV & FFZ badges overhaul:** Fetches Twitch Helix global and channel badge sets with on-disk caching and reliable fallbacks, alongside 7TV, BetterTTV, and FrankerFaceZ third-party badges.
- **Role-aware moderation & chatter list from `USERSTATE`:** Parses your own channel roles from Twitch `USERSTATE` messages so the hover moderation toolbar and chatter list immediately reflect broadcaster, moderator, and VIP permissions.
- **Emote hover preview in User Card:** Hovering emotes in a user's message history inside the User Card now shows the high-resolution emote preview popup.

## Fixes
- **Account menu & tab unread dot / close button glitch:** Fixed layout and interaction glitches between the top-bar account menu, tab close buttons, and unread indicators, and added a smooth animation for the unread dot.
- **Badge & role reliability:** Improved fallback handling and caching for Twitch and third-party badges so missing or delayed metadata no longer drops badges in chat.

## Known Limitations
- **Twitch pinned messages & chatter list:** Due to Twitch API restrictions, viewing the full chatter list and managing/receiving pinned messages require broadcaster or moderator privileges in the channel.
- **Channel points, polls & predictions:** Twitch Channel Points redemptions, polls, and predictions are not supported.
- **Kick chat:** Connects via an unofficial Pusher WebSocket endpoint and may be affected by upstream changes.
- **Linux:** Experimental / untested — Linux desktop support is implemented in code, but release builds have not yet been verified on Linux distributions.
- **Android / iOS:** Not supported (Windows and Linux desktop only).
- **Windows SmartScreen:** The installer is currently unsigned, so Windows Defender SmartScreen may show a warning on first run — choose **More info → Run anyway** (or build from source).

## Downloads
- **Windows Installer (recommended):** `EchoChat-Setup-0.4.0.exe`
- **Windows Portable:** `EchoChat-0.4.0-windows-portable.zip`

## Full Changelog
https://github.com/auren0/EchoChat/compare/v0.3.1...v0.4.0
