# Global Mangrove Watch Field — AGENTS.md

## Project Overview
Cross-platform (**Android, iOS & Web**) offline-first field application for Global Mangrove Watch (GMW).
Primary goal: bring core `globalmangrovewatch.org` map inspection, time-series change animation, and country statistics to field users with full offline support on mobile and a responsive desktop/mobile web app on GitHub Pages.

> **Start here on new sessions:** Read [docs/SESSION_HANDOFF.md](docs/SESSION_HANDOFF.md) for current branch/commit status, active layers, known repo quirks (SHA-256 Git repo, `env.local.json`), and next steps.

## Core Tech Stack
- **Framework:** Flutter (stable channel) & Dart (null-safe, strict lints).
- **UI Package:** Use `package:material_ui/material_ui.dart` (per project convention) and follow tokens in `DESIGN.md`.
- **Mapping:** `maplibre` (`^0.4.1` or latest stable FFI / GL JS package from `maplibre.org`).
  - **CRITICAL:** Use `maplibre`, NEVER `maplibre_gl` or proprietary Mapbox native SDKs.
- **Spatial Data Infrastructure:** Portolan SDI v0.3.0 on AWS S3 (`https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json`) serving global vector/raster PMTiles and Protomaps vector basemaps.
- **State Management:** Riverpod (`flutter_riverpod`).
- **Local Storage:** `path_provider` + pure-Dart PMTiles v3 extractor/writer for local `.pmtiles` files (mobile); `sqlite3` (native) / `sqlite3.wasm` (web) for bundled `assets/sample_data/gmw_stats.sqlite`; atomic JSON (`File` on mobile, `localStorage` on web) for session persistence; `flutter_secure_storage` for future auth tokens.

## Architecture & Directory Structure
Use a clean, feature-first layout with Web-safe conditional imports (`*_io.dart` / `*_web.dart`) so zero `dart:io` imports leak into Flutter Web builds:
- `lib/core/` — theme tokens (`DESIGN.md`), basemap/API config (`BasemapConfig`), AOI definitions, connectivity helpers.
- `lib/features/map/` — MapLibre canvas (`GmwMapCanvas`), style & GPU animation expression builder (`MapStyleBuilder`), `ChangeAnimationNotifier`, session persistence, Layers & Stats panels, North Arrow & GPS controls.
- `lib/features/mosaics/` — Planet Tropical Forest Observatory (TFO) monthly mosaic discovery.
- `lib/features/offline_packs/` — Country Download manager, pure-Dart PMTiles v3 reader/writer/extractor, offline satellite/vector basemap caching, Download sheet (`*_io.dart` / `*_web.dart`).
- `lib/features/portolan/` — Portolan SDI v0.3.0 STAC catalog discovery & caching (including `styles/default.json` relative `pmtiles://../...` resolution).
- `lib/features/stats/` — Offline SQLite reader (`sqlite3` native + `sqlite3.wasm` web) & AOI statistics models.
- `lib/features/auth/` — (Phase 3) OAuth 2.0 / OIDC PKCE integration with GMW SSO.

## Design System Rules
- Follow `/DESIGN.md` for all colors, typography, spacing, and radii (e.g., Mangrove Extent 30m `#006A65`, Mangrove Extent 2020 10m `#00C5BD`, Gain `#A6CB10`, Loss `#EB6240`, Tidal Marshes Warm Sand `#C8A96A`).
- Design for **outdoor field readability**: high contrast, large touch targets (minimum `48x48 dp`), one-handed thumb access via bottom sheets on mobile, and a collapsible `396 px` left sidebar on wide/desktop viewports (`>= 768 px`).
- Keep map controls unobtrusive so the geospatial canvas remains the hero element.

## Offline-First, Cross-Platform & Secrets Rules
- **Offline by default (mobile):** The app must boot, render cached layers and cached offline basemaps, and toggle visibility with zero network access (Airplane Mode).
- **Separate basemap from overlays:** Never bundle basemap and GMW overlay layers into a single monolithic file.
- **iOS & Web parity:** Development runs on Ubuntu/Android, while iOS builds run on cloud macOS CI and Web deploys via `.github/workflows/deploy_web.yml` to GitHub Pages. Never introduce Android-only APIs or unguarded `dart:io` imports without cross-platform abstractions.
- **Secrets:** Never commit `env.local.json` or raw API keys. Pass local keys via `--dart-define-from-file=env.local.json`; public/Web builds must work cleanly with zero API keys (Protomaps Light/Dark + EOxCloudless 2018–2025).

## Verification Standards
Before finishing any task:
1. Run `dart format lib test` and `dart analyze --fatal-infos` (0 issues).
2. Run `flutter test` and ensure all unit/widget tests pass.
3. For web-affecting changes, run `flutter build web --release --base-href "/gmw-field/"`.
4. Visually verify UI and map behavior on the Android Emulator and/or live Web build as appropriate.
