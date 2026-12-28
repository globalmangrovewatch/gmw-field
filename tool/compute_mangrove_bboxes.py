#!/usr/bin/env python3
"""Compute 2025 coastal mangrove extent bounding boxes per country ISO3 from
the Portolan SDI GMW v4.1.12 GeoParquet and store them in
`assets/sample_data/gmw_stats.sqlite`.

Usage:
    uv run --with duckdb python3 tool/compute_mangrove_bboxes.py
"""

from __future__ import annotations

import sqlite3
from pathlib import Path

import duckdb

PARQUET_URL = (
    "https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/"
    "PortolanData/gmw-v4112/year=2025/"
    "gmw_v4112_2025_mng_ext_cntry_info_vec.parquet"
)
SQLITE_PATH = Path(__file__).resolve().parent.parent / "assets" / "sample_data" / "gmw_stats.sqlite"
UPDATED_AT = "2026-12-28T18:00:00Z"
BBOX_SOURCE = "GMW v4.1.12 (2025)"

NEW_COLUMNS = (
    ("mangrove_min_lon", "REAL"),
    ("mangrove_min_lat", "REAL"),
    ("mangrove_max_lon", "REAL"),
    ("mangrove_max_lat", "REAL"),
)


def normalize_lon(lon: float) -> float:
    """Normalize a longitude in [0, 360) back into [-180, 180]."""
    return lon - 360.0 if lon > 180.0 else lon


def resolve_bbox(
    min_lon: float,
    min_lat: float,
    max_lon: float,
    max_lat: float,
    w_min_lon: float,
    w_max_lon: float,
) -> tuple[float, float, float, float, bool]:
    """Return (west, south, east, north, crosses_antimeridian)."""
    direct_span = max_lon - min_lon
    wrapped_span = w_max_lon - w_min_lon
    if wrapped_span < direct_span - 1e-6:
        west = normalize_lon(w_min_lon)
        east = normalize_lon(w_max_lon)
        return (
            round(west, 6),
            round(min_lat, 6),
            round(east, 6),
            round(max_lat, 6),
            True,
        )
    return (
        round(min_lon, 6),
        round(min_lat, 6),
        round(max_lon, 6),
        round(max_lat, 6),
        False,
    )


def bbox_center(west: float, south: float, east: float, north: float) -> tuple[float, float]:
    """Return (lon, lat) center, handling antimeridian-crossing bboxes."""
    if west > east:
        raw_lon = (west + (east + 360.0)) / 2.0
        lon = normalize_lon(raw_lon)
    else:
        lon = (west + east) / 2.0
    return (lon, (south + north) / 2.0)


def main() -> None:
    print(f"Querying 2025 mangrove bboxes from:\n  {PARQUET_URL}")
    ddb = duckdb.connect()
    ddb.execute("INSTALL httpfs; LOAD httpfs;")
    rows = ddb.execute(
        f"""
        SELECT
            cntry_iso3,
            COUNT(*) AS n_feat,
            MIN(bbox.xmin) AS min_lon,
            MIN(bbox.ymin) AS min_lat,
            MAX(bbox.xmax) AS max_lon,
            MAX(bbox.ymax) AS max_lat,
            MIN(CASE WHEN bbox.xmin < 0 THEN bbox.xmin + 360.0 ELSE bbox.xmin END) AS w_min_lon,
            MAX(CASE WHEN bbox.xmax < 0 THEN bbox.xmax + 360.0 ELSE bbox.xmax END) AS w_max_lon
        FROM read_parquet('{PARQUET_URL}')
        GROUP BY cntry_iso3
        ORDER BY cntry_iso3
        """
    ).fetchall()
    ddb.close()

    by_iso: dict[str, tuple[int, float, float, float, float, bool]] = {}
    antimeridian: list[tuple[str, float, float, float]] = []
    for iso3, n_feat, min_lon, min_lat, max_lon, max_lat, w_min_lon, w_max_lon in rows:
        west, south, east, north, crosses = resolve_bbox(
            min_lon, min_lat, max_lon, max_lat, w_min_lon, w_max_lon
        )
        by_iso[iso3] = (n_feat, west, south, east, north, crosses)
        if crosses:
            antimeridian.append((iso3, west, east, (east + 360.0) - west))

    print(f"Aggregated {len(by_iso)} countries from 2025 GeoParquet.")

    con = sqlite3.connect(SQLITE_PATH)
    try:
        existing_cols = {row[1] for row in con.execute("PRAGMA table_info(aois)")}
        for col_name, col_type in NEW_COLUMNS:
            if col_name not in existing_cols:
                con.execute(f"ALTER TABLE aois ADD COLUMN {col_name} {col_type}")

        aois = con.execute(
            "SELECT id, name, iso3, lon, lat FROM aois ORDER BY id"
        ).fetchall()

        matched = 0
        unmatched: list[tuple[str, str]] = []
        samples: dict[str, tuple[str, float, float, float, float, int]] = {}

        for aoi_id, name, iso3, old_lon, old_lat in aois:
            key = iso3 or aoi_id
            entry = by_iso.get(key)
            if entry is None:
                unmatched.append((aoi_id, name))
                continue
            n_feat, west, south, east, north, _ = entry
            con.execute(
                """
                UPDATE aois
                SET mangrove_min_lon = ?,
                    mangrove_min_lat = ?,
                    mangrove_max_lon = ?,
                    mangrove_max_lat = ?
                WHERE id = ?
                """,
                (west, south, east, north, aoi_id),
            )
            matched += 1
            if key in {"AGO", "BRA", "IDN", "AUS", "BGD", "BLZ", "FJI"}:
                new_lon, new_lat = bbox_center(west, south, east, north)
                samples[key] = (name, old_lon, old_lat, new_lon, new_lat, n_feat)

        con.execute(
            "INSERT OR REPLACE INTO metadata (key, value) VALUES (?, ?)",
            ("updated_at", UPDATED_AT),
        )
        con.execute(
            "INSERT OR REPLACE INTO metadata (key, value) VALUES (?, ?)",
            ("mangrove_bbox_source", BBOX_SOURCE),
        )
        con.commit()
        con.execute("ANALYZE")
        con.execute("VACUUM")
    finally:
        con.close()

    print(f"\nUpdated {SQLITE_PATH}:")
    print(f"  Total countries in aois: {len(aois)}")
    print(f"  Matched mangrove bboxes: {matched}")
    print(f"  Unmatched (left NULL):   {len(unmatched)}")
    if unmatched:
        print(f"    {unmatched}")
    print(f"  Antimeridian-crossing:   {len(antimeridian)}")
    for iso3, west, east, span in antimeridian:
        print(f"    {iso3}: west={west:.4f}, east={east:.4f} (wrapped span={span:.2f}°)")

    print("\nSample before -> after centers:")
    for key in ["AGO", "BRA", "IDN", "AUS", "BGD", "BLZ", "FJI"]:
        if key in samples:
            name, old_lon, old_lat, new_lon, new_lat, n_feat = samples[key]
            print(
                f"  {key} ({name}, {n_feat:,} feat): "
                f"({old_lat:.3f}, {old_lon:.3f}) -> ({new_lat:.3f}, {new_lon:.3f})"
            )


if __name__ == "__main__":
    main()
