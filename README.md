# Paint

[![Build Paint (.deb)](https://github.com/koou21/Paint/actions/workflows/build.yml/badge.svg)](https://github.com/koou21/Paint/actions/workflows/build.yml)

Automatic **iOS 18-style Dark & Tinted app icons** for jailbroken devices running **iOS 7 through iOS 12** (`armv7` + `arm64`) — no SnowBoard or icon packs required.

---

## Features

- **Dark Mode (iOS 18 Style):**
  - Automatically detects flat and vertical-gradient icon backgrounds directly from opaque inner edges (preserving the exact iOS squircle mask).
  - Replaces light/white backgrounds (Safari, Photos, Calendar, Notes, YouTube, Gmail, Chrome...) with a sleek obsidian dark tile gradient while keeping brand colors vibrant and brightening neutral dark strokes so nothing disappears.
  - Performs iOS 18-style color swaps on solid/gradient colored icons (App Store, Messages, Phone, Mail, Music, Spotify, Sileo...) — placing the app's own vibrant brand color glyph onto a dark glass tile with optional subtle ambient glow.
  - Tastefully dims complex game/photo icons so they blend naturally with dark setups (configurable).
- **Tinted Mode (iOS 18 Style):**
  - Transforms every icon on your Home Screen into a cohesive monochrome tinted palette using 10 built-in color presets or custom **Red / Green / Blue** sliders + **Tint Strength**.
  - Uses smooth background segmentation for clean icons and a 3-stop dynamic-range luminosity duotone ramp for complex/game icons.
- **Dimmed Mode:**
  - Keeps original colors intact while gently lowering icon brightness to match dark wallpapers and tweaks like Eclipse/Dune.
- **Live Calendar & Clock Support:**
  - Themes the dynamic Calendar icon and updates both the live Clock dial and its moving hour/minute/second hands.
- **Fast Caching & Live Settings Preview:**
  - Processed icons are cached in `NSCache` (zero lag) and update live from **Settings → Paint**, complete with a responsive 4-icon live preview banner.

---

## Installation

### APT Repository (Sileo / Zebra / Cydia) *(Recommended)*

Add **koou21's Repo** to Sileo, Zebra, or Cydia:

```text
https://koou21.github.io/repo/
```

Then install **Paint** and configure it in **Settings → Paint**.

### Manual `.deb`

Download the latest `.deb` from [**Releases**](https://github.com/koou21/Paint/releases) and install via Filza, Zebra, Sileo, or `dpkg -i`.

---

## Compatibility

- **iOS Versions:** iOS 7.0 – iOS 12.5.8
- **Architectures:** Universal `armv7` (32-bit) + `arm64` (64-bit)
- **Package Format:** `gzip`-compressed `iphoneos-arm` `.deb`
- **Dependencies:** `mobilesubstrate` (or `libhooker`), `preferenceloader`

---

## Building from Source

```sh
git clone https://github.com/koou21/Paint.git
cd Paint
make package FINALPACKAGE=1
```

## License

[MIT License](LICENSE)
