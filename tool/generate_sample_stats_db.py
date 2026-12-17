#!/usr/bin/env python3
"""Generates assets/sample_data/gmw_stats.sqlite matching docs/PORTOLAN_S3_CONTRACT.md."""

from pathlib import Path
import sqlite3

DB_PATH = Path(__file__).resolve().parent.parent / "assets" / "sample_data" / "gmw_stats.sqlite"

AOIS = [
    # (id, name, category, iso3, lon, lat, min_lon, min_lat, max_lon, max_lat, zoom, bio, species, updated)
    ("sundarbans", "Sundarbans Delta", "Protected Area", "BGD", 89.18, 21.94, 88.95, 21.75, 89.48, 22.15, 10.5, "UNESCO Protected · 4 threatened species", 24, "2026-12-12T00:00:00Z"),
    ("bhitarkanika", "Bhitarkanika Estuary", "Protected Area", "IND", 86.94, 20.71, 86.75, 20.55, 87.15, 20.88, 10.5, "Ramsar Wetland · 3 threatened species", 21, "2026-12-08T00:00:00Z"),
    ("mekong", "Mekong Delta — Ca Mau", "Protected Area", "VNM", 104.88, 8.68, 104.65, 8.50, 105.12, 8.90, 10.0, "Biosphere Reserve · 5 threatened species", 28, "2026-11-29T00:00:00Z"),
    ("indonesia", "Indonesia", "Country", "IDN", 113.92, -1.25, 95.00, -11.00, 141.00, 6.00, 5.0, "National Synthesis · 48 mangrove species", 48, "2026-12-12T00:00:00Z"),
    ("myanmar", "Myanmar", "Country", "MMR", 96.17, 16.84, 92.20, 9.80, 99.60, 21.00, 6.0, "National Synthesis · 34 mangrove species", 34, "2026-12-12T00:00:00Z"),
    ("everglades", "Everglades National Park", "Protected Area", "USA", -80.93, 25.29, -81.30, 25.05, -80.55, 25.60, 10.0, "UNESCO World Heritage · Coastal Everglades", 4, "2026-12-12T00:00:00Z"),
    ("rufiji", "Rufiji Delta", "Protected Area", "TZA", 39.32, -7.88, 39.10, -8.15, 39.55, -7.60, 10.2, "Ramsar Site · Largest East African delta", 9, "2026-12-12T00:00:00Z"),
    ("niger_delta", "Niger Delta", "Protected Area", "NGA", 6.28, 4.78, 5.20, 4.25, 7.60, 5.40, 8.5, "West African Coastal Mangrove Complex", 7, "2026-12-12T00:00:00Z"),
]

# Base 2025 30m extent (ha), 2020 delta (%), 2015-2025 (net, gain, loss), alerts (gt24, 12-24, 6-12, 3-6, lt3), (median_age, years_since_loss)
BASE_METRICS = {
    "sundarbans": (14280.0, 1.2, (168.4, 412.0, -243.6), (4, 3, 4, 2, 1), (28.0, 9.5)),
    "bhitarkanika": (19840.0, 0.8, (94.2, 188.5, -94.3), (2, 1, 2, 1, 0), (31.5, 11.0)),
    "mekong": (63420.0, -0.6, (-112.0, 210.0, -322.0), (6, 5, 5, 3, 2), (22.0, 7.2)),
    "indonesia": (2943120.0, -1.4, (-4210.0, 12480.0, -16690.0), (92, 74, 68, 49, 29), (26.4, 8.8)),
    "myanmar": (492650.0, -2.1, (-1420.0, 2810.0, -4230.0), (28, 22, 19, 12, 8), (24.1, 6.9)),
    "everglades": (144620.0, 0.4, (310.5, 890.0, -579.5), (3, 2, 2, 1, 0), (34.2, 14.0)),
    "rufiji": (48120.0, -0.3, (-84.6, 195.4, -280.0), (5, 4, 3, 2, 1), (27.8, 10.1)),
    "niger_delta": (738400.0, -1.8, (-2180.0, 3940.0, -6120.0), (41, 33, 29, 18, 11), (23.5, 7.6)),
}

YEAR_FACTORS = {
    1985: 0.94,
    2000: 0.96,
    2010: 0.975,
    2015: 0.985,
    2020: 0.988,
    2024: 0.996,
    2025: 1.000,
}

ALERT_PERIODS = [
    ("Jan 2026", "Oct 2026", 1.0),
    ("Jan 2026", "Sep 2026", 0.86),
    ("Jan 2026", "Jun 2026", 0.65),
    ("Oct 2025", "Oct 2026", 1.22),
    ("Oct 2025", "Sep 2026", 1.08),
    ("Jan 2025", "Oct 2026", 1.50),
]


def main() -> None:
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    if DB_PATH.exists():
        DB_PATH.unlink()

    conn = sqlite3.connect(DB_PATH)
    cur = conn.cursor()

    cur.executescript(
        """
        CREATE TABLE metadata (
          key   TEXT PRIMARY KEY,
          value TEXT NOT NULL
        );

        CREATE TABLE aois (
          id                    TEXT PRIMARY KEY,
          name                  TEXT NOT NULL,
          category              TEXT NOT NULL,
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
          resolution_m INTEGER NOT NULL,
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
          ref_month     TEXT NOT NULL,
          target_month  TEXT NOT NULL,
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
        """
    )

    cur.executemany(
        "INSERT INTO metadata (key, value) VALUES (?, ?)",
        [
            ("schema_version", "1"),
            ("portolan_spec", "0.3.0"),
            ("updated_at", "2026-12-12T00:00:00Z"),
            ("source_geoparquet", "stats/gmw_stats.parquet"),
        ],
    )

    cur.executemany(
        """
        INSERT INTO aois (
          id, name, category, iso3, lon, lat,
          min_lon, min_lat, max_lon, max_lat,
          default_zoom, biodiversity_subtitle, species_count, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        AOIS,
    )

    for aoi_id, (base_ha, delta_pct, (net_ha, gain_ha, loss_ha), buckets, (med_age, med_loss)) in BASE_METRICS.items():
        # Extent stats (30m across years + 10m in 2020)
        for year, factor in YEAR_FACTORS.items():
            area = round(base_ha * factor, 1)
            cur.execute(
                "INSERT INTO extent_stats (aoi_id, year, resolution_m, area_ha, delta_pct) VALUES (?, ?, ?, ?, ?)",
                (aoi_id, year, 30, area, delta_pct if year == 2025 else round(delta_pct * factor, 1)),
            )
        cur.execute(
            "INSERT INTO extent_stats (aoi_id, year, resolution_m, area_ha, delta_pct) VALUES (?, ?, ?, ?, ?)",
            (aoi_id, 2020, 10, round(base_ha * 1.015, 1), 0.0),
        )

        # Net change stats across start/end year pairs
        for start_y in (1985, 2000, 2015, 2020):
            for end_y in (2020, 2024, 2025):
                if end_y <= start_y:
                    continue
                span_scale = (end_y - start_y) / 10.0
                g = round(gain_ha * span_scale, 1)
                l = round(loss_ha * span_scale, 1)
                n = round(g + l, 1)
                if start_y == 2015 and end_y == 2025:
                    n, g, l = net_ha, gain_ha, loss_ha
                cur.execute(
                    "INSERT INTO net_change_stats (aoi_id, start_year, end_year, net_change_ha, gain_ha, loss_ha) VALUES (?, ?, ?, ?, ?, ?)",
                    (aoi_id, start_y, end_y, n, g, l),
                )

        # Alert stats across period selections
        for ref_m, target_m, scale in ALERT_PERIODS:
            scaled = [max(0, round(v * scale)) for v in buckets]
            if ref_m == "Jan 2026" and target_m == "Oct 2026":
                scaled = list(buckets)
            cur.execute(
                """
                INSERT INTO alert_stats (
                  aoi_id, ref_month, target_month, total_alerts,
                  age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (aoi_id, ref_m, target_m, sum(scaled), *scaled),
            )

        # Age & years since loss stats
        cur.execute(
            "INSERT INTO age_loss_stats (aoi_id, median_age_years, years_since_loss_median) VALUES (?, ?, ?)",
            (aoi_id, med_age, med_loss),
        )

    conn.commit()
    conn.close()
    print(f"Generated {DB_PATH} ({DB_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
