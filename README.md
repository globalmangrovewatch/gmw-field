<div align="center">

# Global Mangrove Watch Field (`gmw-field`)

Cross-platform (**Android, iOS & Web**) offline-first field application for [Global Mangrove Watch](https://www.globalmangrovewatch.org/), bringing mangrove extent, habitat change, time-series change animation, disturbance alerts, and global country statistics to field practitioners — even in **Airplane Mode**.

[![Live Web App](https://img.shields.io/badge/Web%20App-GitHub%20Pages-00C5BD?logo=githubpages&logoColor=white)](https://globalmangrovewatch.github.io/gmw-field/)
[![Flutter](https://img.shields.io/badge/Flutter-Android%20%7C%20iOS%20%7C%20Web-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![MapLibre](https://img.shields.io/badge/MapLibre-Native%20%26%20GL%20JS-396CB2)](https://maplibre.org/)
[![Portolan SDI](https://img.shields.io/badge/Portolan%20SDI-v0.3.0-006A65)](https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json)
[![License: MIT](https://img.shields.io/badge/License-MIT-679C42.svg)](LICENSE)

</div>

<p align="center">
  <img width="168" alt="Screenshot_1797509433" src="https://github.com/user-attachments/assets/13069c28-75f6-419e-aabe-1088819fc78b" />
  &nbsp;
  <img width="168" alt="Screenshot_1797509449" src="https://github.com/user-attachments/assets/a46c1e34-94be-4645-9cd2-3c5f39f94682" />
  &nbsp;
  <img width="168" alt="Screenshot_1797513444" src="https://github.com/user-attachments/assets/425180b2-b950-4b71-8c99-76b5678d3b75" />
  &nbsp;
  <img width="168" alt="Screenshot_1797513413" src="https://github.com/user-attachments/assets/6a8f1245-e1c5-4191-832c-95c1886c002f" />
  &nbsp;
</p>

---

## Key Features

- **Offline-First Geospatial Map (`maplibre`):** Full-screen MapLibre canvas with strictly separated basemaps (Protomaps Light & Dark vector PMTiles, EOxCloudless 2025 / optional Mapbox Satellite) and GMW overlay layers, live rotating North Arrow, GPS locate-me, drag-and-drop layer reordering, `0–100%` opacity sliders, responsive desktop sidebar / mobile bottom sheet, and full session persistence.
- **41-Year Mangrove Extent, Tidal Marshes & Annual Satellite Mosaics:** Inspect annual 30m mangrove extent (`GMW v4.1.12`, 1985–2025, `#006A65`), high-resolution 10m 2020 baseline (`GMW v4.0.23`, `#00C5BD`), 10m Global Tidal Marshes (2020, Warm Sand `#C8A96A`), and open-licensed **EOX Sentinel-2 Cloudless** annual mosaics (2018–2025, works on Android, iOS & Web with zero API keys).
- **GPU-Driven Change Animation & GIF Export ("Change since `<startYear>`"):** Smooth, zero-flicker time-series playback of persistent mangroves (`gmw-v4112-stable`) alongside gained and lost mangroves (`gmw-v4112-change` 41-year bitmask) with an interactive floating timeline slider, `1×`/`2×` playback speed, recency color ramps, and cross-platform looping **`.gif` export** showing only the animated map and live slider bar.
- **100% Client-Side Custom Area Analysis (Zarr v3 & Alerts PMTiles):** Draw a polygon or bounding box directly on the map or upload **GeoJSON, KML, KMZ, GeoPackage (`.gpkg`), or zipped Shapefile (`.zip`)** files to analyze arbitrary areas on-device (Android, iOS & Web) against the sharded S3 Zarr v3 Mangrove Extent datacube (`gmw_v4112_ext.zarr` via `zstandard` FFI/WASM) and `gmw_disturbance_alerts.pmtiles` MVT decoder. Save, rename, and delete custom areas locally with instant `Start`/`End Year` switching powered by precomputed `41×41` transition matrices (`2,500 km²` soft warning / `10,000 km²` hard cap).
- **Single-Page A4 PDF Report Export (`Download Report`):** Export a print-ready single-page A4 portrait PDF from the `Stats` tab featuring a live 1:1 square map capture (current basemap, enabled layers, order & opacity), bearing-rotated north arrow, approximate metric scale bar, 4-decimal coordinates, ordered Active Layers legend, `1:2:2` stats row (Extent, Net Change, Alerts), and data-source citations footer.
- **Mangrove Disturbance Alerts:** Color-coded 5-class detection-age visualization (`>24m`, `12–24m`, `6–12m`, `3–6m`, `<3m`) with dynamic Start/End date filtering driven by live STAC temporal metadata.
- **Global Country Statistics (`Stats` Tab):** Instant offline queries from a bundled global SQLite database (`gmw_stats.sqlite`, running natively on mobile and via `sqlite3.wasm` on Web) with coastal 2025 mangrove-extent bounding-box zoom, an on-screen 4-decimal `lat, long` coordinate copy pill with center crosshair flash, annual Mangrove Extent with 95% confidence intervals, Mangrove Net Change (Net Change, Net Change %, Gross Gain/Loss, and a diverging annual bar + cumulative Net result chart), and a dynamic multi-colored monthly Alerts chart.
- **Deduplicated Country Offline Packs (`Download` Tab on Mobile):** Download countries directly from global cloud PMTiles via client-side HTTP `Range` extraction into compact local `.pmtiles` archives, including optional offline Satellite (`Low resolution` / `High resolution`) and Protomaps vector basemaps, a 41-year extent grid (`'85`–`'25`), and batched updates/deletions.

---

## Serverless Backend: Portolan SDI (v0.3.0)

This application relies on a completely **serverless spatial data backend** built on **Portolan SDI (spec v0.3.0)** hosted on static object storage (Amazon S3) — with no tile servers and no per-load tile fees:

> **Live Portolan SDI Catalog:**  
> https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json

- **STAC Discovery:** Reads the root `catalog.json` and child collections/styles (`styles/default.json`) to dynamically discover vector/raster `.pmtiles` URLs, `source-layer` names, Protomaps basemaps, temporal extents, and update timestamps.
- **Global PMTiles Streaming & Extraction:** Global vector/raster `.pmtiles` archives on S3 stream directly into MapLibre online (`pmtiles://https://...`) and subset client-side by country bounding box over coalesced HTTP `Range` requests for offline storage (`pmtiles://file:///...`).
- **On-Demand Zarr v3 Datacube & Alerts Streaming:** Custom Area Analysis fetches only the intersecting `(41, 512, 512)` ZSTD-compressed chunks from `gmw_v4112_ext.zarr` and `z=14` vector tiles from `gmw_disturbance_alerts.pmtiles` over HTTP `Range` requests — zero backend compute required.
- **Pre-Computed Global Stats Database:** Country-level extent, net change, monthly alert aggregations, and 2025 coastal mangrove bounding boxes for all GMW v4.1.12 countries are pre-computed into a compact bundled SQLite database (`assets/sample_data/gmw_stats.sqlite`, built by [tool/build_gmw_stats_db.py](tool/build_gmw_stats_db.py) and [tool/compute_mangrove_bboxes.py](tool/compute_mangrove_bboxes.py)) so all charts and stats render sub-millisecond offline and in the browser.

See [docs/PORTOLAN_S3_CONTRACT.md](docs/PORTOLAN_S3_CONTRACT.md) for the catalog layout and SQLite schema.

---

## Tech Stack

- **Framework:** Flutter (stable) & Dart (null-safe, strict lints)
- **Mapping:** [`maplibre`](https://pub.dev/packages/maplibre) (`^0.4.1`, MapLibre Native FFI on mobile + MapLibre GL JS + `pmtiles` on Web)
- **State Management:** Riverpod (`flutter_riverpod`)
- **Offline Storage & Data Processing:** Pure-Dart `.pmtiles` v3 reader/writer/extractor, `zstandard` (native FFI + Web Worker/WASM) for Zarr v3 chunks, `file_picker` / `xml` / `archive` for multi-format vector uploads, `sqlite3` / `sqlite3.wasm` for stats & GeoPackages, atomic JSON / `localStorage` for session and custom-area persistence
- **Export & Sharing:** `pdf` (single-page A4 report), `image` (GIF89a encoding & 1:1 map crop), `share_plus`
- **Location:** `geolocator`
- **Design System:** Material 3 outdoor-readable tokens in [DESIGN.md](DESIGN.md)

## Project Structure

```text
lib/
├── core/                  # Theme tokens (DESIGN.md), BasemapConfig, AOI models, connectivity & storage helpers
├── features/
│   ├── custom_area/       # Draw/upload UI, multi-format parsers, Zarr v3 & alerts PMTiles analyzers, persistence
│   ├── map/               # MapLibre canvas, style & animation builder, GIF export, Layers & Stats panels, Timeline Bar
│   ├── mosaics/           # Planet Tropical Forest Observatory monthly mosaic discovery
│   ├── offline_packs/     # Country pack manager, PMTiles v3 reader/writer/extractor, Download sheet
│   ├── portolan/          # Portolan SDI v0.3.0 STAC catalog discovery & caching
│   └── stats/             # Offline SQLite reader (native + wasm), AOI stats models, PDF report builder/exporter
assets/
├── fonts/                 # Open Sans & Space Mono
├── icons/                 # Branded GMW 8-dot teal master icon
└── sample_data/           # Bundled global gmw_stats.sqlite, offline GeoJSON fallbacks, Portolan fixture
tool/
├── build_gmw_stats_db.py  # DuckDB/Python builder for global gmw_stats.sqlite
├── compute_mangrove_bboxes.py # Computes 2025 coastal mangrove extent bboxes from Portolan GeoParquet
└── generate_app_icons.py  # Android, iOS & Web icon generator
test/                      # Unit & widget tests
.github/workflows/
└── deploy_web.yml         # Automated Flutter Web build & GitHub Pages deployment
```

---

## Getting Started

### Prerequisites
- Flutter SDK (stable channel)
- Android Studio / Android SDK (for Android builds & emulator)
- Xcode on macOS (or cloud macOS CI such as GitHub Actions / Codemagic for iOS builds)

### Run Locally
```bash
flutter pub get
flutter run
```

To enable optional Mapbox online satellite and Planet Tropical Forest Observatory monthly mosaics locally, copy [env.example.json](env.example.json) to `env.local.json` (git-ignored) and pass:
```bash
flutter run --dart-define-from-file=env.local.json
```

### Build Android APK or Flutter Web
```bash
# Keyless public Android APK
flutter build apk --release

# Flutter Web (GitHub Pages)
flutter build web --release --base-href "/gmw-field/"
```

### Run Static Analysis & Tests
```bash
dart format lib test
dart analyze --fatal-infos
flutter test
```

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
