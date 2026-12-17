# Global Mangrove Watch Mobile — Portolan SDI v0.3.0 & SQLite Contract

This document defines the exact static file layout, STAC v1.0 / Portolan v0.3.0 metadata, and `gmw_stats.sqlite` schema consumed by `gmw_mobile`. Point the app at any S3/GCS/R2 bucket serving this layout via **Offline → Catalog Settings** (or `--dart-define=PORTOLAN_CATALOG_URL=https://.../catalog.json`).

---

## 1. S3 Bucket & HTTP Requirements

- Serve static files over HTTPS (public-read or CloudFront).
- Required response headers:
  - `Accept-Ranges: bytes` (mandatory for global `pmtiles://` streaming and client-side AOI bbox extraction).
  - `ETag` and/or `Last-Modified` (used for `Offline · Synced` vs `Offline · Outdated` detection).
  - CORS `GET, HEAD` with `Range, If-None-Match` allowed if shared with web clients.

---

## 2. Portolan SDI v0.3.0 Catalog Layout (Global PMTiles + SQLite Stats)

```text
s3://<your-bucket>/
├── catalog.json                                  # Root STAC Catalog (Portolan v0.3.0)
├── stats/
│   ├── collection.json                           # Pre-computed stats collection
│   ├── gmw_stats.parquet                         # Canonical GeoParquet (QGIS/DuckDB/AI agents)
│   └── gmw_stats.sqlite                          # Mobile SQLite companion (synced by Flutter app)
└── layers/
    ├── mangrove-extent/
    │   ├── collection.json                       # gmw:layer_id = "mangroveExtent"
    │   └── mangrove_extent_2025.pmtiles          # Global Vector PMTiles (MVT)
    ├── mangrove-extent-2020/
    │   ├── collection.json                       # gmw:layer_id = "mangroveExtent2020"
    │   └── mangrove_extent_2020_10m.pmtiles      # Global Vector or Raster PMTiles
    ├── mangrove-net-change/
    │   ├── collection.json                       # gmw:layer_id = "mangroveChange"
    │   └── mangrove_net_change_2015_2025.pmtiles # Global Vector or Raster PMTiles
    ├── mangrove-age-2025/
    │   ├── collection.json                       # gmw:layer_id = "mangroveAge2025"
    │   └── mangrove_age_2025.pmtiles             # Global Raster PMTiles (WebP/PNG)
    ├── years-since-loss/
    │   ├── collection.json                       # gmw:layer_id = "yearsSinceLoss"
    │   └── years_since_loss_2025.pmtiles         # Global Raster PMTiles (WebP/PNG)
    ├── deforestation-alerts/
    │   ├── collection.json                       # gmw:layer_id = "deforestationAlerts"
    │   └── deforestation_alerts.pmtiles          # Global Vector PMTiles (MVT)
    └── monthly-mosaics/
        ├── collection.json                       # gmw:layer_id = "monthlyMosaics"
        └── planet_nicfi_2026_11.pmtiles          # Global Raster PMTiles (WebP/JPEG)
```

### STAC Asset Conventions Parsed by `PortolanCatalogService`

Each child collection (or its latest STAC Item) exposes assets recognized by:

- **Layer mapping:** Collection `id` or custom property `gmw:layer_id` matching one of:
  - `mangroveExtent` (or `mangrove-extent`)
  - `mangroveExtent2020` (or `mangrove-extent-2020`)
  - `mangroveChange` (or `mangrove-net-change`)
  - `mangroveAge2025` (or `mangrove-age-2025`)
  - `yearsSinceLoss` (or `years-since-loss`)
  - `deforestationAlerts` (or `deforestation-alerts`)
  - `monthlyMosaics` (or `monthly-mosaics`)
- **PMTiles visual asset:**
  - `type`: `"application/vnd.pmtiles"` (or `href` ending in `.pmtiles`)
  - `roles`: includes `"visual"`, `"tiles"`, or `"pmtiles"`
  - Optional metadata keys:
    - `"gmw:tile_type"`: `"vector"` | `"raster"` (if omitted, inferred from PMTiles v3 header)
    - `"gmw:source_layer"`: vector source layer name (e.g., `"mangrove_extent"`, `"alerts"`)
    - `"gmw:estimated_mb_per_aoi"`: integer estimate shown before downloading
    - `"updated"` / `"datetime"`: ISO-8601 timestamp for freshness comparison
- **SQLite stats asset (in `stats/collection.json`):**
  - `type`: `"application/vnd.sqlite3"` (or `href` ending in `.sqlite` / `.db`)
  - `roles`: includes `"stats"`, `"sqlite"`, or `"mobile"`
  - `"updated"`: ISO-8601 timestamp used to detect newer stats DB releases.

---

## 3. SQLite Schema (`gmw_stats.sqlite`)

```sql
CREATE TABLE metadata (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
-- Expected keys: schema_version ('1'), portolan_spec ('0.3.0'), updated_at (ISO-8601), source_geoparquet

CREATE TABLE aois (
  id                    TEXT PRIMARY KEY,
  name                  TEXT NOT NULL,
  category              TEXT NOT NULL,     -- 'Protected Area' | 'Country'
  iso3                  TEXT,
  lon                   REAL NOT NULL,
  lat                   REAL NOT NULL,
  min_lon               REAL NOT NULL,
  min_lat               REAL NOT NULL,
  max_lon               REAL NOT NULL,
  max_lat               REAL NOT NULL,
  default_zoom          REAL NOT NULL DEFAULT 10.0,
  biodiversity_subtitle TEXT NOT NULL DEFAULT '',
  species_count         INTEGER NOT NULL DEFAULT 0,
  updated_at            TEXT NOT NULL
);
CREATE INDEX idx_aois_name ON aois(name COLLATE NOCASE);

CREATE TABLE extent_stats (
  aoi_id       TEXT NOT NULL REFERENCES aois(id),
  year         INTEGER NOT NULL,
  resolution_m INTEGER NOT NULL,           -- 30 or 10
  area_ha      REAL NOT NULL,
  delta_pct    REAL NOT NULL DEFAULT 0.0,
  PRIMARY KEY (aoi_id, year, resolution_m)
);

CREATE TABLE net_change_stats (
  aoi_id        TEXT NOT NULL REFERENCES aois(id),
  start_year    INTEGER NOT NULL,
  end_year      INTEGER NOT NULL,
  net_change_ha REAL NOT NULL,
  gain_ha       REAL NOT NULL,
  loss_ha       REAL NOT NULL,
  PRIMARY KEY (aoi_id, start_year, end_year)
);

CREATE TABLE alert_stats (
  aoi_id        TEXT NOT NULL REFERENCES aois(id),
  ref_month     TEXT NOT NULL,             -- e.g. 'Jan 2026'
  target_month  TEXT NOT NULL,             -- e.g. 'Oct 2026'
  total_alerts  INTEGER NOT NULL,
  age_gt_24m    INTEGER NOT NULL,
  age_12_24m    INTEGER NOT NULL,
  age_6_12m     INTEGER NOT NULL,
  age_3_6m      INTEGER NOT NULL,
  age_lt_3m     INTEGER NOT NULL,
  PRIMARY KEY (aoi_id, ref_month, target_month)
);

CREATE TABLE age_loss_stats (
  aoi_id                  TEXT PRIMARY KEY REFERENCES aois(id),
  median_age_years        REAL NOT NULL,
  years_since_loss_median REAL NOT NULL
);
```

See `tool/generate_sample_stats_db.py` for a reproducible builder script matching this exact schema (easily adapted to read from DuckDB + GeoParquet in your Portolan pipeline).
