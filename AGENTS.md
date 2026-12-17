# Global Mangrove Watch Mobile — AGENTS.md

## Project Overview
Cross-platform (Android & iOS) offline-first mobile application for Global Mangrove Watch (GMW).
Primary goal: bring core `globalmangrovewatch.org` map inspection capabilities to field users with full offline support for cached mangrove extent, change, alerts, and recent satellite imagery.

## Core Tech Stack
- **Framework:** Flutter (stable channel) & Dart (null-safe, strict lints).
- **Mapping:** `maplibre` (`^0.4.1` or latest stable FFI package from `maplibre.org`).
  - **CRITICAL:** Use `maplibre`, NEVER `maplibre_gl` or Mapbox SDKs.
  - No proprietary API keys or per-load tile fees.
- **Spatial Data Infrastructure:** Portolan SDI (STAC catalogs, vector/raster PMTiles, pre-computed GeoParquet/JSON summary stats).
- **State Management:** Riverpod (`flutter_riverpod`).
- **Local Storage:** `path_provider` for local `.pmtiles` / `.mbtiles` files; `drift` or local JSON for offline metadata; `flutter_secure_storage` for future auth tokens.

## Architecture & Directory Structure
Use a clean, feature-first layout:
- `lib/core/` — theme (Material 3 tokens from `DESIGN.md`), constants, connectivity/offline helpers.
- `lib/features/map/` — MapLibre controller, style builder, layer toggles (Extent, Change, Alerts, Imagery), GPS locate-me.
- `lib/features/offline_packs/` — AOI cache manager, local PMTiles discovery, storage size reporting.
- `lib/features/auth/` — (Phase 3) OAuth 2.0 / OIDC PKCE integration with GMW SSO.

## Design System Rules
- Follow `/DESIGN.md` (exported from Google Stitch) for all colors, typography, spacing, and radii.
- Design for **outdoor field readability**: high contrast, large touch targets (minimum 48x48 dp), and one-handed thumb access via bottom sheets.
- Keep map controls unobtrusive so the geospatial canvas remains the hero element.

## Offline-First & Cross-Platform Rules
- **Offline by default:** The app must boot, render cached layers, and toggle visibility with zero network access (Airplane Mode).
- **Separate basemap from overlays:** Never bundle basemap and GMW alert layers into a single monolithic file.
- **iOS CI parity:** Development runs on Ubuntu/Android, while iOS builds run on cloud macOS CI. Never introduce Android-only APIs without cross-platform abstractions or iOS `Info.plist` configuration.

## Verification Standards
Before finishing any task:
1. Run `dart analyze` and fix all warnings/errors.
2. Run `flutter test` and ensure unit/widget tests pass.
3. Verify visual and behavioral changes on the running Android Emulator via hot reload.
