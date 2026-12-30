#!/usr/bin/env python3
"""Adds/refreshes aggregated GLOBAL rows in assets/sample_data/gmw_stats.sqlite.

Aggregates extent_stats, net_change_stats, alert_monthly_counts, and alert_stats
across all country AOIs (aoi_id != 'GLOBAL').

Note on 95% CI: In GMW v4.1.12, every country's lower95_ha and upper95_ha are
derived using the same global multiplicative accuracy-correction factors
(~0.93270x and ~1.09600x), so summing lower95_ha and upper95_ha across all
countries preserves the exact global 95% confidence interval.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sqlite3

DEFAULT_DB = (
    Path(__file__).resolve().parent.parent
    / "assets"
    / "sample_data"
    / "gmw_stats.sqlite"
)
UPDATED_AT = "2026-12-30T14:00:00Z"


def populate_global_stats(db_path: Path) -> None:
    conn = sqlite3.connect(db_path)
    cur = conn.cursor()

    # Remove any previous GLOBAL rows so re-running is idempotent.
    for table in (
        "extent_stats",
        "net_change_stats",
        "alert_monthly_counts",
        "alert_stats",
        "age_loss_stats",
    ):
        cur.execute(f"DELETE FROM {table} WHERE aoi_id = 'GLOBAL'")
    cur.execute("DELETE FROM aois WHERE id = 'GLOBAL'")

    # 1. Insert GLOBAL AOI row
    cur.execute(
        """
        INSERT INTO aois (
          id, name, category, iso3,
          lon, lat, min_lon, min_lat, max_lon, max_lat,
          mangrove_min_lon, mangrove_min_lat, mangrove_max_lon, mangrove_max_lat,
          default_zoom, biodiversity_subtitle, species_count, updated_at
        ) VALUES (
          'GLOBAL', 'Global', 'Global', 'GLOBAL',
          15.0, 0.0, -180.0, -39.0, 180.0, 35.0,
          NULL, NULL, NULL, NULL,
          2.0, 'Global Synthesis · GMW v4.1.12', 0, ?
        )
        """,
        (UPDATED_AT,),
    )

    # 2. Aggregate extent_stats across all countries per (year, resolution_m)
    extent_rows = cur.execute(
        """
        SELECT year,
               resolution_m,
               SUM(area_ha) AS area_ha,
               CASE WHEN COUNT(lower95_ha) > 0 THEN SUM(lower95_ha) ELSE NULL END AS lower95_ha,
               CASE WHEN COUNT(upper95_ha) > 0 THEN SUM(upper95_ha) ELSE NULL END AS upper95_ha
        FROM extent_stats
        WHERE aoi_id != 'GLOBAL'
        GROUP BY year, resolution_m
        ORDER BY resolution_m, year
        """
    ).fetchall()

    base_1985_by_res: dict[int, float] = {
        res: area for yr, res, area, _, _ in extent_rows if yr == 1985
    }
    cur.executemany(
        """
        INSERT INTO extent_stats (
          aoi_id, year, resolution_m, area_ha, delta_pct, lower95_ha, upper95_ha
        ) VALUES ('GLOBAL', ?, ?, ?, ?, ?, ?)
        """,
        [
            (
                yr,
                res,
                round(area, 4),
                round(
                    ((area - base_1985_by_res[res]) / base_1985_by_res[res])
                    * 100.0,
                    2,
                )
                if res in base_1985_by_res and base_1985_by_res[res] > 0
                else 0.0,
                round(lo, 4) if lo is not None else None,
                round(hi, 4) if hi is not None else None,
            )
            for yr, res, area, lo, hi in extent_rows
        ],
    )

    # 3. Aggregate net_change_stats per (start_year, end_year)
    cur.execute(
        """
        INSERT INTO net_change_stats (
          aoi_id, start_year, end_year,
          net_change_ha, gain_ha, loss_ha,
          gain_lower95_ha, gain_upper95_ha,
          loss_lower95_ha, loss_upper95_ha
        )
        SELECT 'GLOBAL',
               start_year,
               end_year,
               ROUND(SUM(net_change_ha), 4),
               ROUND(SUM(gain_ha), 4),
               ROUND(SUM(loss_ha), 4),
               CASE WHEN COUNT(gain_lower95_ha) > 0 THEN ROUND(SUM(gain_lower95_ha), 4) ELSE NULL END,
               CASE WHEN COUNT(gain_upper95_ha) > 0 THEN ROUND(SUM(gain_upper95_ha), 4) ELSE NULL END,
               CASE WHEN COUNT(loss_lower95_ha) > 0 THEN ROUND(SUM(loss_lower95_ha), 4) ELSE NULL END,
               CASE WHEN COUNT(loss_upper95_ha) > 0 THEN ROUND(SUM(loss_upper95_ha), 4) ELSE NULL END
        FROM net_change_stats
        WHERE aoi_id != 'GLOBAL'
        GROUP BY start_year, end_year
        """
    )

    # 4. Aggregate alert_monthly_counts per (year, month)
    cur.execute(
        """
        INSERT INTO alert_monthly_counts (
          aoi_id, year, month, alert_count,
          age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m
        )
        SELECT 'GLOBAL',
               year,
               month,
               SUM(alert_count),
               SUM(age_gt_24m),
               SUM(age_12_24m),
               SUM(age_6_12m),
               SUM(age_3_6m),
               SUM(age_lt_3m)
        FROM alert_monthly_counts
        WHERE aoi_id != 'GLOBAL'
        GROUP BY year, month
        """
    )

    # 5. Aggregate alert_stats per (ref_month, target_month)
    cur.execute(
        """
        INSERT INTO alert_stats (
          aoi_id, ref_month, target_month, total_alerts,
          age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m
        )
        SELECT 'GLOBAL',
               ref_month,
               target_month,
               SUM(total_alerts),
               SUM(age_gt_24m),
               SUM(age_12_24m),
               SUM(age_6_12m),
               SUM(age_3_6m),
               SUM(age_lt_3m)
        FROM alert_stats
        WHERE aoi_id != 'GLOBAL'
        GROUP BY ref_month, target_month
        """
    )

    cur.execute(
        "INSERT OR REPLACE INTO metadata (key, value) VALUES ('updated_at', ?)",
        (UPDATED_AT,),
    )
    conn.commit()
    cur.execute("ANALYZE")
    cur.execute("VACUUM")

    # Print validation summary
    print("=== GLOBAL Extent (30m) ===")
    for yr in (1985, 1995, 2005, 2015, 2020, 2025):
        r = cur.execute(
            "SELECT area_ha, delta_pct, lower95_ha, upper95_ha FROM extent_stats "
            "WHERE aoi_id='GLOBAL' AND year=? AND resolution_m=30",
            (yr,),
        ).fetchone()
        if r:
            print(
                f"  {yr}: {r[0]:,.1f} ha (delta {r[1]:+.2f}% vs 1985) | "
                f"95% CI: {r[2]:,.1f} – {r[3]:,.1f} ha"
            )

    print("=== GLOBAL Net Change ===")
    for s, e in ((1985, 2025), (2000, 2025), (2015, 2025)):
        r = cur.execute(
            "SELECT net_change_ha, gain_ha, loss_ha FROM net_change_stats "
            "WHERE aoi_id='GLOBAL' AND start_year=? AND end_year=?",
            (s, e),
        ).fetchone()
        if r:
            print(
                f"  {s}–{e}: net {r[0]:+,.1f} ha | gain {r[1]:+,.1f} ha | loss {r[2]:,.1f} ha"
            )

    alerts = cur.execute(
        "SELECT COUNT(*), SUM(alert_count) FROM alert_monthly_counts WHERE aoi_id='GLOBAL'"
    ).fetchone()
    print(f"=== GLOBAL Alerts ===\n  months={alerts[0]}, total_alerts={alerts[1]:,}")

    conn.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, default=DEFAULT_DB)
    args = parser.parse_args()
    populate_global_stats(args.db)


if __name__ == "__main__":
    main()
