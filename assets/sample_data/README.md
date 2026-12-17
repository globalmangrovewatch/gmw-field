# Sample Offline Data (`assets/sample_data/`)

This folder holds the Phase 1 offline prototype datasets for the Sundarbans Delta AOI, separated by architectural role (basemap vs. GMW overlays):

- `sundarbans_basemap.geojson` — Local coastal land & tidal channel basemap fallback.
- `sundarbans_extent.geojson` — Local Mangrove Extent GeoJSON fallback.
- `sundarbans_change.geojson` — Local Mangrove Change (gain & loss) overlay.
- `sundarbans_alerts.geojson` — Local Deforestation Alerts overlay (14 detections across 5 age buckets).

## Using a Local `.pmtiles` Archive

Drop any `.pmtiles` vector archive (e.g., `sundarbans_extent.pmtiles` containing a `mangrove_extent` source layer) into `assets/sample_data/` and rebuild. `OfflineTileService` automatically discovers `.pmtiles` assets via `AssetManifest`, copies them into `<ApplicationDocumentsDirectory>/offline_packs/`, and loads them into MapLibre via `pmtiles://file:///...` instead of the GeoJSON extent fallback.
