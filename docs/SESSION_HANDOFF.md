# Global Mangrove Watch Mobile — Session Handoff

**Last updated:** 2026-12-17 02:19 CET
**Workspace:** `/home/lammert/Dev/gmw-mobile`
**Status:** Live AWS S3 Portolan SDI v0.3.0 streaming + real 7-country GMW v4.1.12 SQLite stats (extent, gross gain/loss/net change, and monthly disturbance alerts) complete and verified on Android Emulator.

---

## Completed Milestones

### Live AWS S3 Portolan SDI v0.3.0 Integration
- Default catalog URL: `https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json`
- **Live Global Vector PMTiles Streaming:**
  - `gmw-v4112` (30m Mangrove Extent, all 41 annual archives `1985–2025`): live year switching works online even when a local 2025 offline pack exists on disk; falls back cleanly to local packs in Airplane Mode.
  - `gmw-v4023-2020` (10m Mangrove Extent 2020).
  - `gmw-disturbance-alerts` (Sentinel-2 disturbance alerts): styled via `months_since_alert` 5-bucket color ramp, live map filtering by selected Start Date → End Date, dynamic min/max months from STAC `extent.temporal.interval` (`Jan 2019 – Oct 2026`, offline fallback `Jan 2020 – Oct 2026`), **Start Date / End Date** pickers preventing `End Date < Start Date`.
- **Separated Online Basemap:** Free, zero-API-key raster basemaps (ESRI World Imagery, CARTO Positron, CARTO Dark Matter) rendered strictly below GMW overlays when online and omitted completely in Airplane Mode.
- **On-Device HTTP `Range` PMTiles Bbox Extraction:** Verified extracting compact local `.pmtiles` archives (`z2–z12`) directly from global S3 archives and rendering completely offline in Airplane Mode.

### Real GMW v4.1.12 SQLite Stats (`assets/sample_data/gmw_stats.sqlite`, 684 KB)
- Built via `tool/build_gmw_stats_db.py` (`uv run --with duckdb python3 tool/build_gmw_stats_db.py`) for 7 countries (**Bangladesh, Ecuador, Guinea-Bissau, Indonesia, Mozambique, Senegal, Thailand**; no protected areas):
  - **287 extent rows** (all 41 years `1985–2025` + `lower95_ha` / `upper95_ha` 95% CI + `%` delta vs 1985).
  - **5,733 net-change rows** (gross gain, gross loss, net change + 95% CI; automatically fixes the upstream 1-column left shift detected on row `1985` across GMW v4.1.12 change files, omitting the single dropped `(1985, 1986)` pair).
  - **566 monthly alert rows** (`alert_monthly_counts`) computed via DuckDB Spatial from `gmw_disturbance_alerts.parquet` × `gmw_openstreetmap_country_boundaries_20260728.gpkg`, powering dynamic Start Date → End Date SQL aggregation in `Stats`.
- `RegionOverviewPanel` always shows **Mangrove Extent (30m)** (with 95% CI + inline Year picker) and **Mangrove Net Change** (with Gross Gain/Loss + inline Start→End pickers) whenever SQLite stats exist, plus formatted **Alerts by Detection Age** (`60,038` in Bangladesh, `136,413` in Indonesia, etc.).
- `GmwStatsDatabase` auto-upgrades older cached on-disk DBs (`bundledDbUpdatedAt = '2026-12-17T02:00:00Z'`).

### Verification
- `dart analyze --fatal-infos`: **0 issues**.
- `flutter test`: **18/18 tests passing**.
- Visually verified on `Pixel_10_Pro` Android Emulator (online S3 streaming, live `1985` vs `2025` extent switching, live HTTP `Range` bbox extraction, Airplane Mode offline playback, and real Bangladesh/Indonesia SQLite stats & alert counts).

---

## Quick Restart Commands

```bash
# 1. Start Android Emulator
/home/lammert/Android/Sdk/emulator/emulator -avd Pixel_10_Pro -no-snapshot-save

# 2. Ensure WiFi is connected & launch app
export PATH="/home/lammert/Android/Sdk/platform-tools:$PATH"
adb shell cmd wifi connect-network AndroidWifi open
flutter run -d emulator-5554
```

---

## Next Steps
1. Finish reviewing any remaining **Layers** / **Stats** / **Offline** UX items.
2. Upload `assets/sample_data/gmw_stats.sqlite` + `stats/collection.json` to S3 (`PortolanData/stats/`) and link in `PortolanData/catalog.json` for over-the-air stats sync.
3. Add `.pmtiles` visual assets for `gmw-v4112-mangrove-age-2025`, `gmw-v4112-years-since-mangrove-loss-2025` (and optionally `global-tidal-marshes-2020`) when ready.
4. Phase 3: GMW SSO OAuth 2.0 / OIDC PKCE (`lib/features/auth/`) and iOS CI build parity.
