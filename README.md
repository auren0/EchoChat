<!--
GitHub Repository Topics:
twitch, twitch-chat, chatterino, kick, 7tv, bttv, ffz, flutter, dart, desktop-app, windows, linux, material-design, chat-client, moderation
-->

<div align="center">
  <img src="docs/assets/echochat.png" alt="EchoChat Logo" width="128" height="128" />
  <h1>EchoChat</h1>
  <p>Fast, modern desktop chat client for Twitch and Kick with 7TV, BTTV, and FFZ emotes.</p>
  <p><strong>English</strong> | <a href="README.ru.md">Русский</a></p>
  <p>
    <a href="LICENSE"><img src="https://img.shields.io/github/license/auren0/echochat?style=flat-square" alt="License" /></a>
    <img src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux-blue?style=flat-square" alt="Platforms: Windows | Linux" />
    <img src="https://img.shields.io/badge/Flutter-Desktop-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
    <a href="https://github.com/auren0/echochat/releases/latest"><img src="https://img.shields.io/github/v/release/auren0/echochat?style=flat-square" alt="Latest Release" /></a>
    <a href="https://github.com/auren0/echochat/stargazers"><img src="https://img.shields.io/github/stars/auren0/echochat?style=flat-square" alt="GitHub Stars" /></a>
  </p>
</div>

---

EchoChat is a native desktop chat client built with Flutter for **Windows** and **Linux**, designed for heavy Twitch and Kick chat rooms without browser tab overhead. It combines full third-party emote support, moderator tooling, customizable hotkeys, and a Material 3 desktop interface engineered for sustained high-throughput chat bursts.

## Features

- **Full Emote & Badge Ecosystem with Hover Preview** — Native rendering and picker support for **Twitch**, **7TV**, **BetterTTV (BTTV)**, and **FrankerFaceZ (FFZ)** global and channel emotes (static & animated), **7TV username paints**, Twitch Helix + third-party **badges** (with on-disk caching), and Chatterino-style **emote & badge hover previews** (in chat, the emote picker, and the user card).
- **Multiple Twitch Accounts** — Sign in with multiple Twitch accounts with isolated secure per-account token storage, quick switching from the top-bar account menu, and optional **per-tab account assignment**.
- **Twitch + Kick Multi-Tab Chat** — Follow multiple Twitch and Kick channels side by side in a **horizontally scrollable tab bar** with smooth animated scroll arrows, an **All Tabs** dropdown menu, optional **compact "Avatar only" inactive tabs**, selectable chat text (copying emotes by name), and configurable **chat pause modes** (pause on hover or only when scrolled up).
- **Moderation Tools & Hover Toolbar** — Floating hover moderation toolbar (delete, timeout, ban) with friendly moderation error messages, user card with message history, AutoMod/Helix integration, and built-in **slash commands** (`/ban`, `/timeout`, `/delete`, `/slow`, `/announce`, `/raid`, and more).
- **Filters & Banwords** — Custom highlight keywords, ignore lists, and local banword filtering.
- **Chatter List & Pinned Messages** — Slide-out chatter list grouped by role (broadcaster, moderators, VIPs, viewers) and live pinned message banners.
- **Customizable Hotkeys** — Rebindable keyboard shortcuts with conflict detection, live tooltip updates, and one-click reset.
- **Themes, Typography & Personalization** — **System**, **Dark**, **OLED** (pure black), and **Light** themes with customizable **accent color** and custom-metric **Manrope EchoChat** typography for crisp icon–text alignment.
- **Multilingual UI** — Built-in translations for **English (`en`)**, **Russian (`ru`)**, **Ukrainian (`uk`)**, and **Lithuanian (`lt`)**.
- **Smooth Scrolling, Animations & High Performance** — Custom desktop **smooth scrolling engine** and cohesive **UI animations** (both toggleable in Settings), plus **Device Code Grant** sign-in (`twitch.tv/activate`). Engineered for high-throughput chat bursts with **p95 build and raster frame times under 4 ms at 100 msg/s** (automatically bypassing per-message entry animations during bursts > ~15 msg/s).

## Screenshots

> *Captures show the Dark, OLED, and Light themes along with the emote picker, user card & mod toolbar, settings, filters, chatter list, hotkeys, and pinned messages.*

| Main Chat (Dark) | OLED Theme |
| :---: | :---: |
| ![Main Chat Dark](docs/screenshots/01-chat.png) | ![OLED Theme](docs/screenshots/02-oled-theme.png) |

| Light Theme | Emote Picker |
| :---: | :---: |
| ![Light Theme](docs/screenshots/03-light-theme.png) | ![Emote Picker](docs/screenshots/04-emote-picker.png) |

| User Card & Mod Toolbar | Settings — Appearance |
| :---: | :---: |
| ![User Card & Mod Toolbar](docs/screenshots/05-user-card-mod-toolbar.png) | ![Settings Appearance](docs/screenshots/06-settings-appearance.png) |

| Filters & Banwords | Chatter List |
| :---: | :---: |
| ![Filters & Banwords](docs/screenshots/07-filters-banwords.png) | ![Chatter List](docs/screenshots/08-chatter-list.png) |

| Hotkeys Settings | Pinned Message |
| :---: | :---: |
| ![Hotkeys Settings](docs/screenshots/09-hotkeys-settings.png) | ![Pinned Message](docs/screenshots/10-pinned-message.png) |

## Installation

Download the latest release from [GitHub Releases](https://github.com/auren0/echochat/releases/latest):

- **Windows Installer (recommended):** Run `EchoChat-Setup-<version>.exe`. Installs per-user by default (no administrator prompt required; you can optionally switch to all-users install), creates a Start Menu shortcut and optional Desktop shortcut, and bundles the required Visual C++ runtime DLLs. Uninstalling keeps your settings and tabs unless you explicitly choose to remove them.
- **Windows Portable Zip:** Extract `EchoChat-<version>-windows-portable.zip` anywhere and launch `echochat.exe`. No installation required.

> **Windows SmartScreen Note:** Because EchoChat is an independent open-source release without a commercial EV code-signing certificate, Windows Defender SmartScreen may show *"Windows protected your PC"* on first launch. Click **More info** → **Run anyway** to proceed, or build from source below.

## Sign-In

EchoChat includes a built-in Twitch Public Client ID and uses Twitch's **Device Code Grant** flow — no local port, redirect URI, or developer setup required:

1. Open **Settings → Account** and press **Sign in with Twitch**.
2. Click **Open twitch.tv/activate** (the activation code is copied automatically).
3. Enter the code on Twitch, press **Authorize**, and return to EchoChat.

> Reading chat works without signing in. Sign in to send messages and use moderation tools. You can sign in with multiple Twitch accounts, switch between them from the top-bar account menu, and optionally assign a specific account per tab. Tokens are stored securely per account and refreshed automatically.

## Build from Source

### Prerequisites

- **Flutter SDK** (with Dart SDK `^3.14.3` and desktop support enabled)
- **Windows:** Visual Studio 2022+ with the **Desktop development with C++** workload (and [Inno Setup 6](https://jrsoftware.org/isinfo.php) if building the Windows installer)
- **Linux:** Standard Flutter Linux build dependencies:
  ```bash
  sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev
  ```

### Build & Run

```bash
git clone https://github.com/auren0/echochat.git
cd echochat
flutter pub get

# Run in debug mode
flutter run -d windows
# or on Linux
flutter run -d linux

# Build release binary
flutter build windows --release
# or override the built-in Twitch Client ID with your own Public client from dev.twitch.tv/console
flutter build windows --release --dart-define=ECHOCHAT_TWITCH_CLIENT_ID=your_client_id
```

### Build Windows Installer & Portable Zip

```powershell
.\installer\build_installer.ps1
```

Outputs `dist/EchoChat-Setup-<version>.exe` and `dist/EchoChat-<version>-windows-portable.zip`.

## Default Hotkeys

All primary shortcuts can be customized in **Settings → Hotkeys**:

| Action | Default Shortcut | Customizable |
| --- | --- | :---: |
| New Channel Tab | `Ctrl+T` | Yes |
| Close Current Tab | `Ctrl+W` | Yes |
| Next Tab | `Ctrl+Tab` | Yes |
| Previous Tab | `Ctrl+Shift+Tab` | Yes |
| Quick Switcher | `Ctrl+K` | Yes |
| Search Chat | `Ctrl+F` | Yes |
| Toggle Emote Picker | `Ctrl+E` | Yes |
| Toggle Chatter List | `Ctrl+L` | Yes |
| Open Settings | `Ctrl+,` | Yes |
| Close Popups / Overlays | `Esc` | Yes |
| Jump to Tab 1–9 | `Ctrl+1` … `Ctrl+9` | Built-in |
| Recall Sent Message History | `↑` / `↓` | Built-in |

## Privacy

- **Zero telemetry:** EchoChat collects no analytics, crash reports, or usage metrics.
- **Local storage only:** Your preferences, saved tabs, filters, and OAuth tokens are stored locally on your machine in your OS user application support directory and are never synced to any EchoChat server. Network requests go only to Twitch, Kick, and emote/badge providers (7TV, BTTV, FFZ).

## Known Limitations

- **Pinned messages & chatter list on Twitch:** Due to Twitch API restrictions, viewing the full chatter list and receiving/managing pinned messages requires broadcaster or moderator privileges in the channel.
- **Channel points:** Twitch Channel Points redemptions and predictions/polls management are not supported.
- **Kick connection:** Kick chat currently connects via an unofficial Pusher WebSocket endpoint and may be affected by upstream protocol changes.
- **Linux build:** Linux is **experimental / untested** — desktop support is implemented in the codebase, but release builds have not yet been verified on Linux distributions.
- **Mobile platforms:** Android and iOS are not supported (Windows and Linux desktop only).

## FAQ

**Does EchoChat work without signing in?**
Yes. You can read Twitch and Kick chats anonymously, browse emotes, and use filters without logging in. Signing in is only required to send messages or use moderator tools.

**Why did Windows SmartScreen warn about the installer?**
The installer is currently unsigned. You can verify the source code and build it locally with `.\installer\build_installer.ps1`, or click **More info → Run anyway**.

**Where are my settings stored?**
On Windows: `%APPDATA%\io.github.auren0\EchoChat\echochat_state.json`. Uninstalling EchoChat leaves this folder intact unless you confirm deletion in the uninstaller prompt.

## Contributing

Issues, bug reports, and pull requests are welcome!

1. Fork the repository and create a feature branch.
2. Run `flutter analyze` and `flutter test` before opening a PR.
3. Follow the project engineering guidelines in [CLAUDE.md](CLAUDE.md).

## License

EchoChat is released under the [MIT License](LICENSE). Third-party font, icon, and package attributions are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

*Disclaimer: EchoChat is an independent open-source project and is not affiliated with, endorsed by, or associated with Twitch Interactive, Inc., Kick Streaming Pty Ltd, 7TV, BetterTTV, or FrankerFaceZ.*
