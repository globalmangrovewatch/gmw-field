# Global Mangrove Watch Field (`gmw-field`) — Session Handoff

**Last updated:** 2026-12-23
**Workspace:** `/home/lammert/Dev/gmw-mobile`
**Branch / HEAD:** `main` at `30c4b5e` (+ `1985` Net Change default & handoff update; `env.local.json` untracked/local)
**Live Web App:** `https://globalmangrovewatch.github.io/gmw-field/`
**Live Portolan SDI Catalog:** `https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json`

---

## 1. Current App Architecture & Features

### Platforms & Build Parity
- **Android, iOS & Flutter Web** from a single Riverpod (`flutter_riverpod`) + `maplibre: ^0.4.1` codebase using `package:material_ui/material_ui.dart` and `DESIGN.md` tokens.
- **Responsive Layout (`lib/features/map/screens/map_screen.dart`):**
  - Narrow/mobile (`< 768 px`): floating top search bar + clipped `DraggableScrollableSheet` (`Layers | Stats | Download`).
  - Wide/desktop (`>= 768 px`): full-bleed map + collapsible `396 px` left sidebar (`Layers | Stats`; `Download` tab and Online/Offline pill hidden on Web).
- **Web Platform Abstractions:** Conditional `*_io.dart` / `*_web.dart` implementations with zero `dart:io` in web bundles — `sqlite3.wasm` (`InMemoryFileSystem`) runs `assets/sample_data/gmw_stats.sqlite` client-side in browsers, `window.localStorage` persists sessions, and `web/index.html` registers `pmtiles.Protocol()` with MapLibre GL JS.
- **Branded App Icons (`tool/generate_app_icons.py`):** White 8-dot GMW mark on Mangrove Extent teal (`#00C5BD`) exported for Android (adaptive + legacy mipmaps), iOS (`AppIcon.appiconset`), and Web (`favicon.png` + `web/icons/`).

### Active Layer Stack (7 User-Facing Layers, Default Opacity 100%)
Harmonized titles and subtitles shared verbatim across **Layers** and **Stats** sheets:
1. **Mangrove Disturbance Alerts** (`deforestationAlerts`, ON by default) — `GMW Alerts 2019 - <Mmm-YYYY> (20m)` (dynamically updated from STAC temporal bounds, e.g. `GMW Alerts 2019 - Oct-2026 (20m)`), 5-class age ramp + Start/End Date pickers.
2. **Mangrove Extent** (`mangroveExtent`, ON by default) — `GMW v4.1.12 1985 - 2025 (30m)`, 41 annual archives (`1985–2025`), `#006A65` (matching permanent mangrove in Change Animation).
3. **Mangrove Extent 2020** (`mangroveExtent2020`, OFF) — `GMW v4.0.23 2020 (10m)`, lighter teal `#00C5BD` fill (`#006A65` outline) & legend pill swatch so it stands out against the 30m layer.
4. **Mangrove Net Change** (`mangroveChange`, OFF) — `GMW v4.1.12 1985 - 2025 (30m)`, global 41-year bitmask PMTiles (`gmw-v4112-change`), Gain `#A6CB10` / Loss `#EB6240`, Start/End Year pickers (defaults: `1985` → `2025`).
5. **Monthly Satellite Mosaics** (`monthlyMosaics`, OFF; hidden on Web without key) — `Planet TFO (4.77m) · © Planet Labs PBC`, dynamic monthly list from Planet Tropical Forest Observatory API.
6. **Tidal Marshes** (`tidalMarshes`, OFF) — `Global Tidal Marshes 2020 (10m)`, raster PMTiles hue-rotated to Warm Sand (`#C8A96A`), Warm Sand legend pill swatch in Stats.
7. **Sentinel-2 Cloudless** (`sentinel2Cloudless`, OFF, last by default) — `EOX Sentinel-2 Cloudless (10m) · 2018–2025`, open-licensed EOX WMTS annual mosaics (`2018–2025`, works on Android, iOS & Web with zero API keys).

*(Note: Static `mangroveAge2025` and `yearsSinceLoss` layers were removed now that Change Animation supersedes them; legacy persisted JSON caches skip unknown layer IDs cleanly on upgrade.)*

### GPU-Driven Change Animation ("Change since `<startYear>`")
- Powered by `gmw-v4112-stable` (internal persistent-mangrove backdrop discovered via Portolan STAC `stableMangrovesAsset`, never shown as a separate layer toggle) + `gmw-v4112-change` (41-year bitmask).
- Triggered by **Animate Change** inside Mangrove Net Change cards (both Layers & Stats).
- Zero-reload GPU frame updates via `StyleController.batch()` mutating `filter` and `color` expressions in place (`1×` / `2×` speed, scrubber, Play/Pause, close).
- Disables all other map overlays while playing and restores them on close.
- On mobile portrait, collapses the clipped bottom sheet to its peek height and restores its prior height on close.

### Basemaps & Secrets (`env.local.json`)
- **Light & Dark:** Self-hosted Protomaps vector PMTiles (`protomaps-basemap-z13` on S3, white/black styles), zero API keys, works online & offline.
- **Satellite (Online):** Mapbox `satellite-streets-v12` when `MAPBOX_ACCESS_TOKEN` is passed via `--dart-define-from-file=env.local.json`; falls back to **EOxCloudless 2025** when absent.
- **Satellite (Offline):** EOxCloudless 2025 tiles downloaded into local raster `.pmtiles` (`Low resolution` = `z2–z10`, `High resolution` = `z2–z12`) strictly separated from GMW overlay `.pmtiles`.
- **Web builds:** Default to Protomaps Light with zero API keys baked in.
- **NEVER commit `env.local.json`** (listed in `.gitignore`; template in `env.example.json`).

### Stats Tab (`lib/features/map/widgets/region_overview_panel.dart`)
- Backed by global `assets/sample_data/gmw_stats.sqlite` (11 MB, all GMW v4.1.12 countries; built by `tool/build_gmw_stats_db.py`).
- Header shows live map-center coordinates (`mapCenterProvider`) + copy button (no duplicate country name).
- **Mangrove Extent:** Side-by-side Year selector + `#006A65` area box + subtle `95% CI min` / `95% CI max` boxes.
- **Mangrove Net Change:** Start/End Year pickers + `Net Change` & `Net Change %` boxes + `Gross Gain` / `Gross Loss` boxes + diverging bar & cumulative Net result line chart (tight dynamic y-axis, `ha` top-right, `Gain · Loss · Net result` legend below chart and above **Animate Change**).
- **Mangrove Disturbance Alerts:** Start/End Date pickers + `Number of Alerts` box + multi-colored monthly time-series chart with tight dynamic y-axis.

---

## 2. Important Repo & Tooling Notes

- **SHA-256 Git Repository:** `globalmangrovewatch/gmw-field` uses Git's SHA-256 object format. Because `actions/checkout@v4` does not support SHA-256 repos, `.github/workflows/deploy_web.yml` uses a native `git clone` step instead.
- **Vector Tiling Preference:** For future Portolan data-pipeline prompts, prefer **Tylertoo** over Tippecanoe.
- **Legacy `PortolanData/stats/` on S3:** Deleted from S3; `gmw_stats.sqlite` is bundled directly in the app (`assets/sample_data/gmw_stats.sqlite`).
- **Verification baseline:** `dart format lib test`, `dart analyze --fatal-infos` (**0 issues**), `flutter test` (**56/56 passing**).
- **Verified Android Emulators:** `Pixel_10_Pro` (`1080×2400`), `Pixel_10_Pro_Fold` (`2076×2152` unfolded wide layout), and `Pixel_6a` (`1080×2400` smaller phone).

---

## 3. Quick Restart Commands

```bash
# Static analysis & full test suite
dart format lib test && dart analyze --fatal-infos && flutter test

# Android Emulators (Pixel_10_Pro | Pixel_10_Pro_Fold | Pixel_6a)
/home/lammert/Android/Sdk/emulator/emulator -avd Pixel_10_Pro -no-snapshot-save
flutter run -d emulator-5554 --dart-define-from-file=env.local.json

# Build & install release APK to connected phone (with local API keys)
flutter build apk --release --dart-define-from-file=env.local.json
~/Android/Sdk/platform-tools/adb install -r build/app/outputs/flutter-apk/app-release.apk

# Build keyless public APK (safe for public GitHub Releases)
flutter build apk --release

# Build & preview Flutter Web locally
flutter build web --release --base-href "/gmw-field/"
```

---

## 4. Open / Next Steps
1. **Serverless Tile Proxy (optional):** Put Planet TFO (and optionally Mapbox) behind a small Cloudflare Worker or AWS Lambda proxy so public APKs and the GitHub Pages web app can display Monthly Satellite Mosaics without shipping raw API keys in client binaries.
2. **Public GitHub Release:** Tag a release (`v0.1.0`) with a keyless APK (or keyed APK once behind a proxy).
3. **Phase 3 Auth & iOS CI:** GMW SSO OAuth 2.0 / OIDC PKCE (`lib/features/auth/`) and macOS CI workflow for iOS builds.
