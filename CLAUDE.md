# EchoChat — Permanent Engineering Rules

Follow these rules in every session and every change:

1. **Platforms**: Windows + Linux desktop only. Never add mobile/web-only dependencies or workarounds that break Windows/Linux.
2. **ListTile styling**: NEVER use `contentPadding: EdgeInsets.zero` on `ListTile`. Always give every `ListTile` a rounded `shape` (e.g., `RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))`) and comfortable horizontal/vertical padding.
3. **Uniform row controls**: All buttons and icon buttons in the same row MUST share one height, shape, and border radius using a single shared size constant (e.g., `EchoChatSizing.controlHeight`, `EchoChatSizing.controlRadius`). Icon buttons must match adjacent text/filled/tonal buttons.
4. **Token efficiency**: Save tokens without losing quality — read only needed file ranges, avoid repeated summaries, rely on `flutter analyze` and tests, keep replies concise.
5. **Performance & motion**: Every new UI element must be animated smoothly and tastefully, but must NEVER hurt the chat benchmark — keep p95 build and raster times under **4 ms** at **100 msg/s** (automatically skip per-message animations during bursts > ~15 msg/s).
6. **Icons**: Use FluentIcons only; never Icons.*.
7. **Splash factory**: Never use `InkSparkle` (shader asset missing). Always use `InkRipple.splashFactory`.
