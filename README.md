# Paint

[![Build Paint (.deb)](https://github.com/koou21/Paint/actions/workflows/build.yml/badge.svg)](https://github.com/koou21/Paint/actions/workflows/build.yml)

Automatic **iOS 18-style Dark & Tinted app icons** with a **live Home Screen Paintbrush editor** for jailbroken devices running **iOS 7 through iOS 12** (`armv7` + `arm64`) — no SnowBoard or icon packs required.

---

## Features

- **Home Screen Live Paintbrush Editor (iOS 18 Style):**
  - Long-press your Home Screen to enter wiggle/editing mode and tap the floating **Paintbrush** button in the top-left corner.
  - Switch between **Light (Original)**, **Dark**, **Tinted**, and **Dimmed**, tap quick color swatches, or drag the live **Color Spectrum** and **Vividness** bars while watching your Home Screen icons update in real time.
- **Dark Mode (iOS 18 Style):**
  - Uses connected-component flood-fill background segmentation from the outer edges, preserving split-header icons (like **Notes**), interior white details surrounded by color (like **Google Docs**, **YouTube**, and **Safari**), and eliminating white edge halos.
  - Smoothly converts light and silver/metallic icons (**Settings**, **Camera**, **Calendar**, **Clock**) onto sleek obsidian tiles with crisp metallic/white contrast.
  - Performs iOS 18-style brand color swaps on solid/gradient colored icons (**App Store**, **Messages**, **Phone**, **Mail**, **Music**, **Spotify**) with optional subtle ambient glow.
- **Tinted Mode (iOS 18 Style):**
  - Uses a hue-separated perceptual tonal ramp with local layer-boundary contrast so multi-color layered icons (**Photos** petals, **Safari** compass dial & red/white needle, **Google Docs** lines) remain razor-sharp and distinct in monochrome tint.
  - Pick colors visually with the interactive **Rainbow Spectrum + Vividness Color Bar** in **Settings → Paint** (or directly from the Home Screen Paintbrush sheet), 10 presets, or RGB sliders.
- **Dimmed Mode:**
  - Keeps original colors intact while gently lowering icon brightness to match dark wallpapers and tweaks like Eclipse/Dune.
- **Live Calendar & Clock Support:**
  - Themes the dynamic **Calendar** icon (preserving continuous squircle corners) and transforms both the live **Clock** dial and its moving hour/minute/second hands.

---

## Installation

### APT Repository (Sileo / Zebra / Cydia) *(Recommended)*

Add **koou21's Repo** to Sileo, Zebra, or Cydia:

```text
https://koou21.github.io/repo/
```

Then install **Paint** and configure it in **Settings → Paint** or directly from your Home Screen in editing mode.

### Manual `.deb`

Download the latest `.deb` from [**Releases**](https://github.com/koou21/Paint/releases) and install via Filza, Zebra, Sileo, or `dpkg -i`.

---

## Compatibility

- **iOS Versions:** iOS 7.0 – 12.5.8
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
