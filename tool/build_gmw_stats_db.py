#!/usr/bin/env python3
"""Builds gmw_stats.sqlite from official GMW v4.1.12 corrected-area country stats.

Uses only the Python standard library (zipfile, xml.etree.ElementTree, sqlite3)
to parse the Excel workbooks in `GMW v4.1.12 Stats` and produce a compact SQLite
database matching `docs/PORTOLAN_S3_CONTRACT.md`.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sqlite3
import xml.etree.ElementTree as ET
import zipfile

XLSX_NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
REL_ATTR = (
    "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"
)

DEFAULT_INPUT_DIR = Path("/home/lammert/Dev/GMW-CNF/GMW v4.1.12 Stats")
DEFAULT_ALERTS_PARQUET = Path(
    "/home/lammert/Dev/GMW-CNF/PortolanData/gmw-disturbance-alerts/gmw_disturbance_alerts.parquet"
)
DEFAULT_BOUNDARIES_GPKG = Path(
    "/home/lammert/Dev/GMW-CNF/gmw_openstreetmap_country_boundaries_20260728.gpkg"
)
DEFAULT_OUTPUT_DB = (
    Path(__file__).resolve().parent.parent
    / "assets"
    / "sample_data"
    / "gmw_stats.sqlite"
)
DEFAULT_COUNTRIES = ("ALL",)
UPDATED_AT = "2026-12-18T12:00:00Z"

EXTENT_XLSX_NAME = (
    "gmw_v4_timeseries_4112_gmw_country_stats_corr_area_formatted.xlsx"
)
CHANGE_DIR_NAME = "gmw_mng_chng_stats_v4112_corrected"

# (lon, lat, min_lon, min_lat, max_lon, max_lat, default_zoom, subtitle, species_count)
COUNTRY_GEO: dict[
    str, tuple[float, float, float, float, float, float, float, str, int]
] = {
    "IDN": (
        113.92,
        -1.25,
        95.0,
        -11.0,
        141.0,
        6.0,
        5.0,
        "National Synthesis · GMW v4.1.12",
        48,
    ),
    "MOZ": (
        35.53,
        -18.67,
        32.5,
        -26.9,
        40.9,
        -10.5,
        5.5,
        "National Synthesis · GMW v4.1.12",
        9,
    ),
    "THA": (
        100.50,
        10.50,
        97.3,
        5.6,
        103.0,
        14.2,
        6.2,
        "National Synthesis · GMW v4.1.12",
        35,
    ),
    "BGD": (
        89.80,
        22.10,
        88.8,
        20.7,
        92.4,
        23.0,
        7.5,
        "National Synthesis · GMW v4.1.12",
        24,
    ),
    "GNB": (
        -15.55,
        11.80,
        -16.8,
        10.8,
        -14.7,
        12.6,
        8.2,
        "National Synthesis · GMW v4.1.12",
        6,
    ),
    "SEN": (
        -16.45,
        13.65,
        -17.5,
        12.3,
        -15.6,
        16.1,
        7.5,
        "National Synthesis · GMW v4.1.12",
        6,
    ),
    "ECU": (
        -79.95,
        -1.55,
        -81.1,
        -3.5,
        -78.6,
        1.5,
        7.2,
        "National Synthesis · GMW v4.1.12",
        8,
    ),
    # Antimeridian-crossing / wide-territory curated overrides
    "FJI": (
        178.0,
        -17.8,
        176.8,
        -19.2,
        179.9,
        -16.1,
        7.2,
        "National Synthesis · GMW v4.1.12",
        0,
    ),
    "KIR": (
        173.0,
        1.4,
        172.6,
        -1.6,
        176.9,
        3.4,
        6.5,
        "National Synthesis · GMW v4.1.12",
        0,
    ),
    "NZL": (
        174.5,
        -36.2,
        172.6,
        -38.2,
        177.8,
        -34.4,
        6.8,
        "National Synthesis · GMW v4.1.12",
        0,
    ),
    "TUV": (
        179.2,
        -8.5,
        176.0,
        -10.8,
        179.9,
        -5.6,
        7.0,
        "National Synthesis · GMW v4.1.12",
        0,
    ),
    "USA": (
        -81.5,
        25.8,
        -97.5,
        24.4,
        -80.0,
        30.5,
        5.8,
        "National Synthesis · GMW v4.1.12",
        0,
    ),
}


def _zoom_for_span(span_deg: float) -> float:
    if span_deg <= 0.6:
        return 10.0
    if span_deg <= 1.5:
        return 8.8
    if span_deg <= 3.5:
        return 7.8
    if span_deg <= 7.0:
        return 6.8
    if span_deg <= 14.0:
        return 5.8
    if span_deg <= 28.0:
        return 5.0
    return 4.5


def compute_country_geometries(
    boundaries_gpkg: Path,
    countries: list[str],
) -> dict[str, tuple[float, float, float, float, float, float, float, str, int]]:
    """Computes (lon, lat, min_lon, min_lat, max_lon, max_lat, zoom, subtitle, species)
    for all requested countries from the GMW boundaries GeoPackage via DuckDB Spatial.
    """
    import duckdb  # type: ignore[import-not-found]

    con = duckdb.connect()
    con.execute("INSTALL spatial; LOAD spatial;")
    iso_list_sql = ", ".join(f"'{c}'" for c in countries)
    rows = con.execute(
        f"""
        WITH raw_parts AS (
          SELECT gmw_allocation AS iso3,
                 UNNEST(ST_Dump(geom)).geom AS part_geom
          FROM ST_Read('{boundaries_gpkg.as_posix()}')
          WHERE gmw_allocation IN ({iso_list_sql})
        ),
        ranked_parts AS (
          SELECT iso3,
                 ST_XMin(part_geom) AS p_xmin,
                 ST_YMin(part_geom) AS p_ymin,
                 ST_XMax(part_geom) AS p_xmax,
                 ST_YMax(part_geom) AS p_ymax,
                 ST_X(ST_Centroid(part_geom)) AS p_cx,
                 ST_Y(ST_Centroid(part_geom)) AS p_cy,
                 ROW_NUMBER() OVER (PARTITION BY iso3 ORDER BY ST_Area(part_geom) DESC) AS rn
          FROM raw_parts
        ),
        overall AS (
          SELECT gmw_allocation AS iso3,
                 MIN(ST_XMin(geom)) AS xmin,
                 MIN(ST_YMin(geom)) AS ymin,
                 MAX(ST_XMax(geom)) AS xmax,
                 MAX(ST_YMax(geom)) AS ymax
          FROM ST_Read('{boundaries_gpkg.as_posix()}')
          WHERE gmw_allocation IN ({iso_list_sql})
          GROUP BY gmw_allocation
        )
        SELECT o.iso3,
               o.xmin, o.ymin, o.xmax, o.ymax,
               p.p_xmin, p.p_ymin, p.p_xmax, p.p_ymax,
               p.p_cx, p.p_cy
        FROM overall o
        JOIN ranked_parts p ON o.iso3 = p.iso3 AND p.rn = 1
        """
    ).fetchall()
    con.close()

    geo_map: dict[
        str, tuple[float, float, float, float, float, float, float, str, int]
    ] = {}
    for (
        iso,
        xmin,
        ymin,
        xmax,
        ymax,
        p_xmin,
        p_ymin,
        p_xmax,
        p_ymax,
        p_cx,
        p_cy,
    ) in rows:
        if iso in COUNTRY_GEO:
            geo_map[iso] = COUNTRY_GEO[iso]
            continue
        # Guard against overseas territories / antimeridian spans > 50 degrees
        if (xmax - xmin) > 50.0:
            use_xmin, use_ymin, use_xmax, use_ymax = (
                p_xmin,
                p_ymin,
                p_xmax,
                p_ymax,
            )
        else:
            use_xmin, use_ymin, use_xmax, use_ymax = xmin, ymin, xmax, ymax
        use_xmin = max(-180.0, min(180.0, float(use_xmin)))
        use_xmax = max(-180.0, min(180.0, float(use_xmax)))
        use_ymin = max(-85.0, min(85.0, float(use_ymin)))
        use_ymax = max(-85.0, min(85.0, float(use_ymax)))
        cx = round(max(-180.0, min(180.0, float(p_cx))), 4)
        cy = round(max(-85.0, min(85.0, float(p_cy))), 4)
        span = max(abs(use_xmax - use_xmin), abs(use_ymax - use_ymin))
        zoom = _zoom_for_span(span)
        geo_map[iso] = (
            cx,
            cy,
            round(use_xmin, 4),
            round(use_ymin, 4),
            round(use_xmax, 4),
            round(use_ymax, 4),
            zoom,
            "National Synthesis · GMW v4.1.12",
            0,
        )
    return geo_map


def _col_ref_to_index(cell_ref: str) -> int:
    idx = 0
    for ch in cell_ref:
        if ch.isalpha():
            idx = idx * 26 + (ord(ch.upper()) - ord("A") + 1)
        else:
            break
    return idx - 1


def read_xlsx_sheets(path: Path) -> dict[str, list[list[str]]]:
    """Reads all worksheets in an `.xlsx` workbook into 2D string grids."""
    with zipfile.ZipFile(path, "r") as zf:
        wb = ET.fromstring(zf.read("xl/workbook.xml"))
        rels = ET.fromstring(zf.read("xl/_rels/workbook.xml.rels"))
        rel_map = {r.attrib["Id"]: r.attrib["Target"] for r in rels}

        shared_strings: list[str] = []
        if "xl/sharedStrings.xml" in zf.namelist():
            sst = ET.fromstring(zf.read("xl/sharedStrings.xml"))
            t_tag = f"{{{XLSX_NS['m']}}}t"
            for si in sst.findall("m:si", XLSX_NS):
                shared_strings.append(
                    "".join(t.text or "" for t in si.iter(t_tag))
                )

        t_tag = f"{{{XLSX_NS['m']}}}t"
        sheets: dict[str, list[list[str]]] = {}
        for sheet_el in wb.findall(".//m:sheet", XLSX_NS):
            name = sheet_el.attrib["name"]
            rid = sheet_el.attrib[REL_ATTR]
            target = rel_map[rid].lstrip("/")
            if not target.startswith("xl/"):
                target = "xl/" + target

            root = ET.fromstring(zf.read(target))
            rows: list[list[str]] = []
            for row_el in root.findall(".//m:sheetData/m:row", XLSX_NS):
                row_cells: dict[int, str] = {}
                max_col = -1
                for cell_el in row_el.findall("m:c", XLSX_NS):
                    ref = cell_el.attrib.get("r", "")
                    col_idx = _col_ref_to_index(ref) if ref else (max_col + 1)
                    cell_type = cell_el.attrib.get("t")
                    v_el = cell_el.find("m:v", XLSX_NS)
                    if v_el is None:
                        is_el = cell_el.find("m:is", XLSX_NS)
                        if is_el is not None:
                            val = "".join(
                                x.text or "" for x in is_el.iter(t_tag)
                            )
                        else:
                            val = ""
                    elif cell_type == "s":
                        val = shared_strings[int(v_el.text or "0")]
                    else:
                        val = v_el.text or ""
                    row_cells[col_idx] = val
                    if col_idx > max_col:
                        max_col = col_idx
                if max_col >= 0:
                    rows.append(
                        [row_cells.get(i, "") for i in range(max_col + 1)]
                    )
            sheets[name] = rows
        return sheets


def parse_extent_sheet(
    rows: list[list[str]],
) -> dict[str, tuple[str, dict[int, float]]]:
    """Parses `iso, cnty_name, 1985..2025` rows into `{iso: (name, {year: ha})}`."""
    if not rows:
        raise ValueError("Extent sheet is empty")
    header = rows[0]
    year_cols = [
        (i, int(col.strip()))
        for i, col in enumerate(header)
        if col.strip().isdigit()
    ]
    result: dict[str, tuple[str, dict[int, float]]] = {}
    for row in rows[1:]:
        if len(row) < 2:
            continue
        iso = row[0].strip().upper()
        name = row[1].strip()
        if not iso:
            continue
        values: dict[int, float] = {}
        for col_idx, year in year_cols:
            if col_idx < len(row) and row[col_idx].strip() != "":
                values[year] = float(row[col_idx])
        result[iso] = (name, values)
    return result


def parse_change_matrix(
    rows: list[list[str]],
    *,
    fix_1985_shift: bool = True,
) -> dict[tuple[int, int], float]:
    """Parses a change matrix sheet (`row=start_year, col=end_year`) into `{(s, e): ha}`.

    Upstream GMW v4.1.12 change matrices have a 1-column left shift on row 1985
    (`col[1986]` holds 1985->1987 ... `col[2024]` holds 1985->2025 and `col[2025]`
    duplicates `col[2024]`). When `fix_1985_shift` is True and that exact duplicate
    signature is detected, row 1985 is shifted +1 year and `(1985, 1986)` is omitted.
    """
    if not rows:
        raise ValueError("Change matrix sheet is empty")
    header = rows[0]
    end_cols = [
        (i, int(col.strip()))
        for i, col in enumerate(header)
        if col.strip().isdigit()
    ]
    matrix: dict[tuple[int, int], float] = {}
    for row in rows[1:]:
        if not row or not row[0].strip().isdigit():
            continue
        start_year = int(row[0].strip())
        for col_idx, end_year in end_cols:
            if end_year <= start_year:
                continue
            if col_idx < len(row) and row[col_idx].strip() != "":
                matrix[(start_year, end_year)] = float(row[col_idx])

    if (
        fix_1985_shift
        and (1985, 2024) in matrix
        and (1985, 2025) in matrix
        and abs(matrix[(1985, 2024)] - matrix[(1985, 2025)]) < 1e-9
    ):
        shifted = {
            (s, e): v for (s, e), v in matrix.items() if s != 1985
        }
        for col_year in range(1986, 2025):
            if (1985, col_year) in matrix:
                shifted[(1985, col_year + 1)] = matrix[(1985, col_year)]
        return shifted

    return matrix


def compute_monthly_alert_counts(
    alerts_parquet: Path,
    boundaries_gpkg: Path,
    countries: list[str],
) -> list[tuple[str, int, int, int, int, int, int, int, int]]:
    """Aggregates disturbance alerts by (iso3, year, month) via DuckDB Spatial."""
    import duckdb  # type: ignore[import-not-found]

    con = duckdb.connect()
    con.execute("INSTALL spatial; LOAD spatial;")
    iso_list_sql = ", ".join(f"'{c}'" for c in countries)
    query = f"""
        WITH cntries AS (
          SELECT gmw_allocation AS iso3, geom,
                 ST_XMin(geom) AS xmin, ST_YMin(geom) AS ymin,
                 ST_XMax(geom) AS xmax, ST_YMax(geom) AS ymax
          FROM ST_Read('{boundaries_gpkg.as_posix()}')
          WHERE gmw_allocation IN ({iso_list_sql})
        ),
        pts AS (
          SELECT timezone('UTC', first_obs_date) + INTERVAL '2 hours' AS adj_ts,
                 months_since_alert,
                 bbox.xmin AS px, bbox.ymin AS py, geometry
          FROM read_parquet('{alerts_parquet.as_posix()}')
        )
        SELECT c.iso3,
               CAST(EXTRACT(YEAR FROM p.adj_ts) AS INTEGER) AS yr,
               CAST(EXTRACT(MONTH FROM p.adj_ts) AS INTEGER) AS mo,
               CAST(COUNT(*) AS INTEGER) AS total_alerts,
               CAST(SUM(CASE WHEN p.months_since_alert >= 25 THEN 1 ELSE 0 END) AS INTEGER) AS age_gt_24m,
               CAST(SUM(CASE WHEN p.months_since_alert >= 12 AND p.months_since_alert < 25 THEN 1 ELSE 0 END) AS INTEGER) AS age_12_24m,
               CAST(SUM(CASE WHEN p.months_since_alert >= 6 AND p.months_since_alert < 12 THEN 1 ELSE 0 END) AS INTEGER) AS age_6_12m,
               CAST(SUM(CASE WHEN p.months_since_alert >= 3 AND p.months_since_alert < 6 THEN 1 ELSE 0 END) AS INTEGER) AS age_3_6m,
               CAST(SUM(CASE WHEN p.months_since_alert < 3 THEN 1 ELSE 0 END) AS INTEGER) AS age_lt_3m
        FROM pts p
        JOIN cntries c
          ON p.px >= c.xmin AND p.px <= c.xmax AND p.py >= c.ymin AND p.py <= c.ymax
         AND ST_Intersects(c.geom, p.geometry)
        GROUP BY c.iso3, yr, mo
        ORDER BY c.iso3, yr, mo
    """
    rows = con.execute(query).fetchall()
    con.close()
    return [tuple(r) for r in rows]


def build_database(
    input_dir: Path,
    output_db: Path,
    countries: tuple[str, ...],
    *,
    fix_1985_shift: bool = True,
    alerts_parquet: Path | None = None,
    boundaries_gpkg: Path | None = None,
) -> None:
    extent_xlsx = input_dir / EXTENT_XLSX_NAME
    change_dir = input_dir / CHANGE_DIR_NAME
    if not extent_xlsx.exists():
        raise FileNotFoundError(f"Extent workbook not found: {extent_xlsx}")
    if not change_dir.is_dir():
        raise FileNotFoundError(f"Change stats directory not found: {change_dir}")

    extent_sheets = read_xlsx_sheets(extent_xlsx)
    ext_main = parse_extent_sheet(extent_sheets["Extent"])
    ext_low = parse_extent_sheet(extent_sheets["lower95th"])
    ext_high = parse_extent_sheet(extent_sheets["upper95th"])

    output_db.parent.mkdir(parents=True, exist_ok=True)
    if output_db.exists():
        output_db.unlink()

    conn = sqlite3.connect(output_db)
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
          default_zoom          REAL NOT NULL DEFAULT 6.0,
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
          lower95_ha   REAL,
          upper95_ha   REAL,
          PRIMARY KEY (aoi_id, year, resolution_m)
        );

        CREATE TABLE net_change_stats (
          aoi_id          TEXT NOT NULL REFERENCES aois(id),
          start_year      INTEGER NOT NULL,
          end_year        INTEGER NOT NULL,
          net_change_ha   REAL NOT NULL,
          gain_ha         REAL NOT NULL,
          loss_ha         REAL NOT NULL,
          gain_lower95_ha REAL,
          gain_upper95_ha REAL,
          loss_lower95_ha REAL,
          loss_upper95_ha REAL,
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

        CREATE TABLE alert_monthly_counts (
          aoi_id      TEXT NOT NULL REFERENCES aois(id),
          year        INTEGER NOT NULL,
          month       INTEGER NOT NULL,
          alert_count INTEGER NOT NULL,
          age_gt_24m  INTEGER NOT NULL,
          age_12_24m  INTEGER NOT NULL,
          age_6_12m   INTEGER NOT NULL,
          age_3_6m    INTEGER NOT NULL,
          age_lt_3m   INTEGER NOT NULL,
          PRIMARY KEY (aoi_id, year, month)
        );

        CREATE TABLE age_loss_stats (
          aoi_id                  TEXT PRIMARY KEY REFERENCES aois(id),
          median_age_years        REAL NOT NULL,
          years_since_loss_median REAL NOT NULL
        );
        """
    )

    if not countries or (len(countries) == 1 and countries[0].upper() == "ALL"):
        sorted_countries = sorted(ext_main.keys())
    else:
        sorted_countries = sorted(
            c.strip().upper() for c in countries if c.strip()
        )

    geo_by_iso: dict[
        str, tuple[float, float, float, float, float, float, float, str, int]
    ] = dict(COUNTRY_GEO)
    missing_curated = [c for c in sorted_countries if c not in geo_by_iso]
    if (
        missing_curated
        and boundaries_gpkg is not None
        and boundaries_gpkg.exists()
    ):
        geo_by_iso.update(
            compute_country_geometries(boundaries_gpkg, sorted_countries)
        )

    metadata_rows = [
        ("schema_version", "1"),
        ("portolan_spec", "0.3.0"),
        ("dataset", "GMW v4.1.12 (corrected area)"),
        ("updated_at", UPDATED_AT),
        ("countries", ",".join(sorted_countries)),
        ("country_count", str(len(sorted_countries))),
        ("years", "1985-2025"),
        ("source_extent_file", EXTENT_XLSX_NAME),
        ("source_change_dir", CHANGE_DIR_NAME),
    ]
    if fix_1985_shift:
        metadata_rows.append(
            (
                "note_1985_shift_fix",
                "Corrected upstream 1-column left shift on row 1985 across "
                "gains/losses matrices; (1985, 1986) omitted",
            )
        )
    cur.executemany(
        "INSERT INTO metadata (key, value) VALUES (?, ?)",
        metadata_rows,
    )

    max_discrepancy = 0.0
    total_extent_rows = 0
    total_change_rows = 0

    skipped_change_countries: list[str] = []

    for iso in sorted_countries:
        if iso not in ext_main:
            raise KeyError(f"Country ISO3 {iso} not found in {extent_xlsx.name}")
        if iso not in geo_by_iso:
            raise KeyError(f"Missing geographic bbox metadata for {iso}")

        name, year_areas = ext_main[iso]
        _, year_lows = ext_low[iso]
        _, year_highs = ext_high[iso]
        lon, lat, min_lon, min_lat, max_lon, max_lat, zoom, subtitle, species = (
            geo_by_iso[iso]
        )

        cur.execute(
            """
            INSERT INTO aois (
              id, name, category, iso3, lon, lat,
              min_lon, min_lat, max_lon, max_lat,
              default_zoom, biodiversity_subtitle, species_count, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                iso,
                name,
                "Country",
                iso,
                lon,
                lat,
                min_lon,
                min_lat,
                max_lon,
                max_lat,
                zoom,
                subtitle,
                species,
                UPDATED_AT,
            ),
        )

        area_1985 = year_areas[1985]
        for year in range(1985, 2026):
            if year not in year_areas:
                raise KeyError(f"Missing extent year {year} for {iso}")
            area = year_areas[year]
            delta_pct = (
                round(((area - area_1985) / area_1985) * 100.0, 2)
                if area_1985 > 0
                else 0.0
            )
            cur.execute(
                """
                INSERT INTO extent_stats (
                  aoi_id, year, resolution_m, area_ha, delta_pct,
                  lower95_ha, upper95_ha
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    iso,
                    year,
                    30,
                    round(area, 4),
                    delta_pct,
                    round(year_lows[year], 4) if year in year_lows else None,
                    round(year_highs[year], 4) if year in year_highs else None,
                ),
            )
            total_extent_rows += 1

        gains_xlsx = (
            change_dir / f"{iso}_gains_gmw_v4112_gmw_cntry_def_corr_area.xlsx"
        )
        losses_xlsx = (
            change_dir / f"{iso}_losses_gmw_v4112_gmw_cntry_def_corr_area.xlsx"
        )
        if not gains_xlsx.exists() or not losses_xlsx.exists():
            skipped_change_countries.append(iso)
            continue

        gain_sheets = read_xlsx_sheets(gains_xlsx)
        loss_sheets = read_xlsx_sheets(losses_xlsx)
        gains_main = parse_change_matrix(
            gain_sheets["Extent"], fix_1985_shift=fix_1985_shift
        )
        gains_low = parse_change_matrix(
            gain_sheets["lower95th"], fix_1985_shift=fix_1985_shift
        )
        gains_high = parse_change_matrix(
            gain_sheets["upper95th"], fix_1985_shift=fix_1985_shift
        )
        losses_main = parse_change_matrix(
            loss_sheets["Extent"], fix_1985_shift=fix_1985_shift
        )
        losses_low = parse_change_matrix(
            loss_sheets["lower95th"], fix_1985_shift=fix_1985_shift
        )
        losses_high = parse_change_matrix(
            loss_sheets["upper95th"], fix_1985_shift=fix_1985_shift
        )

        for start_year in range(1985, 2025):
            for end_year in range(start_year + 1, 2026):
                key = (start_year, end_year)
                if fix_1985_shift and key == (1985, 1986):
                    continue
                if key not in gains_main or key not in losses_main:
                    raise KeyError(
                        f"Missing change pair {start_year}->{end_year} for {iso}"
                    )
                gain_val = abs(gains_main[key])
                loss_val = abs(losses_main[key])
                net_val = gain_val - loss_val
                ext_diff = year_areas[end_year] - year_areas[start_year]
                discrepancy = abs(net_val - ext_diff)
                if discrepancy > max_discrepancy:
                    max_discrepancy = discrepancy
                tolerance = max(2.0, 0.001 * max(year_areas[end_year], 1.0))
                if fix_1985_shift and discrepancy > tolerance:
                    raise ValueError(
                        f"Consistency check failed for {iso} {start_year}->{end_year}: "
                        f"gain-loss={net_val:.4f} vs ext_diff={ext_diff:.4f} "
                        f"(tol={tolerance:.2f})"
                    )

                cur.execute(
                    """
                    INSERT INTO net_change_stats (
                      aoi_id, start_year, end_year, net_change_ha, gain_ha, loss_ha,
                      gain_lower95_ha, gain_upper95_ha, loss_lower95_ha, loss_upper95_ha
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        iso,
                        start_year,
                        end_year,
                        round(net_val, 4),
                        round(gain_val, 4),
                        round(-loss_val, 4),
                        round(abs(gains_low[key]), 4)
                        if key in gains_low
                        else None,
                        round(abs(gains_high[key]), 4)
                        if key in gains_high
                        else None,
                        round(abs(losses_low[key]), 4)
                        if key in losses_low
                        else None,
                        round(abs(losses_high[key]), 4)
                        if key in losses_high
                        else None,
                    ),
                )
                total_change_rows += 1

    total_alert_monthly_rows = 0
    if (
        alerts_parquet is not None
        and boundaries_gpkg is not None
        and alerts_parquet.exists()
        and boundaries_gpkg.exists()
    ):
        try:
            monthly_rows = compute_monthly_alert_counts(
                alerts_parquet, boundaries_gpkg, sorted_countries
            )
            cur.executemany(
                """
                INSERT INTO alert_monthly_counts (
                  aoi_id, year, month, alert_count,
                  age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                monthly_rows,
            )
            total_alert_monthly_rows = len(monthly_rows)

            # Populate full-range summary rows in alert_stats for backwards compatibility.
            totals_by_iso: dict[str, list[int]] = {}
            for iso, _yr, _mo, tot, b0, b1, b2, b3, b4 in monthly_rows:
                acc = totals_by_iso.setdefault(iso, [0, 0, 0, 0, 0, 0])
                acc[0] += tot
                acc[1] += b0
                acc[2] += b1
                acc[3] += b2
                acc[4] += b3
                acc[5] += b4
            for iso, acc in totals_by_iso.items():
                cur.execute(
                    """
                    INSERT INTO alert_stats (
                      aoi_id, ref_month, target_month, total_alerts,
                      age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (iso, "Jan 2019", "Oct 2026", *acc),
                )
            cur.execute(
                "INSERT OR REPLACE INTO metadata (key, value) VALUES (?, ?)",
                ("source_alerts_parquet", alerts_parquet.name),
            )
        except ImportError:
            print(
                "Note: duckdb not installed in this Python interpreter; "
                "skipping alert_monthly_counts (run via `uv run --with duckdb python3 ...`)."
            )

    conn.commit()
    conn.execute("VACUUM;")
    conn.execute("ANALYZE;")
    conn.close()

    if skipped_change_countries:
        print(
            "Note: skipped net_change_stats for countries without change workbooks: "
            + ", ".join(skipped_change_countries)
        )
    print(
        f"Built {output_db} ({output_db.stat().st_size:,} bytes): "
        f"{len(sorted_countries)} countries, {total_extent_rows} extent rows, "
        f"{total_change_rows} net_change rows, {total_alert_monthly_rows} alert_monthly rows "
        f"(max |gain-loss - ext_diff| = {max_discrepancy:.4f} ha)"
    )


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Build gmw_stats.sqlite from GMW v4.1.12 corrected-area Excel stats."
    )
    parser.add_argument(
        "--input-dir",
        type=Path,
        default=DEFAULT_INPUT_DIR,
        help="Path to the 'GMW v4.1.12 Stats' directory",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_OUTPUT_DB,
        help="Destination SQLite file path",
    )
    parser.add_argument(
        "--countries",
        type=str,
        default=",".join(DEFAULT_COUNTRIES),
        help="Comma-separated ISO3 country codes",
    )
    parser.add_argument(
        "--no-fix-1985-shift",
        action="store_true",
        help="Ingest row 1985 verbatim without correcting the upstream 1-column left shift",
    )
    parser.add_argument(
        "--alerts-parquet",
        type=Path,
        default=DEFAULT_ALERTS_PARQUET,
        help="Path to gmw_disturbance_alerts.parquet",
    )
    parser.add_argument(
        "--boundaries-gpkg",
        type=Path,
        default=DEFAULT_BOUNDARIES_GPKG,
        help="Path to GMW country boundaries GeoPackage",
    )
    args = parser.parse_args()
    countries = tuple(
        c.strip().upper() for c in args.countries.split(",") if c.strip()
    )
    build_database(
        args.input_dir,
        args.output,
        countries,
        fix_1985_shift=not args.no_fix_1985_shift,
        alerts_parquet=args.alerts_parquet,
        boundaries_gpkg=args.boundaries_gpkg,
    )


if __name__ == "__main__":
    main()
