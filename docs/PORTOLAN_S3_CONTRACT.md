# Global Mangrove Watch Field — Portolan SDI v0.3.0 & SQLite Contract

This document defines the live AWS S3 static layout, STAC v1.1 / Portolan v0.3.0 metadata, and `gmw_stats.sqlite` schema consumed by `gmw-field`.

**Default live catalog URL:**
`https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json`

Override at build/run time via `--dart-define=PORTOLAN_CATALOG_URL=https://.../catalog.json`.

---

## 1. S3 Bucket & HTTP Requirements

- Serve static files over HTTPS (public-read or CloudFront).
- Required response headers:
  - `Accept-Ranges: bytes` (mandatory for global `pmtiles://` streaming and client-side AOI bbox extraction).
  - `ETag` and/or `Last-Modified` (used for freshness checks).
  - CORS allowing `GET`, `HEAD` with `AllowedHeaders: ["Range", "If-Match", "If-Modified-Since", "If-None-Match", "If-Unmodified-Since"]` and `ExposeHeaders: ["Content-Range", "Accept-Ranges", "ETag", "Content-Length"]` (required for Flutter Web / MapLibre GL JS).

---

## 2. Live Portolan SDI v0.3.0 Catalog Layout

```text
s3://gmw-portolan-sdi/PortolanData/
├── catalog.json                              # Root STAC Catalog
├── gmw-v4112/                                # 30m Mangrove Extent (41 annual PMTiles, 1985–2025)
│   ├── collection.json
│   └── .../*.pmtiles
├── gmw-v4023-2020/                           # 10m Mangrove Extent 2020 baseline
│   ├── collection.json
│   └── .../*.pmtiles
├── gmw-v4112-change/                         # Global 41-year bitmask PMTiles (attribute `m`)
│   ├── collection.json
│   └── .../*.pmtiles
├── gmw-v4112-stable/                         # Persistent mangroves (1985–2025) backdrop for Change Animation
│   ├── collection.json
│   ├── styles/default.json                   # Exposes pmtiles://../gmw_v4112_stable.pmtiles
│   └── gmw_v4112_stable.pmtiles
├── gmw-disturbance-alerts/                   # Sentinel-2 disturbance alerts (temporal.interval drives date pickers)
│   ├── collection.json
│   └── .../*.pmtiles
├── global-tidal-marshes-2020/                # Global 10m Tidal Marshes (raster PMTiles)
│   ├── collection.json
│   ├── styles/default.json                   # Exposes pmtiles://../global-tidal-marshes-2020.pmtiles
│   └── global-tidal-marshes-2020.pmtiles
└── protomaps-basemap-z13/                    # Self-hosted Protomaps vector basemap (Light & Dark styles)
    ├── catalog.json
    ├── styles/white.json
    ├── styles/black.json
    └── .../*.pmtiles
```

### STAC Discovery Rules in `PortolanCatalogService`

- **User-facing layer mapping:** Collection `id` or `gmw:layer_id` maps to:
  - `mangroveExtent` (`gmw-v4112`, `mangrove-extent`)
  - `mangroveExtent2020` (`gmw-v4023-2020`, `mangrove-extent-2020`)
  - `mangroveChange` (`gmw-v4112-change`, `mangrove-net-change`)
  - `deforestationAlerts` (`gmw-disturbance-alerts`, `deforestation-alerts`)
  - `monthlyMosaics` (`monthly-mosaics`)
  - `tidalMarshes` (`global-tidal-marshes-2020`, `tidal-marshes`)
- **Internal / basemap collections:**
  - `gmw-v4112-stable` → populates `PortolanCatalog.stableMangrovesAsset` (used internally by GPU Change Animation, not shown as a separate layer toggle).
  - `protomaps-basemap-z13` → populates `PortolanCatalog.protomapsBasemap` (Light/Dark vector basemap PMTiles + style JSONs).
- **Style-based PMTiles resolution:** When a collection's `assets` do not directly list a `.pmtiles` file, `PortolanCatalogService` inspects `assets["style-default"]` (`styles/default.json`) and resolves relative `pmtiles://../...` source URLs, `type` (`vector` vs `raster`), and `source-layer`.
- **Legacy upgrade safety:** `PortolanCatalog.fromJson` silently skips unknown/removed `layerId` keys in cached on-disk JSON.

---

## 3. Bundled Offline SQLite Database (`assets/sample_data/gmw_stats.sqlite`)

Country statistics are pre-computed from the global GMW v4.1.12 spreadsheets, country boundaries GPKG, and disturbance alerts GeoParquet via `tool/build_gmw_stats_db.py` and bundled directly in the app (`11 MB`, read via `sqlite3` on Android/iOS and `sqlite3.wasm` on Web):

```sql
CREATE TABLE metadata (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

CREATE TABLE aois (
  id                    TEXT PRIMARY KEY,
  name                  TEXT NOT NULL,
  category              TEXT NOT NULL,     -- 'Country'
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

CREATE TABLE extent_stats (
  aoi_id       TEXT NOT NULL REFERENCES aois(id),
  year         INTEGER NOT NULL,           -- 1985..2025
  resolution_m INTEGER NOT NULL,           -- 30 or 10
  area_ha      REAL NOT NULL,
  lower95_ha   REAL,
  upper95_ha   REAL,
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

CREATE TABLE alert_monthly_counts (
  aoi_id TEXT NOT NULL REFERENCES aois(id),
  year   INTEGER NOT NULL,
  month  INTEGER NOT NULL,
  count  INTEGER NOT NULL,
  PRIMARY KEY (aoi_id, year, month)
);
```

See [tool/build_gmw_stats_db.py](file:///home/lammert/Dev/gmw-mobile/tool/build_gmw_stats_db.py) for the full DuckDB/Python build pipeline.
