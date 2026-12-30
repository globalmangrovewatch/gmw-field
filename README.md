<div align="center">

# Global Mangrove Watch Field (`gmw-field`)

A fast, **offline-first field app** for [Global Mangrove Watch](https://www.globalmangrovewatch.org/) on **Android, iOS, and Web** — explore >40 years of mangrove extent, habitat change, disturbance alerts, country statistics, and custom areas even in **Airplane Mode**.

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

## What You Can Do

- **Explore the Map Anywhere:** Switch between light, dark, and satellite basemaps; reorder layers; adjust opacity; copy the map-center coordinates with one tap; and jump directly to a country's mangrove coastline. Designed for outdoor readability on phones, tablets, and desktop browsers.
- **Inspect >40 Years of Mangrove Data:** Browse annual global mangrove extent (1985–2025, 30m), the high-resolution 2020 baseline (10m), global tidal marshes (2020, 10m), and annual Sentinel-2 cloudless imagery (2018–2025).
- **Track Disturbance Alerts:** View recent mangrove disturbance alerts colored by detection age, and filter by custom start and end dates.
- **Animate Mangrove Change & Export GIFs:** Play a smooth time-series animation showing persistent, gained, and lost mangroves since your chosen start year — complete with a live timeline slider, adjustable speed, and one-tap looping `.gif` export.
- **Analyze Any Custom Area:** Draw a polygon or bounding box on the map — or upload a **GeoJSON, KML, KMZ, GeoPackage, or zipped Shapefile** — to calculate 1985–2025 mangrove extent, net change, and disturbance alerts right on your device. Save, rename, and revisit your areas anytime.
- **View Country & Area Statistics:** Explore interactive annual extent, net change (gain, loss, and cumulative trend), and monthly disturbance alert charts.
- **Export Shareable PDF Reports:** Generate a clean, single-page A4 report featuring your current map view, north arrow, scale bar, active layer legend, key statistics, and data citations.
- **Take Countries Offline (Mobile):** Download mangrove data, disturbance alerts, and basemaps for entire countries so the app keeps working with no cell signal.

---

## Powered by Portolan & Cloud-Native Formats

Instead of relying on traditional map servers or heavy backend infrastructure, `gmw-field` runs directly on **static cloud storage** organized with **Portolan** — a lightweight catalog standard built on STAC:

> **Live Data Catalog:**  
> https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json

- **PMTiles** lets the app stream global vector and raster map layers straight from cloud storage — and slice out compact country downloads directly on your phone for offline use.
- **Zarr** stores the entire 41-year global mangrove extent time series as a compressed cloud datacube, allowing the app to analyze custom polygons up to **10,000 km²** on-device while downloading only a few megabytes.
- **GeoParquet & SQLite** power fast coastal bounding-box lookups and instant offline country statistics in both the mobile app and the browser.

This architecture keeps hosting simple, eliminates tile-server bills, and puts global mangrove data directly into the hands of field users. See [docs/PORTOLAN_S3_CONTRACT.md](docs/PORTOLAN_S3_CONTRACT.md) for the catalog and database layout.

---

## For Developers

Built with **Flutter**, **MapLibre**, and **Riverpod** for Android, iOS, and Web.

```bash
# Install dependencies and run locally
flutter pub get
flutter run

# Optional: enable Mapbox satellite and Planet monthly mosaics locally
# (copy env.example.json to env.local.json first)
flutter run --dart-define-from-file=env.local.json

# Build releases
flutter build apk --release
flutter build web --release --base-href "/gmw-field/"

# Format, analyze, and test
dart format lib test
dart analyze --fatal-infos
flutter test
```

Key directories: `lib/features/` (map, custom area analysis, offline packs, Portolan catalog, stats & PDF reports), `assets/` (icons, fonts, bundled global stats database), `tool/` (data and icon helper scripts), and `test/` (unit & widget tests).

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
