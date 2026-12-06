# Steamboat Geochemistry Database — Project Memory

## Project Overview

UNR thesis project on geothermal outflow changes at Steamboat Hills, Nevada,
following the previous year's Lower Sinter Terrace eruption. The work involves:

- **Remapping springs** at the Lower Sinter Terrace that Ormat reports as inactive
- **Spring and well chemistry** (including isotopes) sampled at Lower Sinter wells and springs
- **Chloride discharge analysis** — comparing Michael Sorey's previous Cl discharge work to the current system
- **Environmental plume monitoring** — mapping Cl and conductivity (as a proxy for Cl) in the subsurface from well chemistry
- **Conductivity time series** — PVCC pipe sensor in Steamboat Creek acts as a Cl discharge proxy; a second conductivity/temperature sensor is further downstream; a USGS gauge station for discharge is further downstream still
- **Temperature time series** at springs and wells
- **Hydrologic condition mapping** in the subsurface using well chemistry data
- End goal: export consolidated data to ArcGIS for interpolation, spatial statistical modelling, and mapping

## Data Sources

| Source | Description |
|--------|-------------|
| **Field sampling** | Chemistry (ions, isotopes), temperature at Lower Sinter wells and springs |
| **NDEP** | Chemistry from Steamboat production wells (public record request) |
| **USGS** | Water level, discharge, temperature time series |
| **NDWR** | Well and water rights data |
| **Temperature loggers** | Time series at springs and wells |
| **Conductivity sensors** | Two locations in Steamboat Creek (upper PVCC pipe, lower downstream) |
| **Lab results** | Ion chemistry and isotope analyses |

## Database Architecture

SQLite-based, three database files in `database/`:

| Database | Size | Purpose |
|----------|------|---------|
| `geochem_demo.sqlite` | ~146 MB | Demonstration / full dataset |
| `geochem_operational.sqlite` | ~20 MB | Operational database |
| `geochem_sampling.sqlite` | ~9 MB | Sampling tracking |

Schema defined in `database/schema/01_define_schema.R`.

## Project Structure

```
├── scripts/
│   ├── ingest/          # ETL: source-specific importers (USGS, NDEP, NDWR, field, lab, loggers, isotopes)
│   │   └── helpers/     # Utility functions (datetime parsing, unit conversion, interpolation, etc.)
│   ├── analysis/        # Analysis products (gradients, isotope pairs, views)
│   ├── qc/              # Data validation and quality control
│   ├── templates/       # Database and temp diagrams, flux templates
│   ├── documentation/   # Schema documentation generator
│   └── phreeqc/         # PHREEQC geochemical modelling integration
│   └── run_pipeline.R   # Main pipeline execution
├── data/
│   ├── raw/             # Source data (field/, lab/, loggers/, ndep/, ndwr/, usgs/, isotopes/, historical/, discharge/)
│   ├── processed/       # Archived and normalized data
│   └── derived/         # Analysis outputs (clustering, inverse models, PHREEQC I/O)
├── database/            # SQLite databases + schema definitions
├── output/              # Pipeline reports, GeoPackage exports, QC output, figures
├── docs/                # Rendered HTML documentation site
├── website/             # RMarkdown source for documentation site (_site.yml)
├── Figures/             # Analysis figures (e.g. d18O_dD.jpeg)
├── qc_reports/          # QC CSV reports (missing data, impossible values)
├── phreeqc/             # PHREEQC model runs and templates
└── Photo_Archive/       # (empty, reserved)
```

## Key Scripts

- **`scripts/run_pipeline.R`** — orchestrates the full ETL + analysis pipeline
- **`scripts/ingest/ingest_field.R`** — field measurement ingestion (largest ingest script)
- **`scripts/ingest/ingest_ndep.R`** — NDEP production well chemistry
- **`scripts/ingest/ingest_usgs.R`** — USGS discharge/water level/temperature
- **`scripts/ingest/ingest_isotopes.R`** — isotope data
- **`scripts/ingest/ingest_temperature_loggers.R`** — Elitech temperature logger time series
- **`scripts/ingest/ingest_conductivity.R`** — HOBO/Onset stream conductivity logger time series (see below)
- **`scripts/ingest/export_geopackage.R`** — GIS export for ArcGIS
- **`scripts/qc/qc_data_integrity_checks.R`** — comprehensive data validation
- **`scripts/qc/qc_conductivity_checks.R`** — conductivity-specific QC (gaps, spikes, field-visit disturbance)

## Conductivity Logger Data & Cl Sampling-Frequency Workflow

Two HOBO/Onset "Full Range" EC loggers were deployed mid-July 2026 to
support a thesis question: **what is the minimum chemistry (chloride)
sampling frequency needed to accurately estimate Cl flux from continuous
conductivity?** This extends (does not replace) the existing SQLite schema.

**Locations / loggers (corrected 2026-09-05):**
- `SBRR` (existing location, `location_id` per DB; longitude typo
  `-199.7437` fixed to `-119.7437` directly in `geochem_operational.sqlite`)
  -- serial `22575724`, role `upstream_control`, co-located with the USGS
  gauge near Rhodes Road. Mean EC ~= 333 uS/cm.
- `SBGG` (new location, seeded in `database/schema/02_conductivity_schema.R`,
  `39.40584, -119.74213`) -- serial `22575725`, role `downstream`. Mean EC
  ~= 1069 uS/cm. No chemistry there yet.
- **The two loggers' location/role assignment was originally swapped**
  (guessed from coordinate proximity) and has since been corrected: the
  originally-`SBRR`-assigned logger's EC (~850-1300 uS/cm) was far too high
  for an upstream control and matched the expected downstream/near-outflow
  signature, so serials were swapped between `SBRR`/`SBGG` in
  `data/raw/conductivity/conductivity_logger_deployments.csv` and
  re-ingested (metadata-only upsert -- the 21,901 already-ingested
  `Conductivity_Observations` rows didn't need to change, since they're
  keyed by `logger_id`, not location). SBRR now correctly reads lower than
  SBGG.
- Logger<->location<->role mapping lives in
  `data/raw/conductivity/conductivity_logger_deployments.csv` (mirrors
  `data/raw/loggers/temperature_logger_deployments.csv`'s format).

**Schema additions** (`database/schema/02_conductivity_schema.R`, sourced
right after `01_define_schema.R`): `Conductivity_Loggers` and
`Conductivity_Observations` (raw EC, temperature, derived `sc_25c`
specific conductance @ 25C via
`scripts/ingest/helpers/compute_specific_conductance.R`, `logger_event`,
`qc_flag`). Mirrors the `Temperature_Loggers`/`Temperature_Observations`
pattern.

**Chemistry pairing status (checked directly in the DB, updated 2026-09-05):**
real lab chemistry (Cl and other major ions) and isotopes for `SBRR`/`SBBV`
have now been ingested from `data/raw/lab/` and `data/raw/isotopes/` (one
FIELD sample each, 2026-05-01). `SBGG` still has no chemistry. However,
these samples **predate the conductivity logger deployment (2026-07-15) by
~2.5 months**, so `get_chloride_conductance_pairs()` in
`03_chloride_models.R` still returns 0 real pairs -- real Cl values now
exist, but don't temporally overlap the logger record yet. The
sampling-frequency statistical workflow (below) is built and self-tested
against synthetic data; it will produce real results once chloride samples
are collected during (or after) the active logger deployment window.

**Statistical workflow** (`scripts/analysis/sampling_frequency/`, plus
`notebooks/` for Quarto write-ups, `models/` for versioned `.rds` artifacts
+ `models/MODEL_REGISTRY.csv`):
1. `notebooks/01_conductivity_temporal_structure.qmd` — diurnal cycle, ACF/
   spectral analysis, STL decomposition. Runs today on conductivity alone.
2. `02_specific_conductance.R` — recalibrates the EC→SC temperature
   compensation coefficient against field checks, once available.
3. `03_chloride_models.R` — lm / GAM (`mgcv`) / Random Forest (`ranger`)
   with hand-rolled rolling-origin (blocked, time-aware) CV — **not**
   `tidymodels`, which is not installed in this environment.
   `demo_chloride_models()` self-tests on synthetic data.
4. `04_monte_carlo_subsampling.R` — Monte Carlo subsampling at candidate
   chemistry intervals (1/2/3/7/14/30 days), comparing reconstructed vs.
   reference Cl and mass-flux error. `demo_monte_carlo()` self-tests on
   synthetic data.
5. `05_recommendation_report.R` — identifies the coarsest interval meeting
   an **explicit, user-supplied** error threshold (never a hard-coded
   default) and writes `data/derived/sampling_frequency/` CSVs +
   `output/figures/sampling_frequency/` plots.
6. `run_sampling_frequency.R` — single idempotent entry point sequencing
   steps 1-4 above (mirrors `run_pipeline.R`'s style); call
   `run_sampling_frequency_pipeline(con, ...)`. Read-only/status-reporting
   unless `refit_models = TRUE` **and** enough real paired data exist; never
   auto-fits on synthetic data or produces a recommendation without an
   explicit threshold argument.

The Quarto notebook (`notebooks/01_conductivity_temporal_structure.qmd`,
rendered to `output/reports/notebooks/01_conductivity_temporal_structure.html`)
is the **overarching reference document** for this whole workstream --
scientific motivation (chloride discharge as a geothermal-outflow tracer,
per Sorey), instrumentation/role provenance, the SC temperature-compensation
formula, all downstream model/Monte-Carlo/recommendation math -- each paired
with the R code that implements it. Update it, not just the scripts, when
the modeling approach changes.

**Packages installed for this work** (were missing from the R library):
`lubridate`, `here`, `zoo`, `ranger`.

## New Data Sources & Fixes (2026-09-05 session)

Substantial multi-workstream update. Key additions/fixes, each idempotent
and wired into `run_pipeline.R`'s `RUN_INGEST` flags:

- **`ingest_usgs_historic_chemistry.R`** -- historic USGS WQP grab-sample
  chemistry (currently just Specific Conductance, param `00095`) from
  `data/raw/usgs/fullphyschem_station_download/*.csv`, stored in the
  *same* `USGS_Timeseries`/`USGS_Stations` tables `ingest_usgs.R` uses for
  live discharge (param `60`) -- deliberate, so SC and discharge are a
  one-line join away. `RUN_INGEST$usgs_historic_chem` (default `FALSE`).
- **`ingest_noaa_weather.R`** + `database/schema/03_weather_schema.R` --
  NOAA weather from `data/raw/noaa/*.csv`, any filename. Two formats
  auto-detected from file content (not filename): "search_tool" (NCEI
  order export, metric units, per-value quality flags) and
  "ghcn_daily_summary" (quoted station-name header line, °F/inches).
  Long-format `Weather_Observations` (station_id, date, parameter, value,
  unit) so a 3rd format is a new parser function, not a schema change.
  `vw_weather_metric` (in `create_analysis_views.R`) does unit
  normalization. `RUN_INGEST$noaa_weather` (default `TRUE`).
- **`ingest_image_locations.R`** + `database/schema/04_photo_location_schema.R`
  -- EXIF-GPS-from-photos pipeline using `data/raw/images/exiftool/exiftool.exe`.
  Two-step, deliberately not fully automatic: (1) GPS auto-extracted from
  `data/raw/images/image_drop/*` into `Photo_Location_Candidates`
  (append-only, keyed by filename); (2) a human-maintained
  `data/raw/images/image_location_map.csv` (columns: filename,
  external_station_code, site_type, name, notes) is the *only* thing that
  creates/touches a `Locations` row -- new codes get registered from
  photo GPS, existing codes get a distance comparison logged to
  `Photo_Location_QC` rather than being overwritten. `RUN_INGEST$image_locations`
  (default `TRUE`).
- **`ingest_ndep_prr.R`** + `scripts/ingest/helpers/parse_ndep_prr_pdf.R` --
  pilot ingestion of NDEP Public Records Request PDFs from
  `data/raw/ndep/PRR/PPR_<date>/*.pdf` (new request = new dated sibling
  folder). Only "Steamboat 2024 Semi-annual Digital Submittal
  (UNEV2007204).pdf" has a usable text layer / SGS lab-report format
  among the 10 documents checked -- the rest (including the originally-
  planned pilot, `NDEP_compiled_U230_Steamboat_reports.pdf`) are fully
  scanned with **no extractable text**; OCR (`tesseract` R package) would
  be needed but its setup is blocked by this environment's sandbox
  (tries to write outside the project on first load) -- unresolved,
  revisit in a normal (non-agent-sandboxed) R session if OCR is wanted.
  Parsed rows are staged in `Staging_NDEP_WQ` (never written directly to
  core tables) with idempotency via a `Documents_Processed` filename+hash
  table, so a *revised* PDF re-parses but an unchanged one doesn't.
  `RUN_INGEST$ndep_prr` (default `FALSE` -- pilot).
- **Fixed:** `Locations.coord_key` schema-drift bug -- defined in
  `01_define_schema.R`'s `CREATE TABLE` but missing from this operational
  database (created before the column was added; `CREATE TABLE IF NOT
  EXISTS` never migrates existing tables). This silently broke
  `vw_locations_gis`, `vw_logger_locations`, `vw_temperature_timeseries`
  (when built in the wrong order), `vw_major_ions`, and `vw_isotopes_gis`
  -- `export_geopackage.R`'s per-layer `tryCatch` meant this failed
  quietly rather than crashing, so those GIS layers may have been
  missing from past exports. Fixed with an additive migration in
  `01_define_schema.R` (adds the column + backfills from lat/lon if
  missing; no-op otherwise). Also fixed `export_geopackage.R` crashing
  outright when `Hydraulic_Gradients` doesn't exist yet (now skips with
  a message).
- **Note:** `vw_temperature_timeseries` is defined *twice* -- once in
  `create_analysis_views.R` (4 plain columns, no geometry) and once in
  `create_gis_views.R` (full columns + `geom_wkt`). It currently "works"
  only because `run_pipeline.R` calls `create_gis_views()` after
  `create_analysis_views()`, so the GIS version wins by running last.
  This is order-dependent and fragile -- not renamed/fixed this session,
  flagging for awareness.
- **Fixed:** `ingest_temperature_loggers.R` hard-stopped the *entire*
  ingest run on any single unresolved `external_station_code` or
  unparseable `.xls`-that's-really-`.xlsx` file (an Elitech export
  quirk). Both now warn-and-skip just the affected logger/file instead.
- New notebooks: `notebooks/02_sc_discharge_weather.qmd` (SC vs. USGS
  discharge vs. weather, real SC/weather data, discharge not yet
  populated) and `notebooks/03_temperature_sc_correlation.qmd`
  (exploratory pairwise lagged cross-correlation, temperature-logger
  sites vs. conductivity-logger sites -- flags the multiple-comparisons
  risk explicitly; `SBRR` has both logger types co-located).
- README expanded: architecture-benefits comparison, new data-drop
  locations table, gradient-system known-limitations + planned
  potentiometric-surface design (interpolation-based, not yet built).

## Session 3 updates (2026-09-05, continued): NDEP promotion, NBMG well lookup, photo-pipeline hardening

- **NDEP PRR chemistry is now promoted, not just staged.** New
  `scripts/ingest/promote_staged_ndep.R` (manual step, deliberately NOT
  wired into `RUN_INGEST` automatically) reads
  `data/raw/ndep/PRR/staged_ndep_location_map.csv` (human-maintained:
  station_name -> external_station_code/site_type/lat/lon/
  coordinate_source/coordinate_uncertainty_m/notes), registers any new
  `Locations` rows, and promotes matching `Staging_NDEP_WQ` rows into
  `Sampling_Events`/`Samples`/`Lab_Analyses` (idempotent via a
  `promoted_at` column added to `Staging_NDEP_WQ`). Critically, it maps
  SGS lab-report parameter names ("Chloride", "Calcium", ...) to this
  project's standard short analyte codes ("Cl", "Ca", ...) via
  `sgs_analyte_map` -- without this, promoted rows would silently never
  match `vw_major_ions`' `WHERE analyte IN ('Ca','Mg','Na','K','Cl',
  'SO4','HCO3')` filter and would be invisible in the GIS/GeoPackage
  export (confirmed and fixed this session: caught it by checking
  `vw_major_ions` after a first promotion attempt, saw 0 matching rows,
  traced it to the naming mismatch).
- **4 of the 13 originally-unlocated NDEP PRR station names are now
  resolved and promoted with real chemistry (incl. Cl) in the GeoPackage:**
  `Boyd Dom` -> Boyd Domestic Well (39.37371, -119.7453), `Jeppson Dom`
  -> Jeppson Geothermal Well (39.35931, -119.7685), `Rogers Well` ->
  Rogers Domestic Well (39.36248, -119.7646), `Soccer Field` -> Soccer
  Field Monitoring Well (39.40187, -119.7594) -- all matched by **exact
  wellname** in NBMG's statewide "Geothermal_Wells" dataset (ArcGIS
  Open Data: `data-nbmg.opendata.arcgis.com/datasets/72341ba987e34c12a575c83f1d7c5367_0`,
  direct CSV export works at `.../<id>.csv`; filter to `county ==
  "Washoe"` for the Steamboat area). This is a much better source than
  NBMG's single-PDF-per-site "Direct Use" facility reports
  (`data.nbmg.unr.edu/public/geothermal/data/otherdata/DirectUse_data/`)
  tried first -- that one only has one record per named facility and no
  bulk/browsable index (directory listing is 403'd; only a guessed exact
  filename worked). No `location_uncertainty_statement` was provided by
  NBMG for these 4, so `coordinate_uncertainty_m = 100` was used as a
  documented default (see `coordinate_source`/`coordinate_uncertainty_m`
  columns added to `Locations` earlier this session).
- **Still unresolved** in `staged_ndep_location_map.csv` (chemistry
  stays staged, not promoted, until filled in):
  - `Herz Deep` -- NBMG has **four** ambiguous candidates ("Harold Herz
    1", "Harold Herz 2", "Harold Herz Geothermal Well 1", "Harold Herz
    Geothermal Well 2", plus separately "Herz Domestic Well 1" and
    "Herz Domestic Well 2") spanning ~1.3 km, none confirmed as
    specifically "Herz Deep." The NBMG Direct-Use PDF's coordinate for
    "Harold Herz Geothermal Well 2" (39.39131, -119.75332) doesn't match
    *any* of the ArcGIS layer's coordinates for that same name either --
    the two NBMG sources disagree with each other.
  - `NDOT`, `Galena 1/2/3 Outlet`, `SBHR Outlet` -- no match in either
    NDWR well logs or the NBMG Geothermal_Wells layer; likely Ormat's
    own creek/outlet monitoring points rather than registered water
    wells, so a well database is the wrong place to look for these.
- **NDWR well-log index** (`data/raw/ndwr/*_WellLogQuery_all_*.xls`) is
  actually an Excel "Web Page, Filtered" export -- despite the `.xls`
  extension, the file itself is a tiny HTML frameset and the real data
  table lives in a companion `<filename>_files/sheet001.htm`. Parse
  that file with `rvest::read_html()` + `html_table()`, not
  `readxl::read_excel()`. Used this to find real (if PLSS-only, not
  lat/lon) matches for Herz/Jeppson/Rogers/Boyd/NDOT by owner name
  before the better NBMG ArcGIS source was found -- superseded, but the
  parsing trick is worth remembering if NDWR data needs revisiting.
- **Photo-location pipeline hardened** (`ingest_image_locations.R`):
  now also extracts EXIF `GPSHPositioningError` (device-reported
  horizontal accuracy) into `Photo_Location_Candidates.gps_h_accuracy_m`;
  new `Locations.coordinate_source`/`coordinate_uncertainty_m` columns
  (additive migration in `04_photo_location_schema.R`) record positional
  provenance for *any* location, not just photo-derived ones; new
  `Field_Observations` table (+ optional `observation_note`/
  `linked_external_sample_id` columns in `image_location_map.csv`) lets
  a photo record a qualitative field note (and optionally tie it to a
  specific sample), not just a bare coordinate. Documented in new
  `notebooks/04_photo_location_workflow.qmd` (workflow diagram,
  assumptions, the SBF_0001/IMG_4571 worked example, explicit note that
  uncertainty is recorded but not yet mathematically propagated into any
  statistic).
- **Not done this session** (scoped but not built, given time -- still
  on the list for next time): the horizontal data-coverage bar chart/
  report (Phase 1 of the 2026-09-05-1009 plan), the PRR
  folder-per-document-type routing convention (`lab_reports/`/
  `tft_compliance/`/`uic_forms/`/`other/` subfolders), a
  position-aware (`pdftools::pdf_data()`-based) parser for the TFT
  compliance reports' "Appendix D" injection-well geochemistry (real
  data confirmed present this session, just not yet parseable with the
  simple pilot approach), transport-number/charge-balance-QC additions,
  and citing the three attached McCleskey/Newman papers in
  README/website with a `docs/literature/` folder (open question:
  whether to commit the PDFs into git at all).

## Session 4 updates (2026-09-05, continued): well-network matching, literature review, critical pipeline bugs fixed

### Well/location matching (Dhakal diagram, Klein 2007 monitor-well network, NDEP permit table)

- **New literature added to `docs/literature/`** (not yet committed to
  git -- see "open decisions" below): Dhakal et al. (2025, Stanford
  GRC) "Forty Years of Production from the Steamboat Geothermal Field"
  (numerical model update, well groupings/flow diagram); Klein et al.
  (2007, GRC) "Resource Exploitation at Steamboat, Nevada" (the single
  most useful reference for the groundwater monitor-well network --
  its Figure 1 is a labeled map of every production/injection/monitor
  well); Sorey & Spielman (2008 and 2017, GRC) on Cl-flux
  thermal-water discharge (2008 paper independently confirms
  `SBRR`="Rhodes Road" and `SBGG`="Geiger Grade", matching this
  project's conductivity-logger naming and upstream/downstream roles
  exactly); Cohen & Loeltz (1964, USGS WSP 1779-S); White, Thompson &
  Sandberg (1964, USGS PP 458-B) and White (1968, PP 458-C) plus their
  plates (PP 458-C Plate 1 is a geologic map with historical pre-Ormat
  "Nevada Thermal Power 1-6" plant locations and GS-numbered
  exploration wells -- different well-numbering scheme, useful
  historical context, not yet used for current matching); a 1964 TMWA
  hydrogeology/chemistry paper (possible well+chemistry data, location
  presence unconfirmed, not yet reviewed); a Mariner & Janik
  geochemistry paper (not yet reviewed); a "Steamboat Hot Springs 4"
  single-page permitted-well index map (traced to being a native
  NDWR/State Engineer product, not from any of the USGS papers, by
  comparing its permit-number range to the "Permit" column values
  NDWR's own WellLogQuery tool returns).
- **NBMG's statewide `GEOTHERM06102019.csv` well-log compilation**
  (2238 wells; user-saved to `data/raw/nbmg/GEOTHERM06102019.csv`, not
  yet committed to git) combined with the NBMG ArcGIS Geothermal_Wells
  layer and manual NDWR WellLogQuery searches (via user-provided
  screenshots) resolved coordinates for most of the Dhakal-diagram
  production/injection wells (`78-29`, `23-5`, `34-32`, `44-32`,
  `14A-33`, `44A-32`, `24-5`, `43-33`, `21-32`, `64A-32`, `21-5R`,
  `13-5R`, `21B-5R`, `83B-6R`, `23-33RD`, `MTH 12-33`) -- these
  matches exist only in conversation/session notes so far, **not**
  written to the database (the Wells/Locations schema-vs-diagram
  linkage -- a Sampling_Ports/flow-network table representing
  production well -> port (Galena 1/2/3, SB2/3, SBHR) -> injection
  well -- remains undesigned and unbuilt). `PW-1/2/3`, `PW2-*`,
  `PW3-*`, `IW-1/4/5/6`, `HA-4`, `41-5`, `42A-32`, `83C-6ST1` are
  still unmatched to any coordinate.
- **Resolved and written to the database** (via
  `data/raw/ndwr/klein2007_monitor_well_locations.csv` +
  `scripts/ingest/register_monitor_well_locations.R`, and via
  `promote_staged_ndep.R` for Eich): Herz Domestic
  (39.405472,-119.753255, NDWR, distinct from the separate "Harold
  Herz" geothermal wells and from NDEP's still-unresolved "Herz
  (Deep) (2007)"), DeMonte (39.412694,-119.744366, exact "DEMONTE,
  LOUI" NDWR match, confirms Klein's "DiMonte" is a spelling variant),
  Zolezzi Well (39.416306,-119.762423, near but distinct from Klein's
  "Zolezzi Spr" and from the existing "West Zolezzi Lane" creek
  station), Curti Dom/Curti Barn (39.394361,-119.7396, two adjacent
  Gary Curti wells at 595/505 Geiger Grade -- 95ft domestic vs. 260ft
  explicitly-geothermal, inferred to match Klein's two separately-
  named "Curti Dom"/"Curti Barn" points), and Eich Well
  (39.409083,-119.744088, exact "EICH, PAUL" NDWR match, chosen over
  several similar surnames -- Heidenreich/Eichelberger/Eichmann/
  Reichman/Reichlin -- by exact-name match and spatial coherence with
  the rest of the cluster; **this one has real promoted NDEP
  chemistry**, Cl 530-590 mg/L).
- **Still unresolved**: NDOT (24-result NDWR owner-name search found
  nothing within ~6km of the expected cluster; likely logged under a
  different owner name, e.g. the actual facility name or "State of
  Nevada" -- a spatial/GIS NDWR search is the recommended next step,
  not more owner-name guessing), Steinhardt (zero NDWR hits),
  TransSierra, PTR#1, Flame, Brown School, Mackay Geoth/Dom,
  Johnson/Woods, Peigh Pool/Dom, STMGID #3/#4, Cox I-1, IW-2, IW-3.
  Boyd Domestic Well has an unresolved ~1.16km coordinate discrepancy
  between the currently-stored NBMG-sourced point and a more precise
  NDWR-sourced one (39.38325,-119.73992) -- **resolved 2026-09-05
  (session 5)**: switched to the NDWR point in the database. Re-parsed
  the NDWR TM-basin well-log table properly with
  `rvest::html_table()` (the flagged discrepancy had been
  mis-triangulated with manual `grep`/`sed` on the raw HTML, off by
  one row, which briefly looked like it belonged to a different
  owner -- it doesn't). The NDWR point is Log #8188, owner
  "BOYD, VERNON D", Sec 33/T18N/R20E Washoe Co., completed 3/1/1962,
  Proposed Use = "H" (domestic) -- a verifiable identity match
  (surname + domestic-use code), stronger than the superseded NBMG
  *Geothermal_Wells* exact-name-string match, which had no
  corroborating detail. `Locations.location_id = 151` now has
  `coordinate_source = 'ndwr_well_log'`, `coordinate_uncertainty_m =
  200` (PLSS quarter-section resolution for a 1962 log, not a true
  survey fix, hence not tighter).
  13-5R was determined (per user) to be the *later* of two same-named
  historical wells (permit 0340, Production), not yet written anywhere.
- **Drafted and sent (2026-09-05)**: an email to an NDEP contact requesting
  daily water-level/pressure data for wells 43-33-1/21-32-1/21-32-2,
  fumarole inspection logs, OW-1/2/3 and Strat Well water levels,
  chemistry for the standing NDOT/Herz/Boyd/Soccer Field/Eich/Jeppson/
  Rogers monitoring network, and more precise surveyed well locations
  -- referencing NDEP's own Temporary UIC Permit UNEV2007204T2025-1
  REVISED (June 2025, attached by user), which also confirmed several
  injection-well aliases (IW-1=45-28, IW-4=35-28, IW-5=46-28) and
  production-well groupings (Table C's surface basins).

### Critical pipeline/database-integrity bugs found and fixed

A user-requested full ingestion test ("run the ingestion for all
available data and test the database") surfaced a serious
**pre-existing** data-integrity problem, not introduced this session
but made worse by two initial test runs before it was caught:

- **`ingest_ndep.R`'s `Lab_Analyses` insert had zero deduplication**
  (a stray `"Lab_Analyses_MARKER"` table-name typo also meant it was
  at some point silently targeting a nonexistent table). Every
  pipeline run re-appended the *entire* NDEP chemistry export with no
  check against what was already there -- confirmed via distinct-
  combination counts that real records were duplicated **~13x** in
  the operational database, predating this session. Fixed: added the
  same `anti_join(sample_id, analyte, source_id)` dedup pattern
  already used correctly in `ingest_lab.R` / `ingest_isotopes.R`.
- **`ingest_field.R`'s `Locations` idempotency was keyed on the
  derived `coord_key` rather than `external_station_code`.** Since
  SBRR's longitude typo was hand-corrected directly in the database in
  an earlier session (confirmed the *source spreadsheet*,
  `data/raw/field/locations.xlsx`, already has the correct
  `-119.7437` value, so this fix survives a database rebuild), its
  `coord_key` no longer matched the source file's, so re-ingestion
  tried to insert a "new" duplicate and hit the `Locations.
  external_station_code` UNIQUE constraint. Fixed to match on
  `external_station_code`, with an added within-batch
  `distinct(external_station_code)` guard for good measure.
- **`Data_Sources` had no UNIQUE index on `name`**, so every
  `INSERT OR IGNORE` used across every ingest script (a pattern that
  only works if SQLite has a conflict target to ignore against) never
  actually ignored anything -- 14 duplicate rows for one source alone.
  A migration was already present in `01_define_schema.R` (additive,
  collapses existing duplicates to the lowest `source_id` before
  adding the index) but apparently had never had a chance to run
  cleanly; confirmed working correctly on the rebuilt database (every
  source now exactly 1 row).
- **`export_geopackage.R`'s `sample_flow`/`temp_flow` layers** errored
  outright (referencing `sample_flux`/`temp_flow` tables only created
  by a later pipeline stage, `build_sample_flux()`/`build_temp_flow()`)
  instead of skipping cleanly like the `Hydraulic_Gradients` layer
  already did. Fixed with the same existence-check pattern.
- **`run_pipeline.R`'s report-generation paths used a stray `".."`**
  that escaped the project root entirely (got blocked by the sandbox)
  when the script is run from the project root rather than from
  inside `scripts/` -- inconsistent with every other path in the
  script, which is root-relative. Fixed (also fixed a separate
  `rmarkdown::render()` quirk where passing a full path in
  `output_file` intermittently claims the directory doesn't exist;
  now passes `output_dir` + a bare filename instead).
- **`scripts/pipeline_report.Rmd`** ignored the `db_path`/`mode`
  params passed to it entirely and always hardcoded a connection to
  `geochem_demo.sqlite`. Fixed: added a `params:` YAML block (required
  for the `params` object to exist during knitting) and made it use
  `params$db_path`.
- **`qc_conductivity_checks.R`'s `parse_event_date()`** assumed one
  date format could be applied to a whole vector at once (`as.Date()`
  on a character vector requires one format for every element), which
  broke the moment NDEP-PRR-promoted events introduced
  `"MM/DD/YYYY H:MM"` timestamps alongside pre-existing ISO dates and
  Excel serial dates in `Sampling_Events.date`. Fixed: parses each
  value individually, trying serial/ISO/US-datetime formats in turn.
- **Resolved (2026-09-05, session 5)**: `data/raw/discharge/stream_discharge.xlsx` had
  two columns both literally named `transect_id` per sheet (a
  source-spreadsheet defect -- readxl renamed them
  `transect_id...3`/`transect_id...11` on read -- which used to break
  `ingest_flux.R`'s required-column check outright. Inspecting the raw
  sheets showed the first occurrence (`...3`, right after `datetime`,
  before `point_id`) is the real per-point transect identifier,
  matching the expected schema position; the second (`...11`, right
  before `notes`) is a spreadsheet-authoring artifact that just
  repeats the sheet name as a constant on every row (e.g.
  `"transect_A"`) -- already redundant with the `sheet_name` column
  `ingest_flux.R` adds itself. Fixed in `ingest_flux.R`: keeps the
  first occurrence as `transect_id`, drops any later ones. Also
  discovered while testing: every data row in all three transect
  sheets (`transect_A/B/C`) is currently blank -- the file is a
  header-only template awaiting field data entry, not populated data
  with an ambiguous column. Added a guard that drops fully-blank rows
  and exits cleanly (0 rows) instead of failing on downstream
  datetime/numeric validation, so the ingest runs today and starts
  processing rows automatically once real transect measurements are
  entered -- no further code change needed then. `flux` is now `TRUE`
  in `run_pipeline.R`'s chemistry-bearing profiles (1 and 2; profile 3
  skips all ingestion by design). Verified against a scratch copy of
  `geochem_operational.sqlite`, not the real database.
  **Note for future editors**: `ingest_flux.R` and `run_pipeline.R`
  both have CRLF line endings, unlike most other scripts in this repo
  -- multi-line exact-string edits against them silently fail to
  match their `\r\n` line endings; edit one physical line at a time,
  or rewrite the whole file.



### Database rebuild, verification, and new permanent pipeline stages

- The corrupted operational database was backed up to
  `database/archive/geochem_operational_corrupted_<timestamp>.sqlite`
  (not destroyed) and rebuilt from scratch. Full pipeline re-run and
  verified: `Data_Sources` and `Lab_Analyses` fully deduplicated (e.g.
  10,449 total Lab_Analyses rows vs. 10,439 distinct combinations --
  a small residual gap, plausibly legitimate repeat analyses, not
  chased further), `Wells` populated with real depths **for the first
  time** (73 wells, 71 with `total_depth`) via `ingest_ndwr.R` (this
  had apparently never been run against the operational database
  before), `hydraulic_head`/`water_level_latest` populated for the
  first time, `Locations` at 160 rows.
- Two previously ad-hoc, manual-only scripts are now wired into
  `run_pipeline.R` as permanent, flagged ingestion stages --
  `RUN_INGEST$promote_ndep_staged` (`promote_staged_ndep.R`) and
  `RUN_INGEST$monitor_well_locations` (`register_monitor_well_
  locations.R`) -- specifically so the Session 4 well-matching work
  above can't be silently lost again on a future database rebuild the
  way it was mid-session this time (caught and fixed immediately, but
  worth remembering why these two are pipeline stages now, not just
  scripts someone has to remember to re-run).
- **`run_pipeline.R` now has a clear interactive entry point**: when
  sourced in an interactive session (e.g. RStudio console) with
  `MODE`/`RUN_INGEST`/`BUILD_WEBSITE` not already set, it asks three
  `utils::menu()` questions (target database DEMO vs. OPERATIONAL,
  ingestion profile [all sources / core chemistry only / skip
  ingestion], website rebuild) and proceeds unattended. Non-
  interactive runs (Rscript/CI) default safely to `MODE="DEMO"`, all
  working sources. Any of the three variables can still be set as
  plain assignments *before* sourcing the script to bypass the
  prompts entirely (this is how automated/scripted runs, including
  this session's own verification runs, should invoke it).
- **DEMO mode was not itself re-run end-to-end this session** to
  prove out the fixes -- it shares 100% of the same ingestion code
  paths already exercised repeatedly against OPERATIONAL, so this is
  a reasoned inference, not a directly-verified fact. Worth an actual
  DEMO run next time there's time for a ~150MB throwaway rebuild.
- **git**: discovered `data/raw/` (including several small, hand-
  maintained provenance CSVs that encode real decisions --
  `staged_ndep_location_map.csv`, `klein2007_monitor_well_locations.
  csv`, the two logger-deployment maps) had *never* been tracked in
  git at all despite the blanket `data/raw/` gitignore rule, because
  git-negating a file inside an already-ignored directory doesn't
  work (git won't descend into an ignored directory to evaluate
  per-file exceptions). Worked around by `git add -f`-ing those four
  specific files rather than fighting the gitignore pattern -- **any
  new file matching this description needs the same manual
  `git add -f` treatment**, it will not be picked up automatically.
  All pipeline-code fixes plus these four files committed and pushed
  to `origin/main` (commit `6d4166c`,
  `tylerirvin543/Steamboat_Creek_Geochemistry_Database`).
  `docs/literature/` and `data/raw/nbmg/GEOTHERM06102019.csv` remain
  uncommitted/untracked, consistent with the still-open "commit PDFs
  to git?" decision noted in Session 3.

## Session 5 updates (2026-09-05, continued): well/port flow-network schema

Built the previously undesigned/unbuilt schema representing Dhakal et
al. (2025)'s production well -> port -> injection well flow diagram
(production wells commingle at named ports -- Galena 1/2/3, SB2/3,
SBHR -- before routing on to injection wells), flagged repeatedly in
earlier sessions as conversation-only well/coordinate matches with no
database structure to actually hold them.

- **New additive schema file**: `database/schema/05_well_network_schema.R`
  (sourced right after 01-04, both at initial connection and in the
  DEMO reset block). Adds: `Wells.well_role` (migration, TEXT CHECK
  IN ('production','injection','monitor','domestic','unknown'),
  default 'unknown' -- added via `ALTER TABLE ADD COLUMN` with an
  inline CHECK, confirmed this works in this project's SQLite version
  as long as the CHECK only references the new column itself);
  `Well_Aliases` (a well may be known by more than one name --
  Dhakal diagram labels, UIC permit IDs, historical GS-numbers, NDWR
  permit owners -- `UNIQUE(well_id, alias)`); `Sampling_Ports` (the
  named commingling points themselves, `location_id` nullable since
  no port has known coordinates yet); `Production_Port_Links` (many
  production wells -> one port) and `Port_Injection_Links` (one port
  -> many injection wells), both carrying `valid_from`/`valid_to`
  since Ormat's actual routing is an operational choice that can be
  reconfigured over time -- the Dhakal (2025) diagram is a snapshot,
  not necessarily permanent wiring. A `vw_well_flow_network` view
  chains production well -> port -> injection well via both link
  tables (a deliberate cross-join through the port: fluid commingles
  there, so every production well fed into a port is presumed to
  reach every injection well that port feeds, given current --
  incomplete -- data). **Not enforced**: well_role is not
  cross-table-CHECK'd against which link table a well_id appears in
  (SQLite CHECK constraints can't reference other tables); this is a
  convention documented in comments only, worth a QC script check if
  the network grows past a handful of manually-curated rows.
- **Seeded directly by the schema file** (safe, idempotent, high-
  confidence only): the 6 named ports from the Dhakal diagram (no
  coordinates yet); 3 confirmed injection-well aliases from NDEP's own
  Temporary UIC Permit UNEV2007204T2025-1 REVISED (June 2025) --
  IW-1=45-28, IW-4=35-28, IW-5=46-28 -- with canonical `Wells` rows
  created (`well_role='injection'`, no coordinates).
- **New registration script**: `scripts/ingest/register_well_network.R`
  (mirrors `register_monitor_well_locations.R`'s idempotency
  philosophy -- only adds new rows, never updates existing ones, so a
  manual in-database correction is never clobbered by a re-run). Reads
  two human-maintained CSVs: `data/raw/wells/dhakal_well_network.csv`
  (well_name, well_role, port_name, valid_from, valid_to, source,
  notes -- upserts Wells, and if both well_role and port_name are
  filled in, creates the appropriate Production_Port_Links or
  Port_Injection_Links row) and `data/raw/wells/well_aliases.csv`
  (well_name, alias, alias_type, source, notes -- well_name must
  already exist in Wells or the row is skipped with a warning, not
  silently dropped). Wired into `run_pipeline.R` as
  `RUN_INGEST$well_network` (`TRUE` in profiles 1/2, `FALSE` in 3).
- **Deliberately did NOT fabricate port assignments or well roles**
  for the ~29 Dhakal-diagram well names collected in prior sessions'
  conversation notes (`78-29`, `23-5`, `34-32`, `44-32`, `14A-33`,
  `44A-32`, `24-5`, `43-33`, `21-32`, `64A-32`, `21-5R`, `13-5R`,
  `21B-5R`, `83B-6R`, `23-33RD`, `MTH 12-33`, `IW-2/3/6`, `PW-1/2/3`,
  `HA-4`, `41-5`, `42A-32`, `83C-6ST1`) -- `dhakal_well_network.csv`
  registers all of them as `Wells` rows (`well_role` blank ->
  `'unknown'`) so the structure exists, but leaves `well_role` and
  `port_name` blank with a note to re-check against the actual source
  figure rather than guessing from name prefixes or the coordinate
  matches those earlier sessions found but never wrote to the
  database. **Next step for this thread**: re-open the Dhakal et al.
  (2025) diagram (`docs/literature/`) and fill in `well_role` +
  `port_name` (and coordinates, separately, in Wells/Locations) for
  these 29 wells, which will make `vw_well_flow_network` return real
  rows for the first time.
- Verified end-to-end (migration + seed + `register_well_network()`
  run + `vw_well_flow_network` query) against a scratch copy of
  `geochem_operational.sqlite`, not the real database; scratch copy
  deleted after testing.
- **Reminder** (applies here too): `run_pipeline.R` has CRLF line
  endings; the new schema/registration files were written fresh with
  LF and parse/run fine, but any further multi-line edits to
  `run_pipeline.R` itself still need the one-physical-line-at-a-time
  workaround noted earlier this session.

## Session 6 updates (2026-09-05, continued): NBMG well-coordinate matching, GeoPackage line export

User filled in `well_role`/`port_name` for most production wells in
`data/raw/wells/dhakal_well_network.csv` directly from the Dhakal
figure, and supplied NBMG's statewide "Geothermal_Wells" ArcGIS Open
Data layer as a full CSV (`data/raw/nbmg/Geothermal_Wells.csv`, 2854
rows statewide -- **not** the same file as the earlier-saved
`GEOTHERM06102019.csv`; both now present). Source, for citation
wherever this data is used: **https://data-nbmg.opendata.arcgis.com/datasets/72341ba987e34c12a575c83f1d7c5367_0**
(ArcGIS Open Data "Geothermal_Wells" layer).

- **Resolved real NBMG coordinates for 16 Dhakal-network wells**,
  written to `data/raw/wells/dhakal_well_coordinates.csv` (well_name,
  latitude, longitude, apino, coordinate_source, coordinate_uncertainty_m,
  notes -- every row's `notes` documents the exact NBMG record matched,
  its apino permit id, and any rejected competing candidates):
  `23-5`, `34-32`, `44-32`, `14A-33`, `44A-32`, `24-5`, `43-33`, `41-5`,
  `42A-32`, `21-32`, `64A-32`, `MTH 12-33`, `45-28` (=IW-1), `35-28`
  (=IW-4), `78-29`, `HA-4`. Filtered the statewide NBMG file to Washoe
  County + a Steamboat-area bounding box first, then matched by
  normalized well name.
- **Flagged as lower-confidence, not silently merged**: `23-33` (NBMG
  has no coordinate for a well spelled `23-33RD` -- the plain `23-33`
  NBMG record was used, but this is a guess, not a confirmed identity;
  a second same-named NBMG record ~9.7 km south was rejected as a
  different well/data error); `46-28-2` (NBMG has no exact `46-28` in
  Washoe County -- two `46-28`s exist but are in Pershing County, a
  different field entirely, and were rejected; `46-28-2` is the closest
  plausible match for the IW-5 alias but sits notably farther from
  45-28/35-28 than they sit from each other); `78-29` (two same-named
  NBMG records ~150 m apart under different operators/eras -- the
  current-operator "In Use" one was used); `HA-4` (its NBMG coordinate
  is suspiciously *identical* to a previously-noted coordinate for the
  unrelated "Harold Herz Geothermal Well 2" -- NBMG appears to reuse a
  generic estimated coordinate for some wells; flagged as
  low-confidence, `coordinate_uncertainty_m = 500`).
- **Still completely unresolved, not in NBMG or any NDEP PRR
  document checked**: `COX-1`, `PW-1/2/3`, `IW-2/3/6`, `83C-6ST1`,
  `21-5R`, `13-5R`, `21B-5R`, `83B-6R`. Note: the NBMG file *does*
  contain wells literally named `PW-1` through `PW-5`, but they belong
  to `Enel Salt Wells, LLC` in the **Salt Wells field near Fallon**
  (Churchill County, ~40 mi away) -- a naming coincidence, not a match
  for Steamboat's Dhakal-diagram `PW-1/2/3`. Do not reuse those
  coordinates.
- **User's core question -- individual production well identities
  feeding the `SB2`/`SB3` ports (e.g. "PW3-2") -- remains unanswered.**
  Checked exhaustively this session: not in the NBMG Geothermal_Wells
  layer (no well name containing "SB2"/"SB3"/"PW3" found statewide),
  not in any NDEP PRR document (the two TFT Compliance Reports are
  both specifically about well 24-5, not SB2/SB3; the Semi-Annual
  Digital Submittal has only aggregate "SB2 Outlet"/"SB3 Outlet"
  *chemistry*, not individual well identities -- see below). This will
  need to come directly from the Dhakal figure or another source the
  user has.
- **New schema migration** (`database/schema/05_well_network_schema.R`):
  added `Wells.coordinate_source`/`coordinate_uncertainty_m`/`notes`
  (mirrors the columns already on `Locations`), so well coordinates
  carry the same kind of provenance trail as location coordinates do.
- **New script**: `scripts/ingest/register_well_coordinates.R` /
  `register_well_coordinates(con, coords_csv = "data/raw/wells/dhakal_well_coordinates.csv")`
  -- applies coordinates to existing `Wells` rows, matched by
  `well_name`. Idempotent in the same spirit as the other
  `register_*` scripts: only fills a well's coordinate when its
  `latitude` is currently `NULL`, never overwrites; rows referencing
  an unknown `well_name` warn and are skipped rather than silently
  dropped. Wired into `run_pipeline.R` right after
  `register_well_network(con)`, under the same `RUN_INGEST$well_network`
  flag.
- **Verified end-to-end on a scratch copy of `geochem_operational.sqlite`**:
  schema migration -> `register_well_network()` (17 Production_Port_Links
  now populate from the user's filled-in CSV; 0 Port_Injection_Links,
  since no injection well has a `port_name` yet) -> `register_well_coordinates()`
  (16 wells got coordinates, 2 skipped with the name-mismatch warnings
  described above) -> `export_geopackage()`. Scratch copy deleted after
  testing.
- **New GeoPackage layer**: `well_flow_network` in
  `scripts/ingest/export_geopackage.R`, mirroring the existing
  `hydraulic_gradients` linestring-building pattern but reading from
  `vw_well_flow_network` and joining `Wells` coordinates on both the
  production and injection side. Deliberately placed *before* the
  `Hydraulic_Gradients` section's early `return()`s so it still runs
  even on a database without gradients calculated yet. **Currently
  exports 0 rows** -- real coordinates and production-side port
  routing now exist, but zero injection wells have a `port_name` in
  `dhakal_well_network.csv` yet, so `Port_Injection_Links` (and thus
  the view) is empty. Wired in now so lines appear automatically the
  moment injection-side port assignments are added -- **this is the
  single remaining blocker to getting any lines in the GeoPackage at
  all**, more fundamental than the SB2/SB3 well-identity gap above.
- **Bug found and fixed while testing this** (pre-existing, exposed
  only once `Wells` rows with `NULL` coordinates existed for the first
  time): `vw_wells_gis` (`scripts/analysis/create_analysis_views.R`)
  had no `WHERE latitude IS NOT NULL` filter, so a `NULL`-coordinate
  well produced a `NULL` `geom_wkt`, which crashed
  `export_geopackage()`'s `wells` layer entirely with an opaque
  "missing value where TRUE/FALSE needed" error (from `st_is_valid()`
  returning `NA` on the resulting empty geometry). Fixed by adding the
  missing `WHERE` clause.
  **Note for future editors**: `create_analysis_views.R` also has CRLF
  line endings; a multi-line `edit` on it silently failed here too, and
  was ultimately fixed with a targeted `readLines()`/`writeLines(sep="\r\n")`
  round-trip in R rather than the `edit` tool, when even single-line
  `edit` calls kept mismatching (worth trying that approach directly
  next time a CRLF file resists the usual one-line-at-a-time
  workaround).

## Session 7 updates (2026-09-05, continued): ArcGIS-digitized wells + power-plant polygons

User digitized two new layers in ArcGIS by overlaying satellite imagery
and the Dhakal figure (saved to `data/raw/arcgis/dhakal .shp/` --
note the literal space in the folder name):
`Steamboat_power_plant_locations.shp` (5 polygons, attribute
`Powerplant` = `G1`/`G2`/`G3`/`SBHR`/`SB2/3`, source CRS
WGS84/Pseudo-Mercator EPSG:3857) and `Steamboat_wells_dhakal.shp` (12
new well points: `PW 2-3`, `PW 2-5`, `PW 3-1/2/3/4`, `IW-1`, `IW-4`,
`IW-5`, `IW-6`, `OW-2`, `2-1`). This is the first genuinely spatial
(non-tabular) source ingested into the project, and it directly answers
the previously-unresolved "which production wells feed SB2/SB3"
question from earlier this session.

- **Cross-validated the digitization method itself** before trusting
  it for new wells: `IW-1`/`IW-4`'s digitized points landed 44 m / 40 m
  from the independently-NBMG-sourced coordinates for their canonical
  names (`45-28`/`35-28`) -- good agreement, used as the basis for
  trusting the new, otherwise-unverifiable points (`IW-5`/`IW-6`,
  `PW 2-x`, `PW 3-x`, `OW-2`, `2-1`).
- **New coordinates file**: `data/raw/wells/dhakal_wells_arcgis.csv`
  (well_name, latitude, longitude, coordinate_source=
  `arcgis_satellite_overlay`, coordinate_uncertainty_m, notes). Applied
  via a second call to `register_well_coordinates(con, coords_csv = ...)`
  in `run_pipeline.R`, run *after* the NBMG pass so NBMG's
  higher-confidence coordinates for `45-28`/`35-28` are never
  overwritten (confirmed in testing: those two were correctly skipped
  as "already had a coordinate").
- **`register_well_coordinates.R` extended with alias fallback**: if a
  coordinate row's `well_name` isn't a literal `Wells.well_name`, it
  now also checks `Well_Aliases` (e.g. so a CSV row for `IW-5` resolves
  to canonical `46-28`'s `well_id`) -- this is what let `46-28` finally
  get a real coordinate (the earlier NBMG `46-28-2` guess never
  actually applied, since it didn't match any `Wells.well_name`).
- **Real duplicate-well bug found and fixed while testing this**: three
  rows left in `dhakal_well_network.csv` purely as documentation
  (`IW-1`/`IW-4`/`IW-5`, each noting "canonical name is X, alias
  already seeded") had no `port_name` and thus nothing to link -- but
  `register_well_network.R` didn't check `Well_Aliases` before
  deciding a `well_name` was new, so it silently created *duplicate*
  `Wells` rows named `IW-1`/`IW-4`/`IW-5` alongside the real canonical
  `45-28`/`35-28`/`46-28` rows the schema-seed step had already
  created. Fixed by (a) deleting those three now-redundant documentation
  rows from the CSV -- the alias relationship is already fully captured
  by `Well_Aliases` and the canonical `Wells` rows, nothing was lost --
  and (b) making `register_well_network.R` alias-aware the same way
  `register_well_coordinates.R` now is, so this can't recur from any
  future alias-named CSV row. Re-verified with a from-scratch scratch
  database after both fixes: no duplicate `well_name` values, `46-28`
  correctly received `IW-5`'s coordinate.
- **New well/port assignments in `dhakal_well_network.csv`**: `PW 2-3`,
  `PW 2-5` -> production / port `SB2`; `PW 3-1/2/3/4` -> production /
  port `SB3` (assigned by direct name correspondence with the
  `Sampling_Ports` names, not a guess); `OW-2` -> `monitor` (from the
  "Observation Well" prefix, not independently confirmed); `2-1` -> role
  left blank (no PW/IW/OW prefix, genuinely ambiguous -- **flagged for
  user confirmation**, not guessed); `IW-6` gets a coordinate but still
  no `port_name` (this data doesn't reveal which port feeds it -- tried
  spatial containment and nearest-polygon heuristics, both inconclusive/
  too weak to use, see below).
- **Flagged for user review, NOT auto-corrected**: the earlier
  `PW-1`/`PW-2`/`PW-3` rows (role=production, port=`Galena 1`, filled
  in by the user in session 6) use a different naming pattern (`PW-1`
  vs. `PW 2-1`) than these newly-confirmed real `PW 2-x`/`PW 3-x`
  wells tied to `SB2`/`SB3` -- they may be mislabeled/superseded
  now that the real SB2/SB3-side naming scheme is known, but were left
  as-is rather than silently deleted or merged.
- **Tried and rejected as a port-assignment method**: checked whether
  any well point falls spatially `st_within` a plant polygon (0 did --
  the polygons are plant/pad footprints, not well-cluster boundaries)
  and nearest-polygon-by-distance (too confounded to trust: even known
  injection wells with no real SB2/SB3 tie were "nearest" to the
  `SB2/3` polygon simply because it's centrally located in the well
  field). Neither used for `well_role`/`port_name` decisions.
- **New schema file**: `database/schema/06_facility_areas_schema.R` --
  `Facility_Areas` (facility_area_id, facility_name UNIQUE, geom_wkt
  TEXT [POLYGON/MULTIPOLYGON, reprojected to EPSG:4326 on ingest],
  crs, source, notes) -- the project's first polygon-geometry table;
  everything before this (`Locations`/`Wells`/`Sampling_Ports`) was
  point-only. Also migrates `Sampling_Ports.latitude`/`longitude`/
  `coordinate_source`/`coordinate_uncertainty_m` onto the existing
  table (ports previously had no coordinate at all).
- **New script**: `scripts/ingest/register_facility_areas.R` --
  reads the shapefile directly with `sf::st_read()` (not a CSV, since
  the payload is real polygon geometry), reprojects to EPSG:4326,
  inserts into `Facility_Areas` (idempotent on `facility_name`), and
  fills each corresponding `Sampling_Ports` row's coordinate from that
  polygon's centroid (idempotent: only if `latitude` is currently
  `NULL`). Mapping: `G1`/`G2`/`G3`/`SBHR` -> the identically-purposed
  Sampling_Ports (`Galena 1`/`Galena 2`/`Galena 3`/`SBHR`); `SB2/3` (one
  combined polygon) -> **both** `SB2` and `SB3` get the same centroid,
  an explicit, documented approximation (`coordinate_uncertainty_m =
  150`, vs. 75 for the four single-port polygons) since the source
  polygon can't be split into two independent fixes.
- **New GeoPackage layer**: `facility_areas` (polygon) in
  `export_geopackage.R`, alongside the existing point/line layers.
  Verified exporting all 5 polygons correctly.
- **`well_flow_network` still exports 0 rows** -- this session added
  real coordinates for 10 more wells and 6 ports, and 6 new
  Production_Port_Links (the `PW 2-x`/`PW 3-x` wells), but *zero*
  injection wells have a `port_name` yet, so `Port_Injection_Links` is
  still empty and the view has nothing to chain through. This remains
  the single blocker to any lines appearing in the GeoPackage --
  unchanged from last session, just worth re-stating since so much
  else got resolved around it this session.
- Verified end-to-end (schema x2, `register_well_network()`,
  `register_well_coordinates()` x2, `register_facility_areas()`,
  `create_analysis_views()`, `create_gis_views()`, `export_geopackage()`)
  against a from-scratch scratch copy of `geochem_operational.sqlite`;
  scratch copy deleted after testing. `Wells` count in the GeoPackage
  `wells` layer went from 73 -> 99 (26 more coordinate-having wells:
  16 NBMG-matched last session + 10 ArcGIS-digitized this session).
- **Not yet done**: the shapefiles and new CSVs live under `data/raw/`,
  which is gitignored by default -- per the established pattern (see
  Session 4 notes), any of these that should be version-controlled need
  the same manual `git add -f` treatment, not done automatically here.

## Session 8 updates (2026-09-05, continued): real production->port->injection network from Dhakal Figure 5

User corrected two wrong assumptions from session 7 and supplied the
actual Dhakal et al. (2025) Figure 5 image ("Steamboat geothermal
complex configuration with average flow rates and temperatures in
2024"), which is the authoritative source for the whole network --
superseding all earlier name-pattern guesses.

- **`vw_well_flow_network` redesigned into two segment views**
  (`vw_production_to_port`, `vw_port_to_injection`) in
  `database/schema/05_well_network_schema.R`, because the single
  chained view could only return rows where BOTH a
  `Production_Port_Links` row AND a `Port_Injection_Links` row existed
  for the same port -- with zero injection links (before this
  session), it was structurally guaranteed to return 0 rows forever.
  The two segment views let real, partial data (production->port)
  render immediately without waiting on the harder-to-source
  injection-side assignment. `vw_well_flow_network` (full chain) is
  kept for when both legs are confirmed for the same rows.
- **`SB2`/`SB3` merged into one `SB2/3` port**, correcting the
  session-6 guess that split them by well-naming pattern alone. Both
  Figure 5 and the user's own digitized power-plant polygon
  (`Steamboat_power_plant_locations.shp`) show ONE combined port/pad.
  `register_well_network.R` now has a one-time, idempotent migration
  step that merges any pre-existing separate `SB2`/`SB3`
  `Sampling_Ports` rows (and repoints their links) into `SB2/3` on
  every run -- safe to re-run, no-ops once merged.
- **Full production->port->injection network transcribed from Figure
  5** into `data/raw/wells/dhakal_well_network.csv` (superseding all
  earlier partial/guessed port assignments):
  - Lower Steamboat: `{78-29, HA-4, PW-1, PW-2, PW-3}` -> `Galena 1`;
    `{PW 2-1, PW 2-3, PW 2-5, PW 3-1, PW 3-2, PW 3-3, PW 3-4}` ->
    `SB2/3`. Combined Galena 1 + SB2/3 (615 + 941 = 1556 kg/s, exact
    mass-balance match) -> `{IW-1, IW-4, IW-5, IW-6}` (via their
    canonical names `45-28`/`35-28`/`46-28`/`IW-6`) -- **each
    injection well gets two separate link rows (one per port), not a
    merged single flow**, per the user's explicit clarification that
    Lower Steamboat's two ports stay distinguishable/separate from
    each other even though they feed the same injection wells.
  - Middle Steamboat: `{14A-33, 34-32, 44-32, 44A-32}` -> `Galena 3` ->
    `{23-33RD, 43-33}` (454 kg/s) **and also** `{42A-32, 21-32}` --
    confirmed by the user that Middle (Galena 3) and Upper (SBHR)
    genuinely share this second injection pair (the vertical connector
    in the figure is real, not a rendering artifact); this is
    different from Lower Steamboat, which the user confirmed stays
    separate between its own two ports.
  - Upper Steamboat: `{13-5R, 21-5R, 21B-5R, 23-5, 83B-6R, 83C-6ST1}`
    -> `SBHR` -> `{42A-32, 21-32}` (794 kg/s, shared with Galena 3
    above); `{24-5, 41-5}` -> `Galena 2` -> `64A-32` (136 kg/s, a
    separate arrow from Galena 2's other output).
  - `IW-2`/`IW-3` deliberately left with no port: **not** in Figure 5's
    2024 flow diagram at all, consistent with the TFT Compliance
    Reports showing them Idle / Plugged & Abandoned respectively --
    absence here reflects real inactive status, not missing data.
  - New well identified from Table 1 text alone (not previously in the
    ArcGIS wells layer): `PW 2-1` (Lower Steamboat / SB2/3) -- role and
    port known from literature, but still no coordinate.
  - Minor well-name spelling differences noted between Figure 5 and
    the paper's own Table 1 (its production well groupings by thermal
    zone: Upper/Middle/Lower Steamboat) and NOT merged/reconciled
    automatically: `13-5R` (Table 1: `13-5RD`), `83B-6R` (`83B-6RD`),
    `83C-6ST1` (`83C-6`), `23-33RD` (Table 1 doesn't list it at all;
    NBMG's own coordinate match was for a plain `23-33` -- still
    flagged, not resolved, in `dhakal_well_coordinates.csv`).
- **Confirmed distinct, not superseded** (per explicit user
  correction): `PW-1`/`PW-2`/`PW-3` (Galena 1) and
  `PW 2-x`/`PW 3-x` (SB2/3) are genuinely different, separately-located
  wells despite the similar naming -- earlier sessions' "may be
  mislabeled/superseded" flag on `PW-1/2/3` was wrong and has been
  removed from the CSV notes.
- **`export_geopackage.R` rewritten**: `well_flow_network`'s single
  layer replaced with `production_to_port` and `port_to_injection`
  (line layers built the same way as `hydraulic_gradients`, joining
  each view's endpoints to `Wells`/`Sampling_Ports` coordinates). Also
  added `source_arcgis_power_plant_locations` and
  `source_arcgis_wells_dhakal` layers that repackage the user's
  original shapefiles as-is (full original attributes, e.g.
  `Shape_Leng`/`Shape_Area`/`Powerplant`), reprojected to EPSG:4326,
  distinct from the derived `Facility_Areas`/`Wells` tables built from
  them -- so the exact source data handed off is always retrievable,
  not just its processed form.
- **Verified end-to-end on a from-scratch scratch copy**: schema x2,
  `register_well_network()` (24 production links, 15 injection links,
  no duplicate `Wells.well_name` values), `register_well_coordinates()`
  x2, `register_facility_areas()` (all 5 ports now have a centroid
  coordinate, including the merged `SB2/3`), `export_geopackage()` --
  `production_to_port` exports 15 real lines (9 of 24 links still lack
  a well coordinate on one end: `PW-1/2/3`, `PW 2-1`, `13-5R`,
  `21B-5R`, `83B-6R`), `port_to_injection` exports 14 real lines (the
  15th, `Galena 3 -> 23-33RD`, is missing only because `23-33RD` itself
  still has no coordinate -- the flagged NBMG name-mismatch above).
  Scratch copies deleted after testing; **not yet run against the real
  `geochem_operational.sqlite`**.

## Session 9 updates (2026-09-05, continued): well-log schema, parser, and staging pipeline

Built the well-log ingestion path requested for future 3-D subsurface
modeling (depth, water level, slotted interval, elevation, geologic
formation), designed as a reusable function/pipeline stage for any
future batch of well logs, not just the 12 on hand.

- **`data/raw/ndwr/Ormat_well_logs/` (12 NDWR "WELL DRILLER'S REPORT"
  PDFs) checked for extractable text**: only 1 of 12 (`146403.pdf`)
  has a text layer at all, and it is OCR'd with visible recognition
  noise; the other 11 are pure scanned images (0 extractable
  characters) -- OCR would be needed and remains blocked in this
  sandbox (same constraint flagged for the NDEP PRR scans in earlier
  sessions). **`146403.pdf` is not even a Steamboat well** (it's
  "NVGD-MW1" near Gerlach, NV, a different Ormat project) -- kept only
  as a validated parser test fixture, not ingested as Steamboat data.
- **Deliberately reuses existing Wells columns** rather than
  duplicating them: location (`latitude`/`longitude`), elevation
  (`elevation_m`), total depth (`total_depth`), and slotted/screened
  interval (`top_perforation`/`bottom_perforation`) all already
  existed on `Wells` -- the new pipeline only *fills* those (when
  `NULL`), never adds parallel columns. "Static water level" (a
  one-time driller's-report reading, not a time series) is written
  into the existing `Water_Level_Observations` table with
  `method = 'driller_report'`, for the same reason.
- **New schema** (`database/schema/07_well_logs_schema.R`):
  `Well_Log_Documents` (one row per source PDF -- file hash for
  idempotency, whatever lat/lon/depth/slot-interval/static-water-level
  a parse or cross-reference found, `match_method`, verbatim OCR text
  for human review, caveat `flags`) and `Well_Lithology` (structured
  depth-interval formation data, `well_id`/`depth_from_ft`/
  `depth_to_ft`/`description` -- schema exists but is deliberately left
  EMPTY by automation for now; see lithology note below).
- **New reusable parser**: `scripts/ingest/helpers/parse_well_log_pdf.R`
  / `parse_well_log_pdf(path)` -- label-anchored regex extraction
  (well name, county, lat/lon, depth drilled, cased depth, static
  water level, perforation/slot interval, completion date) tolerant of
  the specific OCR noise patterns observed (e.g. digit/letter `0`/`O`
  confusion, corrected with a flagged substitution rather than
  silently). Sanity-checks lat/lon against a Nevada bounding box and
  flags (does not silently "fix") anything outside it -- caught a real
  OCR error this way (`146403.pdf`'s longitude misread as `-719.4...`
  instead of `-119.4...`). **Deliberately does NOT parse the
  lithology/formation table** -- its multi-column layout gets
  word-wrapped and interleaved by OCR (columns bleed across rows),
  a real table-structure-recovery problem needing a
  `pdftools::pdf_data()`-based positional parser, not attempted here
  (same class of gap flagged for the NDEP TFT Appendix D tables
  earlier). The raw OCR text is returned/stored verbatim instead, for
  a human to read directly.
- **New ingestion script**: `scripts/ingest/ingest_well_logs.R` --
  `ingest_well_logs(con, log_dir = ...)` processes any directory of
  these PDFs (not hardcoded to today's 12), tries the parser, and
  *regardless* of text-layer status also cross-references the
  filename (assumed to be the NDWR log number) against the
  already-ingested NDWR WellLogQuery basin tables (TM/PV htm exports)
  for owner/PLSS-location/coordinates/completion date -- this is how
  7 of the 11 scanned files still got real coordinates despite zero
  OCR. Idempotent on `(file_path, file_hash)`.
- **Identity is NOT guessed**: an NDWR cross-reference only ever
  supplies a bare owner name (e.g. "ORMAT", "ORMAT NEVADA") plus PLSS
  location -- never a specific well name like "78-29" -- so
  `Well_Log_Documents.well_id` stays `NULL` for all 12 documents.
  `promote_well_log_documents(con, map_csv = "data/raw/ndwr/
  well_log_document_map.csv")` is a separate, human-driven promotion
  step (mirrors `promote_staged_ndep.R`'s philosophy exactly) that
  only fills `Wells`/`Water_Level_Observations` once a person supplies
  a `log_number -> well_name` mapping; the CSV currently exists but is
  empty (header only) since no confident matches exist yet.
- **Verified end-to-end** on a scratch copy: `ingest_well_logs()`
  (12 processed, 1 text-layer, 7 cross-referenced, re-run correctly
  skips all 12), and the promotion mechanism (tested with a temporary
  synthetic well/mapping, confirmed it fills `top_perforation`/
  `bottom_perforation` and inserts a `Water_Level_Observations` row
  correctly, then removed). Scratch copy deleted after testing.
- **Applied to the real `geochem_operational.sqlite`** (already backed
  up earlier this session): schema created, all 12 documents staged
  (0 promoted, as expected with an empty mapping file).
- Wired into `run_pipeline.R` as `RUN_INGEST$well_logs` (`TRUE` in
  profiles 1/2, `FALSE` in 3), sourcing `07_well_logs_schema.R`
  alongside 01-06 and calling `ingest_well_logs()` +
  `promote_well_log_documents()` in its own stage.
- **Next step for this thread**: to get anything beyond bare
  owner/location out of these logs, either (a) get OCR working in a
  non-sandboxed session, or (b) a human reads the scanned PDF images
  directly and fills in `well_log_document_map.csv` with confirmed
  `log_number -> well_name` pairs -- at which point
  `promote_well_log_documents()` already knows what to do with them.

## Session 10 updates (2026-09-05, continued): OCR unblocked, well-log parser hardened

User asked to revisit OCR "in a non-sandboxed R session" -- turned out
the *tool* sandbox restriction (not the R session identity) was the
actual blocker, and it was fixable rather than a hard wall as prior
sessions assumed.

- **Root cause found and fixed**: `tesseract`'s `.onLoad` calls
  `rappdirs::user_data_dir()` to find/create a cache directory for
  trained-language data, which on this machine resolves to
  `C:\Users\<user>\AppData\Local\...` -- outside the project, so the
  sandbox blocks the `dir.create()`. `rappdirs::user_data_dir()`
  checks the `R_USER_DATA_DIR` environment variable *first*, before
  falling back to the OS path. Setting
  `Sys.setenv(R_USER_DATA_DIR = "<path inside project>/.tesseract_cache")`
  **before** `library(tesseract)` redirects the cache into the
  project and the package loads cleanly. Wrapped as
  `.ensure_tesseract()` in `parse_well_log_pdf.R` so this happens
  automatically and only once per session.
- **`parse_well_log_pdf.R` substantially rewritten** with real OCR
  support (`.ocr_pdf()`: renders each page via `pdftools::pdf_convert()`
  at 400 dpi, then `tesseract::ocr()`) and, critically, **ground-truthed
  against the user's own scanned images** for logs 125850, 123802, and
  103616 (the user attached photos of the actual forms) -- this is
  what separates real fixes from guesses in what follows:
  - **Lat/lon now has three fallback levels**, tried in order,
    because different forms carry it differently: (1) a labeled
    `Latitude:`/`Longitude:` field (most forms); (2) an unlabeled,
    often handwritten-looking annotation elsewhere on the page for
    forms where the label doesn't survive OCR near the value at all
    (`.scan_any_latlon()` -- validated on 125850, landing within
    ~100-150 m of the true 39.38951/-119.76694); (3) UTM Easting/
    Northing conversion (`.extract_utm_latlon()`, NAD83 UTM Zone 11N
    -> WGS84 via `sf::st_transform()`) for forms that leave the
    decimal lat/lon blank entirely and only fill in UTM -- confirmed
    on 123802's real form (Latitude/Longitude fields genuinely blank;
    UTM E=263623 converts to -119.7445, matching the expected
    Steamboat-cluster location exactly). `latlon_method` on the
    output records which level actually supplied the value.
  - Longitude auto-corrected (with a flag, not silently) when found
    positive in the 113-121 magnitude range -- confirmed necessary:
    103616's real form prints "119.75474" with no minus sign at all.
  - **Confirmed, NOT fixable**: OCR sometimes misreads individual
    digits even when the right field is correctly located -- e.g.
    103616's true Depth Drilled/Cased is 552/552 ft (from the scanned
    image), but came back as 582/852 at 300 dpi. Bumping render
    resolution to 400 dpi fixed this specific case (552/552 came back
    correctly at 400 dpi) but this is not guaranteed in general;
    depth/water-level/perforation numbers from OCR should be
    spot-checked for anything depth-critical, not trusted blindly.
  - Lithology table extraction remains a best-effort, explicitly
    UNVALIDATED heuristic (`lithology_intervals` attribute) -- the
    real multi-column tables still don't reconstruct reliably from
    OCR text alone; raw OCR text is always kept for human review.
- **`ingest_well_logs.R`**: added a `force_reprocess` parameter
  (deletes existing `Well_Log_Documents` rows for the directory before
  re-parsing) since the PDFs' file hash doesn't change when only the
  *extraction logic* improves -- needed to actually pick up the new
  OCR path for files already staged (without it) in session 9.
- **Re-ran against both a scratch copy and the real
  `geochem_operational.sqlite`** with `force_reprocess = TRUE`: all 12
  documents now have `has_text_layer = 1` (OCR succeeded on all of
  them) and all 12 now have coordinates (previously only 7, via the
  NDWR log-number cross-reference; OCR/UTM conversion supplied the
  other 5). Confirmed 5 of the 12 (`146238`-`146241`, `146403`) are
  genuinely NVGD-prefixed Gerlach-area wells (lat ~40.28-40.34),
  **not** Steamboat -- consistent with session 9's finding for
  `146403` alone, now confirmed for the other 4 too via their own
  OCR'd well names/coordinates.
- **Still unresolved / not attempted**: no well_id promotion happened
  (`well_log_document_map.csv` is still empty -- OCR gives location
  and rough construction numbers, not a confident specific-well
  identity like "78-29"); reliable structured lithology-interval
  extraction; and generalizing `.extract_utm_latlon()`'s hardcoded
  UTM Zone 11N assumption if this parser is ever pointed at well logs
  outside northwestern Nevada.

## Session 10 continued: spatial matching attempt for the 7 Steamboat well logs

With coordinates now in hand for all 12 well logs (see above), tried
nearest-neighbor matching against (a) this project's own `Wells`
table (99 coordinate-having rows) and (b) the much larger statewide
NBMG `Geothermal_Wells.csv` (262 rows in the Steamboat bounding box)
to see if any of the 7 real Steamboat-area logs (excluding the 5
confirmed-Gerlach ones) could be confidently identified. Confirmed:
all 7 genuinely fall within the Steamboat field (lat 39.38-39.41,
lon -119.74 to -119.77).

- **One strong candidate**: log `123802` sits only **18 m** from
  NBMG's "Industrial Production Well 43-33" (Ormat) -- by far the
  tightest match found. Caveat worth resolving before promoting it:
  the log's own OCR'd "PROPOSED USE" checkbox says "Monitor," while
  NBMG lists 43-33's function as "Production" -- possibly the same
  well being permitted for a secondary monitoring use, or a
  dedicated small monitor well drilled immediately adjacent to 43-33.
  Not written to `well_log_document_map.csv` -- flagged for the user
  to confirm first (18 m is well within plausible GPS/digitization
  noise for either explanation, so it isn't dispositive on its own).
- **Everything else is "in the neighborhood," not confidently
  identified** -- distances of 54-1450 m to a named well/point,
  which is too far to claim identity in a densely-drilled field
  (real distinct wells routinely sit 100-500 m apart here). Nearest
  named features for reference (user asked to have these "pointed
  to" rather than guessed):
  - `102799` (39.38797, -119.7477): nearest USGS "Auger Hole" test
    holes (~120-150 m, unlikely candidates -- 1960s-era shallow
    holes) and Ormat's "Well No. 21-33" thermal gradient well (196 m).
  - `103616` (39.40739, -119.7547): nearest is "Herz Domestic Well
    1/2" (54-70 m) -- almost certainly coincidental proximity, not
    identity: this log's owner is "Ormat Nevada," not the Herz family,
    and its OCR'd address is 1565 Wedge Pkwy. Likely a distinct,
    not-yet-cataloged Ormat monitor well built near the Herz
    property.
  - `125850` (39.38952, -119.767): nearest is Ormat's "Injection Well
    21-32" (147 m).
  - `125851` (39.38822, -119.7675): nearest is Ormat's "Well No.
    64-32" (83 m, P&A).
  - `27731` (39.39797, -119.7538): nearest are several 1986-era
    SBGeo, Inc. wells -- "Injection Well No. 3" (133 m, P&A),
    "Observation Well No. 3/4" (165-177 m, In Use). Consistent with
    this log's own completion date (8/15/1986, per the earlier NDWR
    cross-reference) and SBGeo being the original 1986-era Steamboat
    operator (per Dhakal et al. 2025's development history) -- this
    is very likely one of SBGeo's original observation/injection
    wells from that era, just not confidently which specific one.
  - `27732` (39.39436, -119.7538): nearest are SBGeo's "Production
    Well No. 2" (98 m, In Use) and "Observation Well No. 1" (137 m,
    In Use).
- **Not done**: writing any of these into `well_log_document_map.csv`
  -- even the 18 m match is presented as a strong lead for the user
  to confirm, not silently promoted, consistent with this project's
  standing rule to never guess a specific-well identity from
  proximity/owner-name evidence alone.

## Session 11 updates (2026-09-05, continued): well-log/NBMG date cross-check, data-availability chart, well-log promotion, README/website/notebook refresh

Large multi-part follow-up session covering well-log identity
resolution, a new "data availability through time" reporting layer, two
real bugs found/fixed along the way, and a documentation/website pass.

- **Well log 123802 vs. 43-33: confirmed NOT a match.** Cross-checking
  `data/raw/nbmg/Geothermal_Wells.csv` by BOTH location and completion
  date (previously only location had been checked) shows 123802 was
  completed 9/24/2015 (NDWR log-number cross-reference, permit
  WL150094) while 43-33 -- its closest NBMG neighbor at just 19.5 m --
  was drilled in 2007, an 8-year gap. Applying the same location+date
  check to the other 6 real Steamboat logs found exactly one comparably
  tight lead: log 27731 (completed 8/15/1986) sits 133 m from NBMG's
  "Injection Well No. 3" (SBGeo, completed 8/8/1986, one week apart).
  Per the user's judgment, 1986-era Steamboat drilling moved fast enough
  that this is more likely a genuinely distinct well than the same well
  misdated -- **not** written to `well_log_document_map.csv`.
- **All 7 real (non-Gerlach) Steamboat well logs now registered as
  provisional `Wells` rows** via new `register_provisional_well_logs()`
  in `scripts/ingest/ingest_well_logs.R` (wired into `run_pipeline.R`
  right after `promote_well_log_documents()`), named
  `"Unidentified Well (NDWR Log <log_number>)"`, `well_role='unknown'`,
  `coordinate_source` recording OCR-vs-NDWR-crossref provenance. This
  makes the real coordinate/depth/perforation/static-water-level data
  visible/mappable instead of stranded in `Well_Log_Documents` staging,
  without claiming any confirmed identity. Applied to the real
  `geochem_operational.sqlite` (backed up first to
  `database/archive/geochem_operational_pre_provisional_wells_<ts>.sqlite`).
- **Two real bugs found and fixed while building this:**
  1. **`promote_well_log_documents()` and the new
     `register_provisional_well_logs()` both stored an unparseable OCR
     completion-date string (e.g. `"OF en"`) or a `Sys.time()`
     ("today") fallback directly as a `Water_Level_Observations`
     timestamp** -- caught by inspecting the new data-availability
     chart, which showed an implausible "most recent water level
     observation: today." Fixed with a new `.safe_completion_date()`
     helper (tries several date formats, then a bare-4-digit-year
     fallback, else `NA` -- skips the observation row entirely rather
     than inventing a date) in both functions. Two already-inserted bad
     rows deleted from the operational database.
  2. **`Sampling_Events.date` mixes two different numeric epoch
     conventions within the same column**: recent rows use Excel-serial
     (days since 1899-12-30), but ~723 of 759 rows are actually
     Unix-epoch-days (days since 1970-01-01) -- e.g. raw value 6502
     parses to a nonsensical 1917-10-19 under the Excel assumption, but
     is exactly correct for 1987-10-21 under the Unix-epoch-day
     assumption, which matches that row's own `external_event_id`
     (`"SB10_1987-10-21"`). Root cause (which ingest script wrote the
     bad rows) is **not yet identified** -- flagged for follow-up, not
     fixed at the source. Worked around read-only in the new
     `.parse_mixed_event_date()` (in `scripts/analysis/
     data_availability.R`), which trusts a `YYYY-MM-DD` suffix on
     `external_event_id` over the ambiguous numeric column whenever one
     is present (749 of 759 rows have one).
- **New "data availability through time" reporting layer**
  (`scripts/analysis/data_availability.R`,
  `compute_data_availability()`/`plot_data_availability()`/
  `build_data_availability_outputs()`) -- a sideways (horizontal)
  bar/Gantt-style chart, one bar per source spanning its earliest to
  latest dated record, colored by data type (continuous logger /
  discrete event / external time series). Covers chemistry sampling
  events, water level observations, temperature/conductivity logger
  observations, live USGS discharge, historic USGS specific
  conductance, NOAA weather, and photo-linked field observations.
  Deliberately excludes well-log completion dates (too irregular/OCR-
  noisy to trust as a real range). Wired into `run_pipeline.R`'s export
  stage unconditionally (read-only reporting, no `RUN_INGEST` flag) --
  writes `data/derived/data_availability/data_availability.csv` and
  `output/figures/data_availability_timeline.png`.
- **New notebook**: `notebooks/05_data_inventory_and_well_network.qmd`
  -- the living reference for the data-availability chart and the
  well/facility flow network + well-log identity-matching work (which
  didn't have a natural home in `01`, which is specifically about the
  conductivity/Cl workstream). Rendered successfully end-to-end against
  the real operational database. Note for future editors: this
  project's notebooks execute with the *notebook's own directory*
  (`notebooks/`) as the working directory when rendered via `quarto
  render` (Quarto project `execute-dir` default), not the repo root --
  `05`'s setup chunk uses a `file.exists()`-based fallback between
  `"database/..."` and `"../database/..."` to work either way; consider
  applying the same pattern to `01`-`04` if they're ever rendered from
  a different starting directory than whatever made them work
  originally.
- **Leaflet maps on the website (`website/data.Rmd`, `website/results.Rmd`)
  reworked**: previously showed only `Wells` with a bare `"Well: <id>"`
  popup. Now show `well_name` (falling back to `"Well <id>"` only when
  genuinely unnamed) colored by `well_role`, **plus a new layer for
  springs/seeps/other `Locations`** (previously absent entirely) with
  their own popups and a toggleable layer control. Backing CSV export
  in `run_pipeline.R` extended (`well_sample.csv` now includes
  `well_name`/`well_role`, filtered to non-null coordinates; new
  `locations_sample.csv` added for the springs/seeps layer). Both CSVs
  regenerated directly against the real operational database this
  session (not just the next full pipeline run).
- **`scripts/pipeline_report.Rmd` extended**: table-counts list expanded
  to include `Conductivity_Observations`, `Sampling_Events`,
  `Lab_Analyses`, `Isotope_Analyses`, `Well_Log_Documents`,
  `Sampling_Ports`, `Production_Port_Links`, `Port_Injection_Links`,
  `Facility_Areas` (previously only 5 core tables); new "Data
  Availability" section embedding the chart above; new "Well & Facility
  Flow Network Summary" section (wells by role, production wells per
  port). Test-rendered successfully against the real operational
  database.
- **README.md substantially expanded**: new "Data Availability
  Reporting" and "Well & Facility Flow Network" top-level sections; new
  rows in the "New data-drop locations" table (conductivity loggers,
  well-log PDFs, well-network CSVs, well-coordinate CSVs, ArcGIS
  shapefiles); a "Status (2026-09-05)" note added to "PHREEQC
  Integration" flagging that `scripts/phreeqc/09_build_phreeqc_tables.R`
  exists but is **not wired into `run_pipeline.R`** and was not audited
  this session -- next major integration priority once the well-network
  and sampling-frequency threads stabilize; new "Interactive Entry
  Point" / "Manual Confirmation / Promotion Steps" / "Version-
  Controlling New Raw-Data Files" subsections under "User Data
  Ingestion," consolidating patterns that were previously only
  documented ad hoc in AGENTS.md session notes (the `register_*`/
  `promote_*` staging philosophy, and the `git add -f` requirement for
  tracking hand-maintained CSVs inside the gitignored `data/raw/`).
- **`2-1` confirmed and merged into `PW 2-1`** (user: "2-1 is PW 2-1,
  just another name; PW-1 is its own name but with other aliases").
  Found the DB already had two separate `Wells` rows for this (well_id
  82 = `PW 2-1`, no coordinate; well_id 111 = `2-1`, with a real
  ArcGIS-digitized coordinate) -- confirmed well_id 111 had zero
  dependent rows in any link/observation table, then: added a
  `Well_Aliases` row (`PW 2-1` -> `2-1`, `alias_type='other'`, the
  schema's `CHECK` only allows `dhakal_diagram`/`uic_permit`/
  `historical_gs_number`/`ndwr_permit`/`other`) to
  `data/raw/wells/well_aliases.csv`; deleted the redundant `Wells` row
  for well_id 111; removed the now-superseded standalone `2-1` row from
  `data/raw/wells/dhakal_well_network.csv`; re-ran
  `register_well_network()`/`register_well_coordinates()`, which
  resolved `2-1`'s coordinate onto canonical `PW 2-1` (well_id 82) via
  the alias-fallback mechanism built in session 7. `PW-1/2/3` remain
  confirmed distinct from `PW 2-x`/`PW 3-x` (no change needed -- already
  correctly noted as distinct in `dhakal_well_network.csv` since session
  8). `docs/data/well_sample.csv` re-exported to reflect the merge.
- **Not done this session** (deferred, not forgotten): the docs/
  literature/ PDFs commit-to-git question is still open; root-causing
  the `Sampling_Events.date` dual-epoch
  bug; auditing/wiring up `scripts/phreeqc/09_build_phreeqc_tables.R`;
  none of this session's file changes have been committed/pushed to git
  yet (several touch CRLF files -- `scripts/run_pipeline.R`,
  `scripts/ingest/ingest_well_logs.R`, `scripts/pipeline_report.Rmd`,
  `README.md`, `website/results.Rmd` -- all edited via a
  `readLines()`/`writeLines(sep="\r\n")` round-trip this session since
  the `edit` tool's exact-string matching intermittently failed against
  them for reasons not fully diagnosed, consistent with -- but somewhat
  worse than -- prior sessions' CRLF caveats for `run_pipeline.R`
  specifically).

## Session 12 updates (2026-09-06): full website overhaul, references page, critical render_site() data-loss bug fixed

User requested a full website redesign (more technical/narrative tone,
fewer small bulleted sections, live-data-driven paragraphs, a dedicated
References page, and explicit "what's next" framing for PHREEQC/Cl-SC
calibration/potentiometric-transport modeling), plus a git commit/push
excluding literature PDFs.

- **All 6 website pages rewritten** (`website/index.Rmd`,
  `project.Rmd`, `pipeline.Rmd`, `data.Rmd`, `results.Rmd`,
  `about.Rmd`) plus a **new `references.Rmd`** (added to the navbar):
  consolidated dozens of small emoji-bulleted sections into longer
  flowing paragraphs; added a hero banner and live-computed "stat card"
  summary (`index.Rmd`, pulling real counts from `docs/data/*.csv` at
  render time -- wells/springs mapped, temperature/conductivity/water-
  level reading counts, lab analyses); embedded the session-11 data-
  availability chart on the homepage; added an explicit three-objective
  framing (outflow characterization, Cl-conductivity calibration,
  potentiometric/transport mapping) matching this project's actual
  thesis scope; added three `.callout-box.future` sections on
  `results.Rmd` stating exactly where PHREEQC, Cl-SC calibration, and
  ArcGIS potentiometric/transport interpolation each stand today (none
  presented as done -- PHREEQC is an unwired starter script, Cl-SC
  calibration is built/self-tested but waiting on real overlapping
  chloride samples, and the ArcGIS interpolation step hasn't been built
  at all yet).
- **New theme**: `website/styles.css` rewritten with a geothermal-
  themed palette (deep blue-green + rust/amber accents) layered on the
  existing "flatly" Bootstrap theme, serif headings, a hero-banner
  class, stat-card grid, and styled callout boxes; `_site.yml` updated
  with the References nav entry and a GitHub icon link.
- **New `references.Rmd`**: full bibliographic citations (not re-hosted
  PDFs) for Dhakal et al. (2025, verified via web search: *Forty Years
  of Production from the Steamboat Geothermal Field: Numerical Model
  Update*, 50th Stanford Geothermal Workshop, SGP-TR-228), Klein,
  Johnson & Spielman (2007, verified: *Exploitation at Steamboat,
  Nevada...*, GRC Transactions Vol. 31 -- corrected from this file's
  earlier paraphrased title), Sorey & Spielman (Cl-flux GRC papers,
  cited with an honest caveat that the exact 2008/2017 bibliographic
  details are from project working notes and not independently
  re-verified this session), White et al. (1964, USGS PP 458-B), White
  (1968, USGS PP 458-C), Cohen & Loeltz (1964, USGS WSP 1779-S), Mariner
  & Janik (flagged explicitly as "citation under review" rather than
  guessed), plus the public agency/software sources (NDEP, NDWR, NBMG
  ArcGIS Geothermal_Wells dataset with its real URL, USGS, NOAA,
  PHREEQC, R ecosystem). Per the user's explicit instruction, no
  literature PDFs were added to the repo -- sources are cited, not
  re-hosted.
- **Critical, previously-undiscovered bug found and fixed**:
  `rmarkdown::render_site("website")` actively deletes any file under
  `docs/` (the site's `output_dir`) that has no corresponding source in
  `website/`'s own input tree -- this is standard site-generator
  cleanup behavior, but it collided catastrophically with this
  project's pattern of having `run_pipeline.R` write chart-backing CSVs
  directly into `docs/data/` for the Rmd chunks to read at render time.
  Compounding this: `website/data/`, `website/database/`, and
  `website/scripts/` turned out to be stale (dated June 9, i.e.
  3-months-old), accidentally-committed duplicate copies of this
  project's real `data/`, `database/`, and `scripts/` directories,
  sitting *inside* the website source folder -- every site rebuild was
  silently overwriting freshly-exported `docs/data/*.csv` files with
  these ancient duplicates (explaining several stale numbers this
  session, like a "Wells: 73" count that had already grown to 117).
  Deleted all three stale directories (confirmed zero unique content
  first -- they were exact, longstanding duplicates). But removing them
  fully exposed the deeper problem: with no `website/data/` left to
  partially mask it, `render_site()` deleted `docs/data/` **in its
  entirety**, since nothing in `website/`'s input tree referenced it at
  all. **Root-cause fix**: `scripts/run_pipeline.R`'s CSV-export block
  was refactored into a new `export_website_data_files(con)` function,
  now called *twice* -- once immediately before `build_website()` (so
  the Rmd charts render against real data) and once immediately after
  (so the CSVs still exist afterward, surviving `render_site()`'s
  cleanup, for direct download or the next pipeline stage). Verified
  end-to-end: ran the export -> render -> export sequence directly and
  confirmed all 9 `docs/data/*.csv` files survive with correct row
  counts after the full sequence completes.
- Also fixed a smaller bug of this session's own making: `project.Rmd`
  referenced `temp_path <- "docs/data/temp_sample.csv"` (missing the
  `../` prefix every other page's chunks use) -- silently fell back to
  its "data will appear after export" placeholder text instead of
  erroring, which is how it went unnoticed until a deliberate check.
- **`results.Rmd`'s interactive `ggplotly()` temperature chart** was
  embedding the *entire* ~200k-row temperature record inline in the
  page (20 MB rendered HTML) -- thinned to every 15th point per logger
  (`group_by(logger_id) %>% slice(seq(1, n(), by = 15))`), cutting
  `results.html` to ~1.4 MB with no visible change to the plotted
  pattern.
- `docs/database/`, `docs/scripts/` (the corresponding stale copies
  that had been committed into the *published site output* itself, not
  just the website source) are now correctly gone from git's tracked
  tree as well, following the same deletion.
- **Second related bug, same root cause**: the data-availability figure
  embedded on the new homepage was referenced from `output/figures/`,
  which is entirely gitignored (rebuildable scratch space) -- meaning
  it would 404 on the live GitHub Pages site even though it rendered
  fine locally. Fixed by having `export_website_data_files()` also copy
  it to `docs/figures/data_availability_timeline.png` (creating that
  directory every call, since `render_site()`'s cleanup deletes it too)
  and pointing `index.Rmd` at that copy instead.
- Not done this session: `docs/data/qc_summary.csv` (written by
  `scripts/qc/qc_data_integrity_checks.R`, not currently read by any
  website page) was not added to the new `export_website_data_files()`
  double-call pattern -- low priority since nothing displays it, but
  worth folding in if a future page starts using it, for the same
  reason the other nine files needed it.

## Session 13 updates (2026-09-06, continued): Timeline page, GRC poster/QR integration, logger maps, a real data-loss incident, and a systemic CRLF bug

Large follow-up to Session 12's website overhaul, covering a real photo/
video-driven Timeline page, integrating the user's own GRC poster
(co-authored with Cary Lindsey), two independent critical bugs found and
fixed (one causing real, unrecoverable data loss), and a project-wide
line-ending audit the user explicitly requested.

- **New Timeline page** (`website/timeline.Rmd`, added to the navbar):
  dated entirely from each asset's own embedded EXIF capture timestamp
  (and GPS, where present) rather than a remembered date -- covers 2022
  steaming-ground onset through the 2026-02 Lindsey et al. publication.
  Real photos viewed directly (via resized thumbnails under the `read`
  tool's 5 MB limit) to write accurate captions rather than guessing
  from filenames alone; corrected mid-session per user feedback that the
  well was capped *shortly after* the June 2025 eruption, not in
  January 2026 (confirmed against Lindsey et al.'s text: "the eruption
  briefly generated a geyser-like column... before the pipe was capped
  ... discharge did not cease but instead shifted laterally"). A second
  video (a January 2026 "walkaround" of the steaming fissure) was
  later removed per user request, folded into the existing photo
  caption as prose instead of its own embed.
- **`ingest_image_locations.R` extended to scan video files** (mp4/mov/
  m4v) for embedded GPS via exiftool, alongside the still-image formats
  it already handled. Tested against all 7 real 2025-2026 event assets
  on a scratch DB copy: correctly extracted the one real GPS fix
  present (a Dec-2025 photo) and cleanly skipped the six files with no
  location tag (most drone/phone video checked so far carries no
  embedded GPS at all) rather than erroring -- confirms the pipeline
  is ready for future geotagged video, though these particular clips
  still need a manual coordinate/station code in
  `image_location_map.csv` like any un-geotagged photo would.
- **Critical bug #1 -- real, unrecoverable data loss.** Calling
  `rmarkdown::render_site("website")` directly (bypassing
  `run_pipeline.R`'s wrapper) deleted ~26 of the ~29 files then in
  `docs/literature/` -- a user-maintained, entirely untracked folder of
  reference PDFs with no git history to recover from -- because
  `render_site()`'s standard cleanup deletes anything under its
  `output_dir` with no counterpart in the site's own input tree, the
  same bug class already fixed for `docs/data/`/`docs/figures/` in
  Session 12 but never extended to literature. Not recoverable from the
  Recycle Bin either (R's file deletion bypasses it). Disclosed to the
  user immediately and in full (exact file list, root cause, no
  minimizing); the user re-attached the files from their own Downloads
  folder. **Fixed at the root**: `build_website()` in `run_pipeline.R`
  now backs up `docs/literature/` to a temp directory before calling
  `render_site()` and restores it verbatim afterward, living inside the
  function itself (not just a gated caller) so the protection applies
  regardless of how/where `build_website()` is invoked. Verified twice
  against the real, now-32-file `docs/literature/` (the user also added
  a few more references while re-attaching) across multiple real
  renders this session. `docs/literature/` is also now explicitly
  gitignored (previously just untracked by omission) -- consistent
  with `references.Rmd`'s own stated citation-not-rehosting policy, and
  necessary anyway since it's genuinely huge (~431 MB, mostly full-
  resolution 1960s USGS plate scans).
- **Critical bug #2 -- `results_files/` gitignore collision.** A bare
  `results_files/` rule (intended for some other, no-longer-existent
  folder) was matching `docs/results_files/` too, since gitignore
  patterns with no leading slash match at any depth -- this is the
  knitr figure-output folder `results.Rmd`'s plots render into, so the
  Results page's second chart (temperature-by-logger boxplot) was
  silently never committed and appeared broken on the live GitHub Pages
  site, exactly matching the user's bug report. Fixed by removing the
  rule (confirmed via `find` that no other `results_files` directory
  exists anywhere in the repo) and committing `docs/results_files/` for
  the first time.
- **Critical bug #3 -- systemic CRLF doubling, found via a project-wide
  audit the user explicitly requested ("do a brief crlf check").** Root
  cause: on this Windows R installation, `writeLines(x, con, sep =
  "\r\n")` opens a text-mode connection that itself auto-translates
  every `\n` to `\r\n`; passing an explicit `"\r\n"` separator gets its
  own trailing `\n` translated a second time, silently doubling the
  carriage return to `\r\r\n`. This is exactly what broke
  `website/timeline.Rmd`'s YAML front matter earlier this session
  (pandoc fell back to rendering the literal `title:`/`output:` text
  instead of parsing it, and the page's `<title>` fell back to the
  knit filename) -- and a full-repo scan (`grep -U $'\r\r'`) found the
  same corruption, silently tolerated by pandoc so it never visibly
  broke rendering, in `website/{about,data,index,pipeline,project,
  results}.Rmd`, `_site.yml`, `styles.css`, and `run_pipeline.R`
  itself. **Also briefly corrupted `.gitignore` mid-session** while
  fixing the `results_files/` bug above, which silently stopped it
  from ignoring anything at all (including `data/raw/` and the
  `.sqlite` databases) until caught by `git status` unexpectedly
  showing files that should have been invisible. Fixed everywhere by
  stripping all stray/doubled CR then rewriting with a plain `"\n"`
  separator (letting Windows perform the single, correct translation
  itself) instead of an explicit CRLF separator -- **this is now the
  standing rule for any future CRLF round-trip on this project**,
  documented permanently in README.md's Troubleshooting section, not
  just here. Verified clean via a repeated full-repo scan and a real
  re-render (all page titles correct, `docs/literature/` still intact,
  zero remaining corruption).
- **Aggressive `&mdash;` reduction, especially on the Pipeline page per
  explicit request.** Went from dozens of instances across all six
  original pages down to zero anywhere on the site, converting each to
  a colon, semicolon, comma, or parenthetical depending on context.
- **GRC poster integration.** Read the user's actual poster PDF
  (`docs/literature/GRC_2026_Steamboat.pdf`, co-authored with Cary
  Lindsey) directly for its real content rather than guessing: title,
  authors, the chloride mass-balance formula, the ~27 L/s current
  thermal-inflow estimate (vs. the 60 L/s / 45-90 L/s range Sorey &
  Spielman 2017 reported for 2008-2016), the r = -0.68 paired-logger
  correlation, and the conduit-reactivation-not-new-source conclusion.
  Added as a full citation in `references.Rmd`, a substantive (clearly
  poster-stage, not pipeline-verified) finding on `results.Rmd`, and a
  tie-in sentence in `project.Rmd`.
- **QR code**: generated three versions with the `qrcode` R package in
  `website/assets/qr/` (themed, print-safe black-on-white, and a
  captioned poster-ready PNG with the URL beneath), all pointing at the
  live GitHub Pages URL -- confirmed live and reachable via `webfetch`
  before generating. New "Scan to Follow This Work" section on
  `about.Rmd` explains the poster connection.
- **Logger layers on both leaflet maps** (`data.Rmd`, `results.Rmd`):
  temperature loggers (amber dots) and conductivity loggers (hollow
  rust rings), each its own toggleable group, backed by new
  `temp_logger_locations.csv`/`cond_logger_locations.csv` exports in
  `export_website_data_files()`. Confirmed real co-location at SBRR
  (both logger types share the identical coordinate) directly from the
  database rather than assuming it.
- **USGS live-gauge link**: added the user-supplied direct URL for
  station 10349300's live monitoring-location page (continuous gage
  height, co-located with the SBRR conductivity logger) to
  `references.Rmd`, `data.Rmd`, and the Overview page.
- **Sorey citations split and verified**: the previous vague, unverified
  "2008 and 2017 papers referenced in project working notes" placeholder
  is now two full, independently-read citations -- Sorey & Spielman
  (2008, GRC Transactions, Vol. 32, "Thermal-Water Discharge from
  Steamboat Hills Geothermal System") and Sorey & Spielman (2017,
  Geothermics 69, "Rates of Thermal Water Discharge from the Hot Water
  Geothermal System Beneath the Steamboat Hills in Western Nevada,
  USA") -- both read directly from the PDFs the user placed in
  `docs/literature/`.
- **Visual polish**: photo-based hero banner (real eruption photo with
  a readable gradient overlay), a "live/growing" badge, a featured-
  finding callout on the homepage tied to the poster result, and subtle
  hover states on stat cards/callouts/timeline media.
- **Video compression**: the two raw event videos (originally ~125 MB
  combined) re-encoded with the `av` R package (854 px width, 15 fps,
  libx264) to ~14.7 MB total for `website/assets/video_compressed/`,
  installed after confirming no system `ffmpeg` binary exists anywhere
  on this machine (the `av` package bundles its own). Original full-
  resolution photos and videos relocated from `website/assets/` into
  `data/raw/images/image_drop/` (gitignored, the pipeline's proper raw-
  media home) rather than committed at full size.
- **Not done this session**: `notebooks/01`-`05` were reviewed for
  relevance but not edited -- none reference website structure directly
  enough to need updating; the photo-location workflow notebook
  (`04_photo_location_workflow.qmd`) is the closest candidate for a
  future video-support addendum but was left as-is pending a real
  geotagged-video example to document. All work this session verified
  against the real `geochem_operational.sqlite` and the real
  `docs/literature/`, not scratch copies, given the website-focused
  (not schema-migration-focused) nature of the work.

## Session 14 updates (2026-09-06): PHREEQC geochemical modeling wired in

Built the full PHREEQC integration planned this session (plan file
`2026-09-06-1307-plan.md`), porting the pattern from the user's IGNIS
project (`utils_phreeqc.R`/`07_run_phreeqc.R`) into this project's
per-stage-function/`run_pipeline.R` conventions, replacing the old
never-wired `scripts/phreeqc/09_build_phreeqc_tables.R` (wrong database
file, own `dbConnect()`, hardcoded 8-analyte charge balance,
`overwrite = TRUE` data loss), and extending it with mixing, inverse
modeling, and gas-phase equilibria that IGNIS's own scripts don't have.

- **New files**: `scripts/phreeqc/utils_phreeqc.R` (SOLUTION-block
  generation, `system2()` execution, SELECTED_OUTPUT parsing, the
  6-database registry with temp/TDS-based auto-recommendation, fluid-
  type classification, automated interpretation text -- schema/table
  names adapted throughout, e.g. `l.site_type` in place of IGNIS's
  `l.prospect`, since this project batches PHREEQC runs by
  `Locations.site_type` per this session's confirmed decision, not a
  prospect concept it doesn't have); `08_build_phreeqc_tables.R`
  (`build_phreeqc_solutions(con)`, `get_phreeqc_eligible(con)`, real
  charge balance via `lab_analyte_map.R`'s charge/molar_mass, idempotent
  upsert); `09_run_phreeqc.R` (`run_phreeqc_pipeline()` with
  per-sample fallback-database retry + `PHREEQC_Run_Failures` logging,
  `run_phreeqc_multi()`, `view_phreeqc_results()`, temperature-sweep
  geothermometry, activity-based Na/K geothermometers);
  `10_run_phreeqc_mixing.R` (pure-R two-end-member conservative Cl
  mixing fractions + PHREEQC MIX-block predicted-vs-observed
  comparison, `demo_mixing_model()`); `11_run_phreeqc_inverse.R`
  (PHREEQC `INVERSE_MODELING` mixing + mineral mass-transfer,
  `demo_inverse_model()`); `12_run_phreeqc_gas_phase.R` (CO2/H2S
  `GAS_PHASE` degassing equilibria, `demo_gas_phase()`);
  `run_phreeqc_analysis.R` (single entry point,
  `run_phreeqc_analysis_pipeline(con, mode = ...)`,
  `demo_phreeqc_analysis()` runs all three synthetic self-tests).
- **New schema**: `database/schema/08_phreeqc_schema.R` --
  `PHREEQC_Solutions`, `PHREEQC_Results`, `PHREEQC_Temp_Sweep`,
  `PHREEQC_Run_Failures`, `PHREEQC_Mixing_Runs`/
  `PHREEQC_Mixing_Fractions`/`PHREEQC_Mixing_Results`,
  `PHREEQC_Inverse_Models`/`PHREEQC_Inverse_End_Members`/
  `PHREEQC_Inverse_Results`, `PHREEQC_Gas_Phase_Runs`/
  `PHREEQC_Gas_Phase_Results`. Also enables the previously-disabled
  `Chemistry_Parameters` stub in `01_define_schema.R` (left that file
  untouched; the table is instead created fresh here) and populates it
  from `lab_analyte_map.R`. **Real bug hit and fixed while building
  this**: SQLite treats a bare `As` column name as the `AS` keyword --
  `PHREEQC_Solutions.As` (arsenic) needed `[As]` bracket-quoting in the
  `CREATE TABLE` DDL to avoid a silent "near As: syntax error".
- **Wired into `run_pipeline.R`**: new `RUN_ANALYSIS` flag list
  (deliberately separate from `RUN_INGEST`, since this isn't data
  ingestion), `RUN_ANALYSIS$phreeqc` (default `FALSE` -- calls a slow
  external executable per sample, opt-in only). When `TRUE`, runs
  `build_phreeqc_solutions(con)` + `run_phreeqc_pipeline(con)`
  (speciation/SI only) right after `create_analysis_views(con)`.
  Mixing/inverse/gas-phase stay manual-invocation-only always (never
  auto-run), consistent with `promote_staged_ndep.R`'s philosophy of
  never guessing which real samples are meaningful end-members.
  `qc_data_integrity_checks.R` extended with a new check reading
  `PHREEQC_Run_Failures` (feeds a `phreeqc_run_failures` count into the
  QC summary) alongside its existing (now-actually-firing)
  `PHREEQC_Solutions` completeness/charge-balance check.
- **Real, substantive bug found and fixed via real-data testing (not
  just the synthetic self-tests)**: `database/schema/
  lab_analyte_map.R`'s `phreeqc_name` for `SO4` and `Si` were the
  PHREEQC *species/gfw* names ("SO4", "SiO2") rather than the actual
  PHREEQC *element* names ("S", "Si") that `SOLUTION` blocks require --
  confirmed by running the real pipeline against a scratch copy of
  `geochem_operational.sqlite` and seeing `WARNING: Could not find
  element in database, SO4`/`SiO2` in the raw `.pqo` output, which
  silently dropped sulfate and silica from *every* PHREEQC run (all
  databases, not just LLNL) until fixed. `format_solution_block()`'s
  `as_unit_lookup` extended with `SO4 = "SO4"` to emit the correct
  `S  <value>  as SO4` directive (mirrors the existing `Si  <value>  as
  SiO2` pattern). This class of "does the generated PHREEQC input even
  use real element names" bug would never have been caught by the
  synthetic self-tests alone (which happened to only exercise
  `phreeqc.dat`, not `llnl.dat`, before this) -- worth remembering that
  self-tests validate syntax/plumbing, not necessarily every database's
  naming quirks.
- **Also investigated and resolved as NOT a bug**: `Calcite`/
  `Aragonite`/`Dolomite` SI came back as PHREEQC's `-999.999` "undefined"
  placeholder for all 8 real eligible samples -- traced this to a
  genuine data gap (none of the 8 currently-eligible samples have a
  lab-measured `Alkalinity` value at all, so no carbonate/HCO3 input
  ever reaches the `SOLUTION` block), not a llnl.dat-specific quirk as
  initially suspected. Will start populating automatically once
  alkalinity titrations are added to the lab dataset for these samples
  -- no code change needed.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_phreeqc_<timestamp>.sqlite`):
  schema migration applied, `PHREEQC_Solutions` built (820 rows, 8
  complete/812 incomplete -- incomplete rows are logged with a specific
  missing-field reason via `get_phreeqc_eligible()`, not silently
  dropped), and the real speciation/SI pipeline run end-to-end against
  the 8 eligible real samples (fumarole/seep/spring/transect/well site
  types) using the auto-selected LLNL database (Steamboat's real
  reservoir temperatures exceed 100C) -- 208 real `PHREEQC_Results`
  rows now exist, e.g. quartz/chalcedony SI near equilibrium for 7 of 8
  samples (`interpret_phreeqc_results(con)` surfaces this automatically
  as supporting the quartz geothermometer). QC re-run cleanly afterward
  (`phreeqc_run_failures = 0`, no convergence failures).
- **Mixing/inverse/gas-phase self-tested against synthetic end-members**
  (per this session's confirmed decision, since real Cl chemistry still
  doesn't overlap the conductivity logger deployment closely enough to
  name confident real thermal/meteoric end-members -- see the
  Conductivity Logger section above): all three
  (`demo_mixing_model()`/`demo_inverse_model()`/`demo_gas_phase()`, or
  together via `demo_phreeqc_analysis()`) run PHREEQC to completion
  without error. Getting there required real debugging, not just
  writing the self-tests: (a) the initial synthetic "meteoric"
  end-member was charge-imbalanced by ~26% (an arithmetic error --
  divided instead of multiplied by equivalent weight -- in this
  session's own hand-picked test values, unrelated to any pipeline
  code), fixed by rebalancing its `Alkalinity`; (b) PHREEQC's
  `INVERSE_MODELING` needs an explicit `-balances` sub-block for any
  conservative tracer (Na/Cl/K/Mg here) not already tied to a `-phases`
  entry, or it fails outright with "Not possible to balance solution N
  with input uncertainties" even when every solution's own charge
  balance is well within tolerance -- `format_phreeqc_inverse_input()`
  now defaults to `balance_elements = c("Na","Cl","K","Mg")`; (c) even
  with that fix, the synthetic inverse-model scenario still finds 0
  feasible solutions due to a genuine, documented PHREEQC quirk (a
  ~1e-9 numerical residual on the unused methane/C(-4) redox couple,
  "ERROR: equality not satisfied for C(-4)") -- `demo_inverse_model()`
  now explicitly reports this as a known execution-plumbing pass with 0
  models found, not a false "it works" or a hidden failure; (d) the gas-
  phase self-test's first attempt used `total_pressure_atm = 1.0` (pure
  CO2 at 1 atm), which is *far* above the synthetic solution's own CO2
  fugacity, so a `fixed_pressure` `GAS_PHASE` starting from zero gas
  moles correctly never exchanges any gas (not a bug -- a `fixed_pressure`
  gas phase only exsolves/dissolves gas once the solution's own fugacity
  reaches the target) -- fixed by using an atmospheric CO2 partial
  pressure (`10^-3.5` atm) instead, which now visibly degasses the
  synthetic solution and raises its pH from 6.0 to ~9.
- **Known limitations, honestly documented in code comments** (not
  hidden): `parse_phreeqc_inverse_output()` is a best-effort, line-
  anchored regex parser of PHREEQC's free-text inverse-modeling output
  (PHREEQC does not punch inverse-model solutions to `SELECTED_OUTPUT`)
  -- always cross-check the raw `.pqo` file for anything
  decision-critical; `parse_phreeqc_gas_output()`'s moles/pressure
  columns are gas-phase *totals* from `-gas true`, exactly correct only
  for a single-gas-component phase (fine for the CO2-only default here,
  not rigorously per-component for a genuinely multi-gas mixture).
- **Not done this session** (deferred): no new Quarto notebook for this
  workstream (would mirror notebook `01`'s role for the sampling-
  frequency work) -- README's new "PHREEQC Geochemical Modeling"
  section and `results.Rmd`'s updated callout serve as the written
  record for now; `docs/data/qc_summary.csv`'s still-separate-from-
  `export_website_data_files()` gap (flagged since Session 12) remains
  unaddressed; DEMO database was not rebuilt/exercised with the new
  PHREEQC stage (verified instead via a scratch copy of the real
  operational DB plus the real DB itself, consistent with how schema-
  migration work has been verified in prior sessions); this session's
  file changes are **not yet committed/pushed to git** (touches several
  CRLF files -- `README.md`, `website/results.Rmd`,
  `scripts/run_pipeline.R`, `scripts/qc/qc_data_integrity_checks.R`,
  `database/schema/lab_analyte_map.R`, and the new
  `scripts/phreeqc/11_run_phreeqc_inverse.R` -- all edited via the
  established `readLines()`/`writeLines()` [default `"\n"` separator,
  letting Windows do the single correct `\r\n` translation itself, per
  the Session 13 CRLF rule] round-trip since the `edit` tool's
  exact-string matching intermittently failed against them, same
  caveat as every prior CRLF-file session).

## Session 15 updates (2026-09-06, continued): NDEP+field PHREEQC run -- real alkalinity/unit bugs found and fixed

User asked to run PHREEQC speciation, charge-balance QC, and geothermometry
on existing NDEP data plus field spring/well chemistry. Investigating why
only 8 samples were eligible (see Session 14) surfaced three real,
substantive bugs in the NDEP ingest path, not just a PHREEQC-layer gap.

- **Bug 1 (fixed): NDEP's pH/temperature live in `Lab_Analyses`, not
  `Field_Measurements`.** `ndep_analyte_map.R` correctly maps "pH
  Field/Lab"/"Temp Field/Lab" to analytes `pH`/`temperature`, but
  `ingest_ndep.R` writes everything -- field parameters included -- into
  `Lab_Analyses`. `build_phreeqc_solutions()` (Session 14) only checked
  `Field_Measurements` for these, so every NDEP sample looked like it had
  zero pH/temperature data. Fixed by pulling pH/temperature from both
  tables (preferring `Field_Measurements` when both exist). This alone
  raised PHREEQC-eligible samples from 8 to 233.
- **Bug 2 (fixed): NDEP's minor/trace analytes are stored in mixed units**
  (the same analyte, e.g. `SiO2`/`As`/`B`/`Fe`/`Li`/`Mn`, appears with
  both `ug/L` and `mg/L` rows) because `ingest_ndep.R`'s comment
  "Convert units (if needed)" was never actually implemented.
  `build_phreeqc_solutions()` was naively averaging raw values across
  units -- a ~1000x risk for whichever rows were "wrong" relative to
  others in the average. Fixed by converting every row to mg/L (per its
  own `units` column) before any aggregation.
- **Bug 3 (fixed, the big one): NDEP's authoritative alkalinity parameter,
  "Total Alkalinity as CaCO3", was never ingested at all.** Traced this by
  reading the raw source file directly
  (`data/raw/ndep/NormalizedData.csv`, which still has the original
  `CHARACTERISTICNAME`): `ndep_analyte_map.R` instead mapped BOTH
  "HCO3 as CaCO3 (mg/L)" and "HCO3 as HCO3 (mg/L)" to a single clean
  `HCO3` analyte code. Verified these are the exact same 647 measurement
  events reported in two unit conventions (ratio consistently ~0.82,
  matching the true CaCO3/HCO3 equivalent-weight ratio 50.05/61.02) --
  not independent values -- and that the *actually*-ingested `HCO3`
  values (for the main NDEP source_id) kept whichever raw name happened
  to be encountered first (in practice, the CaCO3-based number, silently
  mislabeled as if it were true HCO3 mg/L). CO3 as CaCO3/CO3 as CO3 show
  the identical duplicate pattern (also unresolved, but CO3 is
  negligible at these near-neutral pHs and isn't fed to PHREEQC anyway).
  **Fix**: added a `conversion_factor` column to `ndep_analyte_map.R`
  (default 1 for every existing row) and a new row mapping "Total
  Alkalinity as CaCO3 (mg/L)" -> clean analyte `Alkalinity`, with
  `conversion_factor = 1.2189` (61.017/50.05) to convert CaCO3-basis mg/L
  to HCO3-basis mg/L, keeping the `Alkalinity` code internally consistent
  with `format_solution_block()`'s fixed `as HCO3` clause everywhere
  else in the project. `parse_ndep_chemistry.R` now multiplies both
  `value` and `detection_limit` by this factor. Re-running `ingest_ndep.R`
  against the real (backed-up) operational database inserted 736 new
  `Alkalinity` rows (range 20-361 mg/L, plausible) -- a previously
  entirely-missing parameter, not a duplicate-cleanup.
- **Bug 4 (fixed, found because Bug 3's fix didn't move the needle at
  first): `lab_analyte_map.R`'s `Alkalinity` row had `charge = 0,
  molar_mass = NA`**, which silently excluded it from every charge-balance
  calculation in `build_phreeqc_solutions()` even after real Alkalinity
  data existed (charge-balance math filters `charge != 0`). Since
  Alkalinity is now stored project-wide as HCO3-mass-equivalent mg/L, the
  correct row is `charge = -1, molar_mass = 61.017` (HCO3's own molar
  mass) -- fixed. This is what actually made the charge-balance numbers
  improve: median imbalance for NDEP's 225 now-complete samples dropped
  from ~60% (an artifact of missing alkalinity, not real chemistry) to
  **0.7%**, with 164 of 225 now passing the standard <=5% QC threshold.
  FIELD's own spring/well samples still have no lab-measured Alkalinity
  at all (a genuine, separate field-sampling gap, not a bug) and
  correctly still flag.
- **Real results now in the database** (after backing up to
  `database/archive/geochem_operational_pre_ndep_alkalinity_<ts>.sqlite`):
  233 samples processed through `run_phreeqc_pipeline(con)` (225 NDEP
  "background" wells/creeks, plus the 8 real thermal FIELD samples from
  Session 14), 6,283 total `PHREEQC_Results` rows, 0 convergence
  failures. The 225-sample NDEP batch didn't converge with the
  auto-recommended LLNL database (tuned for high-T geothermal, not a
  large dilute-water batch) but succeeded cleanly on the SIT fallback --
  exactly the scenario the fallback-database logic was built for.
  `interpret_phreeqc_results(con)` now reports real, substantive
  findings: 96 of 233 samples near calcite equilibrium, 16
  calcite-supersaturated (scaling-relevant), 113 undersaturated
  (dilute/meteoric), and 8 samples (the real thermal ones) near quartz
  equilibrium. **Na/K activity-based geothermometry is only physically
  meaningful for the 8 genuinely thermal samples** (measured field
  temperature 59-162C) -- there it gives sensible, textbook-correct
  reservoir-temperature estimates of 154-256C (Giggenbach) / 154-243C
  (Fournier), systematically *above* measured discharge temperature as
  expected for a cooling/diluting outflow path. Applying the same
  geothermometer to the 225 dilute, cold (median 11C) NDEP background
  creek samples gives nonsensical 300-390C estimates -- the method's
  water-rock-equilibrium assumption doesn't hold for shallow, dilute
  surface water, and these numbers were explicitly flagged as not
  physically meaningful rather than reported at face value.
- **Not resolved / flagged for later**: the duplicate `HCO3`/`CO3` rows
  described in Bug 3 still exist in `Lab_Analyses` as-is (harmless for
  PHREEQC today since neither code is consumed by
  `build_phreeqc_solutions()`, but a real underlying data-quality issue
  for any future use of those columns, e.g. `vw_major_ions`); FIELD's own
  historical "Alkalinity Total" raw values (from `lab_analyte_map.R`,
  independent of this session's NDEP fix) have not been independently
  verified to use the same as-HCO3 convention now enforced project-wide
  -- worth a spot-check before trusting FIELD-sourced Alkalinity numbers
  as tightly as the newly-fixed NDEP ones; `run_phreeqc_pipeline()`'s
  final "Result rows stored" summary count is approximate (not an exact
  DB count) specifically for batches that succeed via a fallback
  database rather than the first-choice one -- a minor, cosmetic
  under/over-count in the printed summary only, not in what's actually
  stored (confirmed the real per-batch "Stored N rows" messages and the
  final DB row count are both correct).
- Verified end-to-end against the real `geochem_operational.sqlite`
  (backed up first); not yet re-verified against a scratch copy before
  applying, unlike most other schema-migration sessions -- justified
  here since the changes are ingest-logic/mapping-table fixes rather
  than schema DDL, and the backup provides the same safety net.

## Session 16 updates (2026-09-06, continued): HCO3/CO3 duplicate cleanup, FIELD alkalinity ingestion bug, temperature-sweep geothermometry

Follow-up to Session 15's NDEP alkalinity fix: cleaned up the flagged
duplicate HCO3/CO3 rows, spot-checked FIELD's Alkalinity convention (per
Session 15's own flagged caveat), and ran the multicomponent
temperature-sweep geothermometer -- which surfaced a second, independent
instance of the same class of bug, this time in the FIELD lab-ingest path.

- **HCO3/CO3 duplicate cleanup (both NDEP pathways)**: confirmed the same
  duplicate-convention pattern also exists in `promote_staged_ndep.R`'s
  `sgs_analyte_map` (a plain named-vector map, no conversion factor, and
  -- separately -- **no dedup-before-insert at all**, unlike every other
  ingest script's `anti_join` pattern; this is what let source_id=7
  samples 827-831 accumulate 2 Lab_Analyses rows per analyte). Fixed
  both pathways the same way: `ndep_analyte_map.R`'s "HCO3 as CaCO3"/"CO3
  as CaCO3" rows now map to distinct, explicitly-excluded codes
  (`HCO3_as_CaCO3_dup`/`CO3_as_CaCO3_dup`, role='excluded') instead of
  colliding with the true-mass `HCO3`/`CO3` codes; `sgs_analyte_map`
  converted from a named vector to a tribble with the same
  `conversion_factor` mechanism, with "Alkalinity, Total (As CaCO3)" now
  mapping to `Alkalinity` (factor 1.2189, matching the main NDEP fix) and
  "Alkalinity, Bicarbonate (As CaCO3)" remapped to the same
  `HCO3_as_CaCO3_dup` exclusion code (it's a different SGS parameter than
  "Total," not a duplicate of it, but not needed now that "Total" is the
  authoritative source); added the missing `distinct()` +
  `anti_join(existing_lab_rows)` dedup to `promote_staged_ndep.R`'s
  Lab_Analyses insert. **Retroactive DB cleanup**: backed up first
  (`database/archive/geochem_operational_pre_hco3_cleanup_<ts>.sqlite`),
  deleted 1,411 old HCO3/CO3 rows for both source_ids, reset
  `Staging_NDEP_WQ.promoted_at` to NULL for all 190 previously-promoted
  rows, re-ran both `ingest_ndep.R` and `promote_staged_ndep(con)` --
  zero remaining per-sample duplicates confirmed on both source_ids
  afterward. **Bug found while verifying**: the newly-fixed PRR
  Alkalinity rows kept the raw `units` string `"mg/L CaCO3"` even after
  the value itself was correctly converted to HCO3-mass-equivalent --
  `build_phreeqc_solutions()`'s unit-normalization `case_when` doesn't
  recognize that string and would have silently excluded these 10 rows
  (falls to its `TRUE ~ NA_real_` branch). Fixed by setting
  `units = "mg/L"` whenever a non-1 `conversion_factor` was applied, and
  retroactively corrected the 5 already-affected rows directly.
- **FIELD Alkalinity was never being ingested at all -- a real parsing
  bug, not a field-sampling gap as Sessions 14-15 assumed.** Spot-
  checking FIELD's raw lab report (`data/raw/lab/RE26169388.csv`) per
  Session 15's own flagged caveat found the "Alkalinity Total" column
  explicitly labeled `mg/L CaCO3eq` in its units row -- the same
  CaCO3-vs-HCO3 mislabeling risk as NDEP. But tracing why literally zero
  FIELD Alkalinity rows existed in `Lab_Analyses` (not just low
  coverage) found something more fundamental: `ingest_lab.R`'s
  `normalize_lab_wide()` runs raw CSV headers through `make.names()`
  for R-safe column names (turning `"Alkalinity Total"` into
  `"Alkalinity.Total"`, space -> dot) and then used that *mangled* name
  as the join key against `lab_analyte_map$raw_name` (`"Alkalinity
  Total"`, with a space) -- guaranteed to never match, silently dropped
  by the subsequent `filter(!is.na(analyte))`. Any multi-word raw_name
  has this problem, not just Alkalinity -- confirmed "NO3 (as N)" was
  equally affected. **Fixed**: `normalize_lab_wide()` now preserves the
  original (pre-`make.names()`) header text as a separate lookup and
  restores it as the `analyte` value before returning, so the
  `lab_analyte_map` join downstream sees real raw text again. Added the
  same `conversion_factor` mechanism to `lab_analyte_map.R` (Alkalinity
  = 1.2189, everything else = 1) and wired it into `ingest_lab.R`'s
  chemistry-processing `mutate()`. Re-ran `ingest_lab.R` against the
  real (already-backed-up) database: **all 8 real thermal FIELD
  samples now have real Alkalinity** (112-339 mg/L, plausible) and NO3
  is now populated too, both previously silently empty for every FIELD
  sample ever ingested.
- **Real downstream effect, immediately visible**: rebuilding
  `PHREEQC_Solutions` and re-running `run_phreeqc_pipeline(con)` after
  this fix, `Calcite`/`Aragonite`/`Dolomite` saturation indices -- which
  Session 14 found undefined for literally all 8 real thermal samples
  and attributed to a genuine data gap -- now compute real, geologically
  meaningful values for 7 of the 8 (calcite mildly-to-moderately
  supersaturated, SI 0.3-1.8; dolomite more strongly so, SI 1.5-4.5,
  consistent with known carbonate-scaling behavior in these waters).
  Charge balance for these 7 samples is now excellent (all within
  ±3.1%, most under 1%). **One sample (815, SBW_0002) now fails to
  converge with any database** ("Model failed to converge for initial
  solution 1") -- a genuine PHREEQC numerical limitation given its real
  (newly-complete) chemistry, correctly caught and logged to
  `PHREEQC_Run_Failures` rather than silently dropped or crashing the
  batch; not chased further this session.
- **Temperature-sweep multicomponent geothermometry run and
  cross-checked** (`run_phreeqc_temp_sweep()`, 25-300C by 25C steps,
  LLNL database) against the 7 successfully-converging real thermal
  samples, and compared to the activity-based Na/K geothermometer from
  Session 15. The two methods diverge in a geologically informative,
  not contradictory, way: quartz/chalcedony equilibration temperatures
  come out *below* measured discharge temperature for every sample
  (e.g. quartz 52-127C vs. measured 59-162C), while Na/K comes out
  *above* it (154-256C) -- consistent with a deep, Na/K-equilibrated
  reservoir fluid whose silica signature has been partly reset toward a
  cooler, more dilute end-member en route to discharge (silica
  re-equilibrates/dilutes faster than the Na/K ratio). This is exactly
  the kind of independent evidence a real two-end-member mixing
  analysis (still pending real overlapping Cl end-members, see Session
  14) would want to formally test, not a discrepancy to resolve away.
- **Committed and pushed to `origin/main`** this session (see git log
  for the exact commit) -- first git commit covering the full PHREEQC
  integration arc (Sessions 14-16).
- **Not done / next steps**: `IW-2`/`IW-3`-style deferred items from
  earlier sessions remain untouched; mixing/inverse modeling on real
  Cl end-members still blocked on chemistry that overlaps the
  conductivity logger deployment (unchanged from Session 14); the
  `docs/data/qc_summary.csv` / `export_website_data_files()` gap
  (flagged since Session 12) remains unaddressed; DEMO database still
  not rebuilt with any of the PHREEQC-era schema/ingest changes;
  `Alkalinity, Hydroxide (As CaCO3)` (NDEP PRR, 14 rows) remains
  deliberately unmapped/kept-as-is (hydroxide alkalinity is negligible
  at these near-neutral pHs) -- a documented, low-priority gap, not
  forgotten.

## Session 17 updates (2026-09-06, continued): SBW_0002 convergence failure diagnosed and fixed

Investigated the single remaining `PHREEQC_Run_Failures` row from Session
16 (sample 815, SBW_0002) per user request.

- **Root cause confirmed, not a database quirk**: read the raw PHREEQC
  `.pqo` error text directly -- `"Alkalinity has not converged... Is
  non-carbonate alkalinity greater than total alkalinity?"`. Sample 815's
  pH (9.0) sits close to boric acid's pKa (~9.24), so a large fraction of
  its Boron (37.1 mg/L -- not even unusually high in absolute terms)
  ionizes to alkalinity-contributing borate, pushing PHREEQC's internally
  computed total alkalinity ~26% above the specified value. Confirmed
  this is a genuine chemistry issue, not a solver/database quirk, by
  testing all 5 registered databases (LLNL, SIT, Pitzer, phreeqc.dat,
  WATEQ4F) with the sample's full chemistry -- all 5 failed identically;
  dropping Boron alone (all else unchanged) converged cleanly on every one.
- **Real bug found in the existing boron-exclusion guard**:
  `format_solution_block()` already had a guard for exactly this failure
  mode (ported from IGNIS), but it used a crude `B (mg/L) > 0.5 *
  Alkalinity (mg/L)` ratio -- for sample 815 that's 37.1 vs 160.9, nowhere
  close to triggering, which is exactly why it slipped through in Session
  16. Replaced with a physically-grounded check: estimate borate's
  charge-equivalent contribution at the sample's actual pH via
  Henderson-Hasselbalch (pKa=9.24, a 25C screening approximation --
  PHREEQC itself computes the real speciation at the sample's true T/mu),
  and exclude boron when that estimated contribution exceeds 15% of the
  specified total Alkalinity. Verified against all 81 complete real
  samples carrying both B and Alkalinity: only sample 815 crosses the new
  threshold (23.8%); the next-highest sample sits at 7.0%, comfortably
  clear -- confirms the new guard is a real improvement, not just a
  differently-wrong threshold, and doesn't regress any other sample.
- **Applied and verified against the real `geochem_operational.sqlite`**
  (no separate backup needed -- purely a code fix, re-running
  `run_phreeqc_pipeline(con, sample_ids = 815)` after the fix converged
  cleanly and stored 26 real result rows, including previously-missing
  carbonate SI: Calcite 0.85, Aragonite 0.71, Dolomite 1.61, consistent
  with the mild-to-moderate supersaturation pattern already seen in the
  other 7 real thermal samples). `PHREEQC_Run_Failures` is now empty
  database-wide (0 rows, down from 1).
- **Not investigated / out of scope**: whether the lab-titrated "Total
  Alkalinity" value itself already implicitly includes some borate
  contribution from the sample's native pH at the time of titration
  (which would make separately specifying total B and total Alkalinity
  together a mild double-count in principle for boron-rich samples in
  general, not just the one that happened to fail) -- the exclusion
  approach sidesteps this without resolving it; worth keeping in mind if
  boron-Cl or boron-based tracer ratios ever become analytically
  important for this project's mixing-model work.

## Session 18 updates (2026-09-06, continued): PHREEQC reference notebook, two bugs found while rendering it

- **New notebook**: `notebooks/06_phreeqc_geochemical_modeling.qmd` --
  the living reference for the whole PHREEQC workstream, mirroring
  `01_conductivity_temporal_structure.qmd`'s role for the Cl-sampling-
  frequency work. Covers scientific motivation, architecture, the
  8->233 eligible-sample story, charge-balance/alkalinity bug fixes,
  real speciation/SI, the Na/K-vs-silica geothermometer divergence, and
  the still-synthetic-only mixing/inverse/gas-phase modes. Verified with
  a real `quarto render` against the operational database, not just
  written and assumed to work.
- **Bug found while rendering**: `build_phreeqc_solutions()` (and other
  `scripts/phreeqc/*.R` functions) `source()` other project files using
  paths relative to the project root. Quarto's project-level
  `execute-dir` default runs `.qmd` files with their own directory
  (`notebooks/`) as the working directory, so those internal `source()`
  calls broke. A plain `setwd()` in the setup chunk wasn't enough either
  -- knitr's `in_dir()` restores the working directory in between every
  chunk, silently reverting it. Fixed with
  `knitr::opts_knit$set(root.dir = ...)`, which is knitr's actual
  supported mechanism for this, matching `run_pipeline.R`'s own
  root-relative-paths convention.
- **Real bug found and fixed in `12_run_phreeqc_gas_phase.R`**: its
  `SELECTED_OUTPUT` block used `"-gas true"`, which is not a real
  PHREEQC keyword -- PHREEQC prefix-matched it against `-gases` (which
  takes gas component *names*, not a boolean) and warned `"Did not find
  phase, true"`, silently punching zero real gas-component columns.
  This had gone unnoticed through all of Session 14's building and
  testing because the aggregate `-pressure`/`"total mol"` columns
  `parse_phreeqc_gas_output()` already fell back to happened to be
  *exactly* correct for the single-gas-component demo case -- only
  showed up as a stray warning when rendering the new notebook surfaced
  the raw PHREEQC log text. Fixed to the real `"-gases <names>"`
  keyword, and extended the parser to use the resulting real
  per-component `g_<name>` columns to compute a genuine partial
  pressure per gas (`moles_i / total_moles * total_pressure`) -- now
  correct for a real multi-gas mixture, not just the single-component
  case the aggregate fallback happened to get right by coincidence.
- Committed and pushed (`cadbd9d`).

## Session 19 updates (2026-09-06, continued): gas geothermometry/mixing, PHREEQC pipeline UX overhaul, well-log OCR progress bar, Mariner & Janik location matching

- **New gas modules** (`scripts/phreeqc/13_gas_geothermometry.R`,
  `14_gas_mixing.R`), same "hold off on Fischer schema, build the
  capability now" direction as the prior turn: D'Amore & Panichi (1980)
  multicomponent CO2-H2-H2S-CH4 gas geothermometer, cross-validated to
  within 0.3C against real published Mariner & Janik (1995) Table 2
  values for well 23-5 across all four sampling dates -- this caught a
  real formula-transcription risk (several secondary sources give the
  alpha term's H2 coefficient as 1; only coefficient 6, per Powell 2000,
  reproduces the real published temperatures). Forward/inverse
  two-end-member gas mixing (conservative N2/Ar ratio, mirroring
  Mariner & Janik's own Fig. 9 diagram) also built; its self-test caught
  a genuine math bug (a ratio of two linearly-mixing quantities is
  hyperbolic, not linear, in the mixing fraction -- reusing the water-Cl
  model's linear inversion formula directly on a ratio recovered 0.10
  instead of the true 0.85) before it could reach real use. Neither
  module creates a database table or is wired into `run_pipeline.R`.
- **Fixed a latent PHREEQC ambiguity bug**: `lab_analyte_map.R`'s SO4
  row had `phreeqc_name = "S"` (bare, unqualified) -- fine alone, but
  ambiguous the instant a second sulfur species (e.g. dissolved
  sulfide, `"S(-2)"`) is also specified in the same SOLUTION block;
  confirmed via a real PHREEQC error ("Analytical data entered twice
  for HS-") while building the multi-gas GAS_PHASE test. Fixed to
  explicit `"S(6)"` -- confirmed behaviorally identical for every
  existing SO4-bearing sample (no sulfide analyte exists in this
  project yet).
- **`run_pipeline.R` console-UX overhaul** (user-requested: "run timers
  and better subsection text... clear error messaging and warnings"):
  - New `section_banner()` helper replaces the repeated 3-line
    `message("\n===...")`/`message(" TITLE")`/`message("===...")` blocks
    throughout the file (13 call sites).
  - `PIPELINE_START_TIME`/`.STAGE_LOG`/`.log_stage()` accumulate every
    stage's name, elapsed seconds, and status (OK/FAILED/SKIPPED); a new
    **PIPELINE SUMMARY** section at the end prints the full table plus
    total runtime and a recap of any failed stages.
  - `run_step()` (ingest) and `run_analysis_step()` (derived analysis)
    both now use `withCallingHandlers()` to catch warnings (printed as
    `[WARNING] <name>: ...`, muffled from the default R warning
    printer) and `tryCatch()` to catch errors (printed as `[ERROR]
    <name> failed: ...`) -- **and the pipeline now continues** to the
    next step instead of hard-stopping on a single ingest/analysis
    failure (a deliberate behavior change, consistent with how
    per-file loops elsewhere in this project already tolerate
    individual failures; failures are never silent, just non-fatal).
  - **Real pre-existing bug found and fixed while doing this**: the
    `run_step(RUN_INGEST$well_logs, "WELL LOG PDFs", {...})` call was
    left nested *inside* `run_step(RUN_INGEST$well_network, ...)`'s
    block (a missing closing brace) -- well-log ingestion only ever ran
    when `RUN_INGEST$well_network` was `TRUE`, regardless of its own
    flag. Now properly independent.
- **PHREEQC stage made user-friendly** (user-requested: "make sure all
  phreeqc options are user friendly and ran from run_pipeline and auto
  if data becomes available redoes all and checks or just does certain
  updates by user toggle"):
  - New `PHREEQC_Pipeline_State` table (one row) + `should_rerun_phreeqc()`
    / `record_phreeqc_run_state()` (`scripts/phreeqc/run_phreeqc_analysis.R`):
    compares the current PHREEQC-eligible sample count/max sample_id
    against what was recorded last run; `run_pipeline.R`'s PHREEQC
    section only re-speciates when something actually changed (or
    `RUN_ANALYSIS$phreeqc_force_rerun = TRUE`), printing exactly why it
    ran or skipped. **Real bug found while wiring this up**:
    `get_phreeqc_eligible(con)` returns `list(eligible=, rejected=)`,
    not a bare data frame -- `should_rerun_phreeqc()`'s first draft
    treated it as one directly and crashed with "argument is of length
    zero"; fixed to `$eligible`.
  - `RUN_ANALYSIS$phreeqc_mixing`/`_inverse`/`_gas_phase` (each default
    `FALSE`) toggle three new CSV-config-driven runners
    (`run_phreeqc_mixing_from_config()`/`_inverse_from_config()`/
    `_gas_phase_from_config()`) that read
    `data/raw/phreeqc/{mixing,inverse,gas_phase}_config.csv`
    (auto-created, header-only, on first use) and run every row with
    `enabled=TRUE` -- a user adds/toggles a row in a plain CSV instead
    of editing R code to run a real mixing/inverse/gas-phase model.
    Still never guesses end-member `sample_id`s (a human fills them
    into the CSV), consistent with this project's standing rule.
- **Progress bar for well-log OCR** (user-requested, "could use a
  loading bar"): `ingest_well_logs.R`'s per-PDF loop now uses a base-R
  `utils::txtProgressBar` plus a per-file elapsed-time message --
  previously silent for the 10-60+ seconds/file OCR pass, which looked
  hung on a batch of a dozen scans.
- **Verified end-to-end**, twice, against a fresh DEMO rebuild: once
  exercising the real WELL LOG PDFs OCR + progress-bar path (12
  documents, 749.2 sec, all warnings/timing displayed correctly), and
  once (with `well_logs = FALSE` to skip the slow OCR re-run) exercising
  the new PHREEQC auto-rerun logic end-to-end (ran once, correctly
  recorded state) plus all three CSV-config toggles (created templates,
  ran cleanly with 0 enabled rows) and the full PIPELINE SUMMARY table
  -- zero stage failures in either run.
- **Notebook updated**: `notebooks/06_phreeqc_geochemical_modeling.qmd`
  gained a new "Gas geothermometry and gas mixing" section (the D'Amore-
  Panichi validation, the ratio-mixing bug story, both self-tests run
  live) and a changelog row; re-rendered successfully.
- **Website updated**: `website/results.Rmd`'s PHREEQC callout box
  updated with current real numbers (233 eligible samples -- was stale
  at "a handful"/8) and a mention of the new gas-geothermometry
  direction; `website/references.Rmd`'s Mariner & Janik citation
  upgraded from "under review, not independently verified" to a full,
  verified citation (read directly from the PDF this session and last).
  Rebuilt via `build_website()` (the literature-folder-backup-protected
  wrapper, not a bare `render_site()` call) -- `docs/literature/`
  confirmed intact afterward (33 files, including `Dhakal.pdf`, despite
  one harmless "Permission denied" warning on the restore-copy step for
  a file that was already present and unchanged). `docs/data/qc_summary.csv`
  (a known, previously-flagged gap -- not part of
  `export_website_data_files()`) got swept by `render_site()`'s cleanup
  as expected; restored via `git checkout` rather than expanding scope
  to fix the underlying gap this session.
- **Mariner & Janik (1995) site-name matching against this project's
  own database** (user asked "do we know the locations... for me to
  find"), read from the paper's Table 1/Table 2 site list, checked
  against `Wells`/`Locations`/`Well_Aliases`:
  - **Already resolved with real coordinates**: `23-5` (well_id 96,
    NBMG-sourced), `21-5` (as `21-5R`, well_id 94, no coordinate yet),
    `13-5` (as `13-5R`, well_id 93, no coordinate yet), `PW-1`/`PW-2`/
    `PW-3` (well_ids 79-81, no coordinates yet), `IW-3` (well_id 103, no
    coordinate), `IW-5` (a confirmed alias to canonical `46-28`, which
    does have a coordinate), `Curti` (both "Curti Domestic Well" and
    "Curti Barn Well," Klein-sourced, 39.39436/-119.7396), `Herz`
    ("Herz Domestic Well," Klein-sourced, 39.40547/-119.7533),
    `Galena Ck.` (a *different* thing than expected -- the only DB match
    is "GALENA CREEK PARK," an NDWR-sourced well ~4 km SW of the field
    near the Mt. Rose Highway area, almost certainly not Mariner &
    Janik's creek-sampling point; flagged as a coincidental name match,
    not a real identity), `Thomas Ck.` (three real Thomas/Whites Creek
    monitoring locations exist, `SB10`/`STBT03Thomas-4`/`STBT03Whites-2`
    -- plausible candidates, not confirmed which if any is Mariner &
    Janik's specific site), `Zolezzi` (both "North Fork Whites Creek @
    West Zolezzi Lane" and "Zolezzi Well," neither confirmed as their
    specific "Zolezzi Spr"), `DeMonte` (as "DiMonte Well," Klein-sourced,
    confirming Klein's spelling variant per earlier sessions),
    `STMGID` (four real NDWR-sourced MW1/MW3/MW10/11-MWA wells exist,
    but none confirmed as specifically Mariner & Janik's "Stmgid4").
  - **Not found in this database at all**: `83A-6`/`83-A6`, `COX-1`/
    `COX1-1`, `GS-5`, `PW2-1` through `PW2-5`, `PW3-1` through `PW3-4`
    (none of the real SB2/SB3-side wells confirmed in Session 7 have
    "PW2-x"/"PW3-x" as their literal `Wells.well_name` -- worth
    double-checking exact naming), `Stuart`, `Brown's School`,
    `Steinhardt`, `Peigh`, `Tick Spr.`, `Jumbo Gr. S.`, `Tahoe Mdw.`,
    `Third Ck. Spr.` -- consistent with several of these already being
    flagged unresolved in earlier sessions (Steinhardt, Peigh, Brown
    School, STMGID #3/#4 all appear in the Session 4 "still unresolved"
    list).
  - Not written anywhere (read-only lookup only, per the user's
    question) -- no new `Locations`/`Wells` rows created or coordinates
    guessed from this matching pass.
- **Committed and pushed** to `origin/main` (commit `7f0c318`,
  `tylerirvin543/Steamboat_Creek_Geochemistry_Database`) -- covers all
  of the above except the Mariner & Janik lookup itself (read-only,
  nothing to commit).

## Session 20 updates (2026-09-06, continued): PW2-x/PW3-x well aliases + provisional wells, pipeline_report refactor, annotated bibliography

Three independent, user-approved (via Plan mode) pieces of follow-up
work from the prior turn's Mariner & Janik location lookup and
console-UX session.

- **PW2-x/PW3-x naming mismatch resolved via aliases, not renames.**
  Confirmed directly against `geochem_operational.sqlite`: this
  project's `Wells.well_name` values for these wells (`PW 2-1`,
  `PW 2-3`, `PW 2-5`, `PW 3-1..4`) use a space, sourced from the
  ArcGIS satellite-overlay digitization (Session 7); Mariner & Janik
  (1995) print them with no space (`PW2-1`, etc.) -- confirmed by
  reading the paper's own text, which is why last turn's plain-text
  name search reported them as "not found." Added 7 new
  `Well_Aliases` rows (`data/raw/wells/well_aliases.csv`,
  `alias_type='other'`) mapping the no-space spelling to each
  canonical well, applied via `register_well_network(con)` against the
  real database (verified: 7 aliases registered, matching well_ids).
  **`PW2-2` and `PW2-4` specifically are a genuine gap, not a naming
  artifact** -- Mariner & Janik's Table 1/Fig. 3 list them as part of
  the same historical PW2-x/PW3-x group, but neither appears in
  Dhakal et al. (2025)'s current flow diagram, and neither has ever
  been digitized/coordinate-matched. **Per explicit user instruction**,
  added them as provisional `Wells` rows (well_role/port_name
  intentionally blank -> defaults to `'unknown'`, no coordinate) via
  `data/raw/wells/dhakal_well_network.csv`, so they're tracked as
  known-but-unlocated rather than only living in prose -- mirrors the
  `register_provisional_well_logs()` philosophy from the well-log
  workstream. Applied directly to the real database (well_ids 119,
  120); no scratch-copy verification needed since it's a pure additive
  insert via an idempotent, already-tested registration path.
- **`scripts/pipeline_report.Rmd` refactored from a mixed QC/science
  grab-bag into a lean "Pipeline QC & Status Report."** Removed: the
  "Well & Facility Flow Network Summary" section (now redundant with
  `notebooks/05_data_inventory_and_well_network.qmd`, which covers the
  same ground in more depth) and the ad hoc exploratory chunks
  (gradient histogram, `table(grad$gradient_class)`, raw
  `summary(grad$distance_m)`/temperature summaries, and an `sf`-based
  GeoPackage plot that re-read a multi-hundred-MB layer on every single
  pipeline run for no decision-relevant payoff). Added: a genuine
  `QC_Issues` summary (counts by `issue_type` x `severity`, top-10
  ERROR-severity issue types) and a `PHREEQC_Run_Failures` listing --
  neither had been surfaced in this report at all despite both tables
  existing and being populated every run. Retitled from "Pipeline Run
  Report" to "Pipeline QC & Status Report" to match its actual, now
  more honest scope; added an explicit pointer to the notebooks/website
  for anyone looking for interpretation rather than status. Verified by
  rendering directly against the real `geochem_operational.sqlite`
  (temporary output file, deleted after confirming it rendered cleanly).
- **New annotated bibliography**: `docs/literature/annotated_bibliography.qmd`
  (renders to both `.docx` -- the primary format, easiest to paste into
  an actual thesis document -- and `.html`; both outputs and the
  source `.qmd` are gitignored along with the rest of `docs/literature/`,
  consistent with this project's "cite, don't rehost" policy and this
  being a personal working thesis tool rather than a pipeline
  artifact). Covers all 30 unique documents then in `docs/literature/`
  (33 files minus 3 confirmed byte-identical duplicates, verified via
  `md5sum` before writing a single entry twice: `Geochem Data and
  concept model Mariner & Janik 1995.pdf` = `Marine_Janik_1995_...pdf`;
  `Sorey and Speilman 2008.pdf` = `Sorey_Spielman_2008_...pdf`;
  `Klein_Johnson_Spielman_2007_...pdf` = `Klein_etal2007_SteamboatMonitoring.pdf`),
  organized thematically (Steamboat aqueous/gas geochemistry;
  reservoir engineering/well history/monitoring; structural
  geology/geophysics; the 2025-2026 eruption literature; regional/
  Yellowstone comparative-methodology analogs; historical USGS
  characterization; non-NDEP-authored Steamboat Creek water quality),
  with every annotation written from each document's own extracted
  title/abstract/intro text (`pdftotext -layout`), not a secondary
  summary. **Excluded, per the explicit "not including NDEP documents"**
  instruction: `ACR_2024.pdf` (a statewide NDEP drinking-water
  compliance report, not Steamboat-specific) and the three 2020 NDEP
  Source Water Protection Program HUC-12 watershed profiles (Hidden
  Valley, Steamboat Valley, Thomas Creek) -- all four are NDEP-authored
  documents, a different (narrower) criterion than this project's usual
  ingestion-pipeline sense of "NDEP documents" (the PRR/UIC compliance
  PDFs under `data/raw/ndep/PRR/`, which were never in
  `docs/literature/` to begin with). This exclusion boundary is
  explicitly flagged in the bibliography's own text in case a future
  pass wants it narrowed. Also found and flagged two real, non-obvious
  facts while reading: `Lindsey_etal_2016_GeyserE_renewedA_steamboat.pdf`
  is filed under a "2016" filename but the paper itself (SGP-TR-230,
  51st Stanford GRC Workshop) is dated February 2026 and is entirely
  about the June 2025 eruption -- the filename year is wrong, not the
  content; and `Newman_2026_SC_paper.pdf`'s "Steamboat Springs" is in
  **Colorado**, a completely different geothermal system from Steamboat
  Hills, Nevada -- included as a methodological analog only, with an
  explicit warning against citing it as if it describes the Nevada
  system (this had been cited in `references.Rmd` previously without
  this distinction being surfaced).
- **Also found and deleted**: `docs/literature/nul`, a stray ~638 MB
  file (Windows's reserved `nul` device name, almost certainly created
  by an earlier `> nul` shell redirect run outside `cmd.exe`) -- not a
  literature document, removed as part of this pass.
- **Committed and pushed** to `origin/main`: the well-alias/provisional-well
  CSV changes and the `pipeline_report.Rmd` refactor. The annotated
  bibliography and its rendered outputs are intentionally NOT
  committed (gitignored, per the reasoning above).

## Session 21 updates (2026-09-12): NDOM permitted-well data ingested (cross-validation + gap-filling)

User received a new source from Keith Hayes (NDOM, Nevada Division of
Minerals) -- `data/raw/ndom/Ormat Steamboat Wells.xlsx`, 49 rows: the
official state permit record for every Ormat Steamboat well (Permit #,
API #, BLM Lease Number, Well Type [Obs/Ind-Prod/Ind-Inj/TG],
Status [In Use/Shut-In], Spud/Completion dates, Total Depth, UTM
Easting/Northing, Elevation). Planned in Plan mode with the user (4
explicit decisions confirmed via AskUser before implementing) and then
built and applied end-to-end.

- **UTM assumed NAD83 UTM Zone 11N (EPSG:26911)**, matching the
  convention already used elsewhere in this project (the well-log OCR
  parser's `.extract_utm_latlon()`) -- confirmed correct by spot-
  checking 9 already-coordinated wells before writing any code: most
  converted coordinates landed within ~15-50 m of the existing NBMG/
  ArcGIS-sourced value, consistent with existing `coordinate_uncertainty_m`.
- **New schema file**: `database/schema/09_ndom_wells_schema.R` (sourced
  after 01-08, both at initial connection and in the DEMO reset block).
  Adds 8 new `Wells` columns (`ndom_permit`, `api_number`,
  `blm_lease_number`, `well_status`, `spud_date`, `completion_date`,
  `field_name`, `land_type`) and a new `NDOM_Well_Records` staging table
  (mirrors `Well_Log_Documents`/`Staging_NDEP_WQ` -- full raw row
  preserved verbatim, unique on `Permit`, records `match_method` and
  `matched_well_id`).
- **Real, pre-existing unit bug found and fixed while scoping this**:
  `Wells.elevation_m` had been storing raw FEET since first populated by
  `ingest_ndwr.R` (e.g. "Sky Tavern Ski Resort" = 7619, "Galena Creek
  Park" = 6017 -- Steamboat's true elevation is ~1450-1750 m, nowhere
  close to those numbers even accounting for surrounding peaks). All 73
  then-populated rows were confirmed 100% feet (not a per-row mix)
  before writing a fix. **User explicitly chose the broad fix**: a
  one-time migration in `09_ndom_wells_schema.R` converts every
  `Wells.elevation_m > 3000` to true meters (`* 0.3048`) -- naturally
  idempotent, since post-conversion Steamboat elevations top out
  ~2325 m, safely under the 3000 threshold. NDOM's own elevations (also
  feet in the source file) are converted correctly on ingest using the
  same factor, so the column is now consistent both retroactively and
  going forward.
- **New ingest script**: `scripts/ingest/ingest_ndom_wells.R` /
  `ingest_ndom_wells(con)`. Per row: converts UTM, resolves the well
  name to an existing `Wells` row via (a) exact `well_name` match, (b) 7
  hardcoded confirmed spelling-variant matches (`21-5`->`21-5R`,
  `13-5`->`13-5R`, `21B-5`->`21B-5R`, `83B-6`->`83B-6R`,
  `83C(82)-6`->`83C-6ST1`, `23-33`->`23-33RD`, `46-28-2`->`46-28` --
  each independently corroborated by spelling-variant notes already in
  this file from earlier sessions), or (c) an existing `Well_Aliases`
  row; else creates a new provisional `Wells` row (no coordinate
  conflict possible for a brand-new row). Fills `well_role` (from Well
  Type: Obs/TG -> `monitor`, Ind-Prod -> `production`, Ind-Inj ->
  `injection`), coordinates, elevation, total_depth, and the 8 new
  identifier columns **only when the existing Wells field is currently
  NULL** -- never overwrites. **User explicitly chose never-overwrite +
  flag-for-review** for coordinate conflicts: existing coordinates >100 m
  from NDOM's are left untouched and logged to
  `data/derived/ndom_coordinate_discrepancies.csv` instead. Idempotent
  on `NDOM_Well_Records.permit` (verified: a second run finds 0 new rows
  and changes nothing).
- **Two names deliberately NOT auto-merged**, per user-approved plan:
  `"14-33"` (NDOM permit 0708) vs. existing `"14A-33"` (permit 0669) --
  two distinct real NDOM permits, kept as separate wells with a `notes`
  flag for manual review, not guessed as the same well. `"1"`/`"3"`
  (both Well Type `TG`, thermal-gradient holes, permits 0273/0275,
  **and the only 2 of the 49 rows with no UTM coordinate at all** in
  the source file, along with `"11-12-TG"`) -- renamed to `"TG-1"`/
  `"TG-3"` before matching per user's explicit choice, since a literal
  well_name of `"1"`/`"3"` is too generic/collision-prone.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_ndom_<timestamp>.sqlite`,
  verified identically against a scratch copy first): 18 exact-name
  matches, 7 alias/variant matches, 24 new provisional wells created
  (Wells count 119 -> 143); 30 coordinates filled, 38 elevations filled,
  47 total_depths filled, 25 well_roles filled, 49 identifier sets
  filled. **6 real coordinate discrepancies found and logged** (existing
  values left untouched, per the user's chosen never-overwrite policy) --
  `24-5` (555 m), `34-32` (573 m), `14A-33` (476 m), `21-32` (211 m),
  `64A-32` (228 m), `41-5` (166 m) -- all in
  `data/derived/ndom_coordinate_discrepancies.csv`, worth a manual look
  since NDOM is the official permit-of-record coordinate and these gaps
  are large relative to this project's usual ~50-75 m NBMG/ArcGIS
  uncertainty.
- **Wired into `run_pipeline.R`**: new `RUN_INGEST$ndom_wells` flag
  (`TRUE` in profiles 1/2, `FALSE` in 3), sourcing
  `09_ndom_wells_schema.R` alongside 01-08 and calling
  `ingest_ndom_wells(con)` as its own `run_step()`-wrapped stage, placed
  right after the existing "WELL LOG PDFs" stage. Edited via the
  established `readLines()`/binary-write-with-explicit-"\r\n"-join
  round-trip (the `edit` tool's exact-string matching failed
  intermittently against this CRLF file, same recurring caveat as many
  prior sessions) -- verified with `parse()` afterward and a `grep -U
  $'\r\r'` check to confirm no doubled-CR corruption was introduced.
- **Not done this session**: DEMO database not rebuilt with this stage;
  the 6 flagged coordinate discrepancies are logged but not resolved
  (deliberately left for the user); `data/raw/ndom/` is untracked/
  gitignored like other raw sources (xlsx not `git add -f`'d); this
  session's file changes are not yet committed/pushed to git.

## Session 22 updates (2026-09-12, continued): Dhakal Table 1 cross-check, DEMO idempotency test, second elevation-unit bug (Locations)

Follow-up to Session 21. User attached an image (a zoomed map with fault
lines + surface-manifestation/mineralization legend matching Dhakal et
al. 2025 Figure 1's own caption almost exactly -- i.e. this appears to
literally be that figure) asking whether Dhakal confirms 34-32 = Middle
Steamboat, 14-33/14A-33 as distinct-but-adjacent wells, and 24-5's
position; also asked for an idempotent DEMO-mode test of the new NDOM
stage.

- **Read `docs/literature/Dhakal.pdf` directly (Table 1, "Steamboat
  Production Well classification")** -- confirms all three user
  observations from an independent, authoritative source (not just the
  image): Upper Steamboat = `13-5RD, 21-5, 21-5R, 21B-5R, 23-5, 24-5,
  41-5, 83A-6, 83B-6RD, 83C-6`; Middle Steamboat = `14-33, 14A-33, 28-32,
  34-32, 44-32, 44A-32`; Lower Steamboat = `78-29, HA-4, PW-1, PW-2,
  PW-3, PW2-1, PW2-3, PW2-5, PW3-1, PW3-2, PW3-3, PW3-4`. This
  independently corroborates the Session 20/21 decision to keep `14-33`
  and `14A-33` as separate wells (Dhakal's own table lists them
  separately too).
- **`14-33` added to `data/raw/wells/dhakal_well_network.csv`**
  (`well_role=production`, `port_name=Galena 3`, matching sibling
  `14A-33`) -- the one well from Table 1 that was a literature-confirmed
  gap in the network CSV. Noted in its own row that it's NOT in Figure
  5's 2024 flow snapshot and NDOM records it Shut-In (permit 0708,
  completed 9/15/2007, three months after 14A-33) -- grouped by Table 1's
  classification, not by an active-flow claim.
- **Deliberately NOT mapped**: `28-32` (Table 1 lists it as Middle
  Steamboat, but NDOM confirms Shut-In and it's absent from Figure 5 --
  consistent, no action needed, same pattern as `IW-2`/`IW-3`); `28A-32`
  (NDOM permit 1605, completed 8/6/2026 -- too new for Dhakal 2025 or any
  literature checked so far; no port assignment guessed).
- **Full DEMO-mode pipeline rebuild run end-to-end** (all ingest sources
  including the new `RUN_INGEST$ndom_wells` stage) for the first time --
  0 stage failures, NDOM stage completed in 3.3-3.4 sec with the same 6
  coordinate discrepancies as the operational-DB run (expected, same
  source file). Re-running `ingest_ndom_wells()` a second time against
  the same DEMO database confirmed clean idempotency (0 new rows, 0
  fields changed).
- **Second elevation-unit bug found via this idempotency test, not
  previously caught**: re-running `09_ndom_wells_schema.R`'s migration a
  second time against the DEMO database (after the full pipeline run)
  unexpectedly found 73 more `Wells.elevation_m` rows > 3000 to convert.
  Root cause: within a single fresh-DEMO pipeline run, the schema
  migration sources (and runs its one-time feet->meters fix) *before*
  `ingest_ndwr.R` runs later in the same INGEST STAGE -- so on a brand
  -new database, the migration finds 0 rows (Wells is still empty), then
  NDWR ingestion populates 73 more elevation_m rows in raw feet,
  uncorrected for the rest of that run. (This is why Session 21's fix
  looked complete against the already-populated operational DB but
  didn't fully close the loop for a from-scratch DEMO rebuild.)
  **Also discovered while chasing this**: the exact same bug independently
  affects **`Locations.elevation_m`** (72 rows, e.g. "Sky Tavern Ski
  Resort" = 7619, same NDWR source) -- missed by Session 21's fix, which
  only touched `Wells`. **Fixed at the actual root cause this time**:
  `ingest_ndwr.R` now converts `elevation * 0.3048` at insert time for
  *both* `Locations.elevation_m` and `Wells.elevation_m` (previously
  inserted the raw NDWR feet value directly into both), so this can't
  recur on any future ingest, DEMO rebuild, or new NDWR site added.
  `09_ndom_wells_schema.R`'s one-time retroactive migration extended to
  also cover `Locations.elevation_m > 3000`, so it's a real project-wide
  fix now, not just `Wells`. Verified three ways: (1) DEMO database's 72
  bad `Locations` rows fixed by re-running the migration; (2) a from-
  scratch scratch database running only `ingest_ndwr.R` fresh (both
  PV and TM basin files) confirmed new rows arrive already correct
  (elevation range 1345-2322 m for both `Locations` and `Wells`, no
  retroactive fix needed); (3) applied the same retroactive
  `Locations.elevation_m` fix to the real
  `geochem_operational.sqlite` (backed up first to
  `database/archive/geochem_operational_pre_locations_elev_fix_<timestamp>.sqlite`)
  -- 72 rows corrected, 0 remain > 3000 in either table.
- **Not done this session**: the DEMO database itself was not re-run a
  third time end-to-end to confirm the `ingest_ndwr.R` source fix holds
  up inside a full fresh pipeline run (only verified via the isolated
  scratch-db test above) -- worth doing on the next full DEMO rebuild;
  git commit/push still pending for all of Sessions 20-22's changes.

## Session 23 updates (2026-09-12, continued): NDWR file reorganization fix, NDWR spring/stream flow ingestion, docs pass

Follow-up to Sessions 21-22 (NDOM ingestion, Dhakal Table 1 confirmation).
User reorganized `data/raw/ndwr/` (moved the PV/TM `SiteData`/
`WaterLevelData` xlsx files out of the folder root and into their
respective `*_WellLogQuery_..._files/` companion folders) and supplied a
new source, `data/raw/ndwr/TM_Spring_Stream_Flowdata_2026_09_12_files/`
(2 files: `SiteData.xls.xlsx`, `SpringAndStreamFlow.xls.xlsx` -- daily
manual discharge in cfs at 4 gauged sites on Whites Creek, Truckee
Meadows basin, back to 2017).

- **Fixed `run_pipeline.R`'s hardcoded NDWR paths** (`RUN_INGEST$ndwr`
  step) to point inside the `_files` subfolders where the xlsx files now
  live -- confirmed via `find` that the `sheet001.htm` companion files
  `ingest_well_logs.R` reads were already inside those folders (the
  NDWR "Web Page, Filtered" export always puts them there), so only the
  `ingest_ndwr()` call's two direct file-path arguments needed updating,
  not that script. Verified by re-running `ingest_ndwr()` against the
  real database with the new paths (idempotent, 0 new rows since already
  ingested under the old paths).
- **New source ingested**: `scripts/ingest/ingest_ndwr_stream_flow.R` /
  `ingest_ndwr_stream_flow(con)`, new schema
  `database/schema/10_ndwr_stream_flow_schema.R`
  (`Stream_Flow_Observations`: `location_id`, `date`, `discharge_cfs`,
  `method`, `measured_by`, `remarks`, `source`, unique on
  `(location_id, date, method)`). Each of the 4 sites is registered as
  an ordinary `Locations` row (`site_type = 'creek'`) so it slots into
  the same GIS/website map machinery as every other location -- no new
  spatial concept needed, only the time series table itself is new.
  Wired into `run_pipeline.R` as `RUN_INGEST$ndwr_stream_flow` (`TRUE` in
  profiles 1/2, `FALSE` in 3), right after the `NDWR WELLS + WATER
  LEVELS` step.
- **Real bug caught and fixed while building this**: two of the four
  real sites (`087 N18 E19 35ABAC1` "Whites Creek Diversion to Mt. Rose
  WTP" and `087 N18 E19 35ABAC3` "Whites Creek Above MRWTP") share an
  **identical rounded lat/lon** in the source file -- matching/
  deduplicating Locations on `coord_key` (the pattern `ingest_ndwr.R`
  uses for wells) collapsed them into one row and broke the
  `External_Location_Map` unique constraint downstream. This is the same
  class of bug flagged in Session 1 for `ingest_field.R` (coord_key is
  not always a safe identity key). Fixed by matching/deduplicating on
  `external_station_code` (`"NDWR_SF_" + cleaned site name`) instead --
  each of the 4 sites now gets its own correct `Locations` row despite
  the coordinate collision. A second, unrelated bug (`ifelse()` returning
  the wrong type -- logical instead of character -- when its test vector
  has zero rows, hit on the very first idempotent re-run when
  `Stream_Flow_Observations` was still empty) was fixed by switching the
  dedup-key construction from `ifelse(is.na(x), "", as.character(x))` to
  `coalesce(as.character(x), "")`, which doesn't have this zero-length
  quirk.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_streamflow_<timestamp>.sqlite`,
  verified against a scratch copy first): 4 new `Locations` rows, 4929
  new `Stream_Flow_Observations` rows (2017-12-30 through 2026-06-30
  across the 4 sites). Idempotent re-run confirmed (0 new rows).
- **Full DEMO-mode pipeline rebuild re-run** (all sources except the slow
  `well_logs` OCR stage, to save time) with both the path fix and the new
  stream-flow stage active -- 0 stage failures, ~4.2 min total.
- **Documentation pass**: `README.md` (new-data-drop-locations table row
  for both NDOM and NDWR stream flow, a note explaining the `_files`
  subfolder path convention, new "NDOM Well-Permit Cross-Validation" and
  "NDWR Spring/Stream Flow" sections, and a summary paragraph added to
  the existing "Well & Facility Flow Network" section); notebook
  `05_data_inventory_and_well_network.qmd` (new "4. NDOM Well-Permit
  Cross-Validation" and "5. NDWR Spring/Stream Flow" sections with live
  queries against the real database, re-rendered successfully; new
  changelog row); `scripts/pipeline_report.Rmd` (added `NDOM_Well_Records`
  and `Stream_Flow_Observations` to the table-row-count list, test-
  rendered successfully). All three CRLF files edited via the
  established `readLines()`/binary-write-with-explicit-`"\r\n"`-join
  round-trip (the `edit` tool's exact-string matching failed
  intermittently against them, same recurring caveat as many prior
  sessions) -- verified with a `grep -U $'\r\r'` check on each
  afterward to confirm no doubled-CR corruption was introduced.
- **Not done this session**: DEMO database's `well_logs` (OCR) stage was
  skipped in this session's rebuild to save ~12 minutes -- worth a full
  rebuild including it next time there's time; `data/raw/ndwr/` is
  untracked/gitignored like other raw sources (new xlsx files not
  `git add -f`'d); the flow-data `Accuracy` column (all-`NA` in the
  source file so far) and the small number of unit-mismatch/NA-discharge
  rows in the raw file were left as-is (stored/skipped respectively, not
  investigated further -- see `ingest_ndwr_stream_flow.R`'s warnings).

## Session 24 updates (2026-09-12, continued): large NDWR/ArcGIS well-log batch, PLSS lat/lon fallback, work-history tracking

User added ~100 new well-log PDFs (64 log numbers total, most with a
second "(2)" reformatted/streamlined scan) to `data/raw/ndwr/
Ormat_well_logs/`, sourced from NDWR's public ArcGIS well-log
database. Extended the existing well-log pipeline (built in Sessions
9-11) rather than replacing it.

- **Confirmed before writing any code**: both the original scans and
  the new "(2)" scans are image-only (checked with `pdftotext` directly
  on several examples) -- no shortcut around OCR for either variant.
  Also found 3 exact-duplicate re-downloads (` (1).pdf` suffix, same
  byte size/content as an existing file).
- **New extraction fields** (`scripts/ingest/helpers/parse_well_log_pdf.R`):
  Section/Township/Range (raw text, always attempted independent of
  lat/lon status), `work_type` (new/deepening/abandonment/
  reconstruction/repair/change_of_use, first-match-wins keyword
  search), `proposed_use` (domestic/monitor/geothermal/industrial/
  irrigation/municipal/stock/test), `hole_diameter_in`/
  `casing_diameter_in`.
- **New lat/lon fallback level 4**: `.convert_plss_to_latlon()` queries
  BLM's public PLSS CadNSDI ArcGIS REST service
  (`https://gis.blm.gov/arcgis/rest/services/Cadastral/
  BLM_Natl_PLSS_CadNSDI/MapServer`) -- Township layer (id=1) by
  state/township/range to get a `PLSSID`, then the Section layer
  (id=2) by `PLSSID`+section number for the polygon, centroid taken as
  the coordinate. Confirmed reachable and correct before relying on
  it: queried Section 2, T17N R19E and confirmed the returned polygon
  geometrically contains the independently-known real coordinate of
  the Shonnard well. `coordinate_uncertainty_m = 800` (bare section
  resolution) when used. Used on 3 of 52 newly-processed documents.
- **"(2)" alternate scans tracked on the SAME `Well_Log_Documents` row**
  (new `alt_file_path`/`alt_file_hash`/`alt_has_text_layer` columns),
  not as separate documents. Fields merge primary-then-alt, with one
  deliberate exception found via real testing: **lat/lon merges by
  confidence rank, not primary-first** -- logs `48594` and `126301`'s
  primary scan produced a low-confidence `unlabeled_scan` guess wildly
  outside Nevada/the Steamboat area, while their `(2)` alt scan had a
  properly `labeled_field` reading; a naive "primary always wins"
  merge would have kept the wrong one. Fixed by ranking lat/lon
  specifically (`labeled_field` > `utm_conversion` > `unlabeled_scan`
  > `plss_section_centroid`) and picking whichever source ranks
  better, flagging when the alt source won. Any other field
  (well_name, county, depths, etc.) still merges primary-first with a
  flag on disagreement, since there's no equivalent confidence
  ordering for those.
- **Exact-duplicate re-downloads deduplicated by content hash across
  ALL existing documents** (not just same file path), so a
  `"<log> (1).pdf"` re-download of an already-ingested file is
  recognized and skipped without re-running OCR -- confirmed working
  on a real case (`27732 (1).pdf` matched the already-ingested
  original `27732.pdf` from session 9/10, correctly skipped).
- **Real, pre-existing bug fixed**: `promote_well_log_documents()` and
  `register_provisional_well_logs()` both checked
  `WHERE well_id = ? AND method = 'driller_report'` with no
  `timestamp` in the check -- meaning only the FIRST driller's report
  ever ingested for a well had its static water level stored; any
  later report (deepening, re-permit) for the same well was silently
  dropped. Fixed to also match `timestamp`, aligning with the table's
  real `UNIQUE(well_id, timestamp, method)` constraint. Verified with
  a direct synthetic-well test: two documents with different
  completion dates for the same well now both produce their own
  `Water_Level_Observations` row.
- **New `Well_Work_Events` table** (`well_id`, `source_document_id`,
  `work_type`, `proposed_use`, `event_date`, `hole_diameter_in`,
  `casing_diameter_in`, `notes`) -- one row per promoted/registered
  document, so a well's status history (new -> deepened -> abandoned)
  is a real queryable time series instead of a single overwritten
  Wells snapshot. Populated by both `promote_well_log_documents()` and
  `register_provisional_well_logs()`. New `Wells.diameter_in` column
  (never overwritten) backfilled from the first log that reports a
  diameter, for a quick "is this a 1" piezometer or a full-scale
  production well" check without joining to the event table.
- **`Well_Lithology` populated for the first time** (schema existed
  since session 9, nothing had ever written to it) -- best-effort
  intervals from the primary scan's OCR text are staged at ingest time
  with `well_id = NULL` (schema migration: `Well_Lithology.well_id`
  was originally `NOT NULL`, rebuilt via table-recreate since SQLite
  can't drop a NOT NULL constraint via `ALTER TABLE`) and a
  `confidence=ocr_heuristic_unvalidated` note; still not blindly
  trusted, same posture as every other OCR-derived field. 5 documents
  produced staged intervals in this batch.
- **A water-level reading tied to a `work_type` of `abandonment`** is
  stored (not dropped) but gets an explicit `[FLAG: ...]` prefix in
  its `Water_Level_Observations.notes`, since it may not reflect a
  representative ambient water table.
- **New repeatable QC report**: `scripts/qc/qc_well_log_matches.R` /
  `qc_well_log_matches(con)` -- for every unmatched, coordinate-having
  `Well_Log_Documents` row, writes the nearest existing `Wells` and
  `Locations` row + distance to
  `data/derived/well_log_match_candidates.csv` (overwritten each run,
  never auto-matches). Replaces the earlier pattern (Sessions 10-11)
  of a one-off conversation-driven "nearest NBMG candidate" writeup
  per batch with a standing, regenerable artifact. Wired into
  `run_pipeline.R` right after `register_provisional_well_logs(con)`,
  inside the same `RUN_INGEST$well_logs` step.
- **`ingest_well_logs(con, source_batch = ...)`** now tags every
  document with a free-text provenance string (this batch:
  `"NDWR ArcGIS public well-log export, 2026-09-12"`), so future
  batches dropped into the same shared folder stay distinguishable.
- **Applied to the real `geochem_operational.sqlite`** (backed up
  first to `database/archive/
  geochem_operational_pre_well_log_batch2_<timestamp>.sqlite`, and
  verified twice against scratch copies first -- once catching the
  `Well_Lithology.well_id NOT NULL` bug, once catching and fixing the
  lat/lon confidence-merge bug, before the real run): 52 new documents
  processed (11 already-ingested skipped, 1 exact-duplicate-content
  skipped) in 6.4 minutes; 44 new provisional `Wells` rows (`Wells`
  187 total, up from 143); 42 `Well_Work_Events` rows; 5 staged
  `Well_Lithology` intervals; 1 new `driller_report` water-level
  reading (OCR only reliably found this phrase once in this batch --
  not chased further, same caveat as prior sessions' OCR-quality
  notes); idempotent re-run confirmed (0 processed, 64 skipped).
  `data/derived/well_log_match_candidates.csv` now has 2 rows for
  human review (one is the long-known `146403`/Gerlach bad-longitude
  case from session 10, unchanged; the other is a genuinely new
  candidate from this batch).
- **Still unresolved / not attempted this session**: no entries added
  to `data/raw/ndwr/well_log_document_map.csv` (still empty -- none of
  the new logs' extracted well names were confident enough to promote
  automatically, consistent with this project's standing rule); the 7
  documents with no coordinate at all (`146238`-`146241` --
  Gerlach-area, consistent with prior sessions; `147782`, `7587`,
  `7588` -- genuinely new, no PLSS parsed and no NDWR crossref match
  either) remain staged with `well_id = NULL`; DEMO database not
  rebuilt with this batch; this session's file changes (`database/
  schema/07_well_logs_schema.R`, `scripts/ingest/helpers/
  parse_well_log_pdf.R`, `scripts/ingest/ingest_well_logs.R`,
  `scripts/qc/qc_well_log_matches.R` [new], `scripts/run_pipeline.R`)
  not yet committed/pushed to git; the 3 exact-duplicate ` (1).pdf`
  files and the rest of the raw batch remain untracked/gitignored like
  other `data/raw/` sources.

## Session 25 updates (2026-09-12, continued): well-log doc/viz pass, P&A status, new visualization packages, full verification

Large follow-up to Session 24, covering documentation, a derived well
status field, new chemistry/geothermometer visualizations (ggdist,
ggbeeswarm, ggalluvial, ComplexHeatmap), two data fixes, and an
end-to-end verification pass (database -> website -> GeoPackage).

- **Data fixes**: log `146403`'s OCR longitude corrected from
  `-719.422608` to `-119.422608` (leading-digit misread; confirmed still
  a Gerlach-area, non-Steamboat well before and after). `qc_well_log_
  matches.R` gained a `recommendation` column (download the NDWR "(2)"
  page if missing; review as a close match if <200m; else "keep
  unresolved" -- log `80672`/"Greg Street" candidate explicitly left
  unresolved per user instruction). `ndom_coordinate_discrepancies.csv`
  gained `existing_coordinate_source`/`existing_coordinate_uncertainty_m`
  columns (all 6 current discrepancies trace to `nbmg_geothermal_wells`).
- **Derived well status for mapping**: `vw_wells_gis` gained a
  `display_status` column (`'plugged_abandoned'` if any `Well_Work_
  Events` row has `work_type='abandonment'`, else falls back to
  `well_role`) -- deliberately NOT a change to `Wells.well_role` itself
  (P&A is a status, not a role). 17 wells currently qualify, all
  provisional "Unidentified Well (NDWR Log ...)" rows from Session 24's
  batch. **Documented limitation**: wells known P&A only from earlier
  sessions' free-text prose (`64-32`, `IW-3`) do NOT show as P&A unless a
  `Well_Work_Events` row is added for them -- not guess-parsed from notes,
  to avoid false positives. Both website leaflet maps (`data.Rmd`,
  `results.Rmd`) now color/legend by this 5-way status
  (production/injection/monitoring/domestic/P&A), replacing `results.Rmd`'s
  previous fixed-color map and adding P&A to both.
- **Documentation**: `notebooks/05_data_inventory_and_well_network.qmd`'s
  well-log section rewritten to cover the full 3-table structure
  (`Well_Log_Documents`/`Well_Work_Events`/`Well_Lithology`), the Session
  24 batch, PLSS fallback, and status derivation, with live queries and a
  changelog row. `website/pipeline.Rmd`'s live DiagrammeR architecture
  diagram gained an `NDOM` source node, a `Wells` record box, and edges
  for both the well-log and NDOM ingestion pathways (verified by
  evaluating the DOT string directly, not just visually) plus a new
  prose section on adding future well-log batches. `scripts/templates/
  database_diagram.R` (a separate, standalone poster-style diagram,
  renders to `steamboat_poster_workflow.png`) similarly updated and
  regenerated -- required installing `DiagrammeRsvg`/`rsvg` (previously
  absent, silently never rendered before). **Note**: the two PNGs named
  in this file's own "Key Figures" section
  (`steamboat_database_architecture_diagram.png`/
  `steamboat_poster_database_diagram.png`) are dated July 7 and are not
  produced by any current script in this repo -- likely orphaned
  manually-made images from before this project's current schema;
  left as-is rather than hand-edited.
- **New chemistry/geothermometer exports** (`export_website_data_files()`):
  `chem_by_site.csv` (per-sample major-ion long format, joined to
  `site_type`, from `vw_major_ions`) and `geothermometer_by_site.csv`
  (Na/K activity-based + quartz/chalcedony temperature-sweep-derived
  geothermometer estimates -- the latter computed via linear
  interpolation to the temperature-sweep's zero-SI-crossing, a new
  calculation, restricted to the 8 samples with measured discharge
  temperature >50C per Session 15's established caveat that this method
  isn't meaningful for dilute cold water). Also added
  `production_to_port.csv`/`port_to_injection.csv` exports (previously
  DB-only) to back the new alluvial diagram.
- **New visualization packages installed and used on the website**:
  `ggdist`, `ggbeeswarm`, `ggalluvial` (CRAN) and `ComplexHeatmap`
  (Bioconductor, via `BiocManager` -- installed cleanly in this sandbox,
  no fallback needed). Specific uses, each tested against real data
  before committing to it:
  - `results.Rmd`'s temperature-by-logger boxplot replaced with a
    `ggdist::stat_halfeye()` half-eye/raincloud plot (handles the
    ~193K-row temperature table fine since it's density-based, not
    per-point).
  - New chloride-by-site-type chart: `ggbeeswarm::geom_quasirandom()` +
    a transparent boxplot overlay, log-scaled -- shows background creek
    samples spanning ~1-100 mg/L vs. real thermal fumarole/seep/spring
    samples tightly clustered ~600-800 mg/L.
  - New geothermometer comparison chart (paired-point/slope plot, plain
    ggplot2 -- only 7-8 real thermal samples, not a distributional
    case): visually confirms the Na/K-above-measured,
    quartz-below-measured divergence already described in prose.
  - New `ggalluvial` production-well -> port -> injection-well diagram:
    deliberately uses **link counts, not flow volumes** -- real kg/s
    values from Dhakal et al. (2025) Figure 5 exist only in session
    notes, not the database, and the chart's own caption says so
    explicitly rather than presenting invented widths as real
    measurements.
  - New `ComplexHeatmap` sample x analyte heatmap (log-transformed,
    z-scored, row-annotated by `site_type`, hierarchically clustered
    both axes): a genuinely different, clearly informative view --
    thermal samples (fumarole/seep/spring) cluster tightly on the
    high-Na/Cl/K, low-Ca/Mg side; domestic wells cluster oppositely.
- **New GeoPackage layers**: `well_log_documents` (every
  `Well_Log_Documents` row with a coordinate, including
  provisional/unmatched logs -- 53 rows) and `well_work_events` (joined
  to `Wells` for coordinates, one point per status-history event -- 42
  rows), added to `export_geopackage.R`'s standard `layers` list
  (reuses the existing `safe_write_layer()` lat/lon path, no new export
  logic needed).
- **Full verification pass, all against the real `geochem_operational.sqlite`**:
  schema/view rebuild (`create_analysis_views(con)`), `ingest_ndom_wells()`
  re-run (staging table cleared and rebuilt -- pure re-derivation from the
  source xlsx, no data loss -- to regenerate the discrepancy CSV with its
  new columns), `qc_well_log_matches()` re-run, `export_website_data_files()`,
  `build_website()` (the literature-folder-protected wrapper -- confirmed
  `docs/literature/` intact at 39 files afterward), `export_geopackage()`
  (18 layers, all succeeding except a pre-existing, not-newly-introduced
  `temperature_timeseries` geometry gap -- see Session 12 notes on view
  build order -- which left a stale-but-valid layer from a prior run
  rather than failing), and `run_qc_checks()` (0 PHREEQC run failures, 0
  logger outliers). **Real, re-discovered gotcha**: `render_site()`'s
  `docs/data/*.csv` cleanup (documented since Session 12) fired again
  during this session's manual testing since `export_website_data_files()`
  was only called once before `build_website()` in that test sequence --
  re-ran it after, per the established double-call pattern; `run_pipeline.R`
  itself already calls it both before and after, so this is a
  testing-order artifact, not a pipeline bug.
- **Final counts**: 65 `Well_Log_Documents`, 187 `Wells` (180 with
  coordinates), 42 `Well_Work_Events`, 5 `Well_Lithology` rows, 17 wells
  showing `display_status='plugged_abandoned'`, 49 `NDOM_Well_Records`.
- **Not done this session**: this session's changes are not yet
  committed/pushed to git (touches many CRLF files, all edited via the
  established `readLines()`/`writeLines(sep="\n")` round-trip); the
  pre-existing `temperature_timeseries` GeoPackage-layer geometry gap
  (Session 12) was newly re-observed but not fixed (out of this
  session's scope); DEMO database not rebuilt with any of this session's
  changes.

## Session 26 updates (2026-09-12, continued): temperature_timeseries view/GeoPackage-layer bug fixed at the root

Investigated the `temperature_timeseries` GeoPackage geometry gap
flagged as "pre-existing, not fixed" at the end of Session 25.

- **Root cause confirmed**: two different files each defined a view
  named `vw_temperature_timeseries` with **incompatible columns** --
  `create_analysis_views.R`'s had `logger_id` (required by
  `build_analysis_products.R`'s `build_thermal_summary()`, which groups
  by it) but no geometry; `create_gis_views.R`'s had `geom_wkt` but no
  `logger_id`. Whichever `CREATE VIEW` ran last simply won, silently,
  with no error -- purely a function-call-order dependency in
  `run_pipeline.R` (`create_analysis_views(con)` at line ~565, then
  `create_gis_views(con)` at line ~911, so a full pipeline run is fine,
  but any manual/partial re-run that calls only one of the two --
  exactly what Session 25's interactive verification did when it called
  `create_analysis_views(con)` alone to refresh `vw_wells_gis` --
  silently leaves the database in the "wrong" state for GIS export).
- **A second, independent, previously-unnoticed bug found in the same
  investigation**: the GIS version's `timestamp` column was never
  converted from the raw storage format at all (`Temperature_
  Observations.timestamp` is stored as Unix-epoch-seconds text) -- so
  even when the "GIS" version *did* win, its exported timestamps would
  have been raw epoch numbers, not real dates. This had never been
  caught before because nobody had compared the two definitions' output
  side by side.
- **Fixed by unifying into one definition** (in `create_analysis_views.R`,
  the file that runs first): `vw_temperature_timeseries` now carries
  `logger_id`, `location_id`, `coord_key`, `location` (name), `latitude`,
  `longitude`, a correctly-converted `timestamp`, `temperature`, AND a
  `geom_wkt` (NULL when the logger's location has no coordinate) all at
  once -- both consumers' needs met by the same view, so no caller can
  leave the database in a half-updated state again.
  `create_gis_views.R`'s competing definition (and its `DROP VIEW`) was
  removed entirely, with a comment explaining why, rather than just
  re-flagging the fragility again for a future session to rediscover.
- **A third, real bug surfaced immediately by testing the fix**:
  ~11,000 of ~205,000 rows have no matching `Locations` coordinate (a
  logger with no location, or a location missing lat/lon) and get
  `geom_wkt = NULL` -- `sf::st_as_sf(..., wkt = "geom_wkt")` fails
  **outright for the entire layer** the moment even one row has a NULL
  WKT string, not just those rows. Fixed in `export_geopackage.R` by
  filtering the export query itself (`WHERE geom_wkt IS NOT NULL`),
  consistent with how `vw_wells_gis`/`vw_locations_gis` already filter
  to coordinate-having rows -- the underlying analysis view stays
  unfiltered (broader) since `build_thermal_summary()` etc. want every
  row regardless of geometry.
- **Verified end-to-end against the real `geochem_operational.sqlite`**
  (no separate backup needed -- pure view/query logic, no data
  mutation): rebuilt both view-functions in the correct order,
  confirmed `build_thermal_summary()` and `build_temp_gradient_links()`
  (the two real consumers) both still work correctly against the
  unified view, then re-ran `export_geopackage()` -- `temperature_
  timeseries` now exports 193,656 real point features with `logger_id`,
  a correctly-converted `timestamp`, and real `POINT(...)` geometry all
  together, confirmed by reading the layer back out of the `.gpkg` file
  directly. Final `run_qc_checks()` pass clean (0 PHREEQC failures, 0
  logger outliers).
- **Not done this session**: DEMO database not rebuilt with this fix;
  this session's three files (`scripts/analysis/create_analysis_views.R`,
  `scripts/ingest/create_gis_views.R`, `scripts/ingest/export_geopackage.R`)
  not yet committed/pushed to git.

## Session 27 updates (2026-09-12, continued): Sorey & Colvard (1992) integrated as a historical baseline

User added `docs/literature/Sorey_StmbtSprgsHSActivity_1992.pdf` (a
297-page USGS Administrative Report for the BLM, Sorey & Colvard 1992,
never previously cited anywhere in this project) and asked for a
thorough review of its figures/tables/text and how it could extend this
project's own long-run record and documentation.

- **Confirmed the PDF has a real, OCR'd text layer** (extracted directly
  with `pdftotext -layout`, not guessed) despite being a large scanned
  volume -- readable in full via `bash`/`pdftotext`, unlike the more
  limited toolset an explore-subagent first tried this with.
- **Table 1 chemistry (1950-1991, 9 features) ingested for the first
  time**: new `data/raw/historical/sorey1992_table1_chemistry.csv` +
  `scripts/ingest/ingest_historical_sorey1992.R`
  (`RUN_INGEST$historical_sorey1992`, `TRUE` in profiles 1/2). Resolved
  features (`21-5`->`21-5R` via existing alias, `PW-1/2/3` exact
  matches) reuse existing `Wells` coordinates; unresolved features
  (`83A-6`, `Cox 1-1`, `GS-58`, `GS-59`, "hot spring 6") get new,
  coordinate-less provisional `Locations` rows rather than being
  dropped -- same posture as the well-log/NDOM provisional-entity
  patterns. Stores HCO3 under the project's standard `Alkalinity` code
  (already true HCO3-mass basis, no CaCO3 conversion needed here);
  keeps SiO2 under a **new, distinct `SiO2` code** (not this project's
  `Si` element code) since the mass-basis equivalence between the two
  was not independently confirmed -- flagged, not assumed. TWH
  (wellhead, a real measurement) -> `temperature`; TDH and the Na-K-Ca
  geothermometer estimate are stored as separate, clearly-derived codes
  (`temperature_downhole`, `temperature_geothermometer_nakca`) so they
  can never be mistaken for a field measurement downstream.
- **Real bug caught and fixed while testing this**: `readr::read_csv()`
  auto-parsed the `sample_date` column into a real `Date` object, which
  RSQLite/DBI then silently stored as a numeric day-since-epoch value
  rather than the intended `"YYYY-MM-DD"` text -- the exact same bug
  class already flagged project-wide for `Sampling_Events.date`. Fixed
  with an explicit `col_types = cols(sample_date = col_character())`;
  caught by testing against a scratch DB copy before ever touching the
  real database.
- **A second real bug found and fixed while running the full pipeline
  after this ingest**: the new provisional Locations rows (no
  coordinate) fed into `vw_major_ions` (via `vw_sample_master`, which
  builds `geom_wkt` unconditionally) produced `geom_wkt = NULL` for
  several rows, which made `export_geopackage()`'s `major_ions` layer
  fail **entirely** (`sf::st_as_sf()` errors on the whole layer if even
  one row has a NULL WKT string) -- the exact same bug class already
  fixed for `temperature_timeseries`/`vw_wells_gis` in Sessions 7/26,
  latent here only because no major-ion sample had ever had a
  NULL-coordinate Locations row before. Fixed the same way: added
  `WHERE geom_wkt IS NOT NULL` to the `major_ions` export query in
  `export_geopackage.R`. Verified: `major_ions` now exports 2,805 rows.
- **Well/site cross-reference against `Wells`/`Well_Aliases`/
  `Locations`**: most named wells/springs in Table 1 and Table 10 were
  checked. Several names were found **already independently resolved
  from unrelated sources**, months before this 1992 report was read --
  `Boyd Well`/`Rogers Well`/`Jeppson Well` (NDEP), `Curti Barn`/`Curti
  Domestic Well` (Klein 2007), and "Steamboat Creek at Rhodes Road"
  (this project's own SBRR conductivity-logger site, plus existing
  Locations `SB5`/`SB6`) -- a genuine, independent validation that
  these are the same real, multi-decade monitoring locations. Still
  unresolved (consistent with, and in several cases literally the same
  names as, gaps already flagged in earlier sessions): `83A-6`, `Cox
  1-1`/`COX-1`, stratigraphic test wells (`strat 2/5/6/7/9/13/14`),
  GS-numbered pre-Ormat wells (`GS-58`, `GS-59`), `Steinhardt`,
  `MacKay`, `Woods`, `Tangen`, `PTR-1/2`, `Bianco`, `Brown School`,
  `STMGID Went`. None guessed or fabricated. "Hot spring 6" (sampled
  1977, ceased flowing entirely by 1987 per this same report) is
  flagged as thematically important: exactly the class of
  historically-active-now-dormant Lower Sinter Terrace spring this
  thesis's own spring-remapping fieldwork is designed to find.
- **Cl/B and Cl/Li ratio cross-check, a real quantitative "then vs.
  now" finding**: Sorey & Colvard's 1990-91 Cl/B = 19.3 +/- 1.7 is
  closely matched by this project's own real 2024-2026 thermal FIELD
  samples (Cl/B ~20-23) -- the same conservative-element geochemical
  signature, essentially unchanged 35 years later. NDEP
  domestic/background wells (Boyd, Jeppson, Rogers) show much noisier
  ratios, consistent with their B values sitting near a plausible
  analytical detection limit (0.05-0.18 mg/L) -- read as DL noise, not
  a real signal, matching this project's established dilute/background
  classification for those wells.
- **Discharge-through-time table assembled** (White 1968's 1955/1964
  estimates, Shump 1985, Collar 1990's 1988-89 values, Sorey & Spielman
  2008/2017, this project's own 2026 poster ~27 L/s) -- a single
  ~70-year view, presented explicitly as transcribed literature values
  (not a live query) in both the new notebook and on the website.
- **Barometric efficiency documented as a recommended, not-yet-runnable
  capability, not implemented against real data**: Sorey's method
  (linear regression of spring water level against Reno Airport
  barometric pressure; BE = 0.42-0.45 for springs 6/12, White 1968's
  0.2-1.18 across other vents) is described precisely, and a
  `compute_barometric_efficiency()` stub with only a synthetic
  self-test is included in the notebook (`#| eval: false`, not wired
  into `run_pipeline.R`) -- confirmed via a live query that this
  database has **no barometric/station-pressure parameter anywhere**
  (`Weather_Observations` only has PRCP/TMAX/TMIN/TAVG/SNOW/SNWD), so
  there is nothing real to run this against yet. Mirrors the existing
  "build the capability, wait for real overlapping data" posture
  already used for PHREEQC mixing/inverse/gas-phase.
- **New notebook**: `notebooks/07_historical_context_sorey1992.qmd` --
  the living reference for this thread (mirrors `01`/`05`/`06`'s
  convention). Rendered successfully end-to-end against the real
  operational database. A pre-existing, unrelated data-quality
  artifact was noticed (not fixed) while building this: one
  `Water_Level_Observations.timestamp` value is the malformed string
  `"7-07-10"`.
- **Documentation updated**: `website/references.Rmd` and
  `docs/literature/annotated_bibliography.qmd` gained a full citation
  and annotation for Sorey & Colvard (1992) (previously cited nowhere);
  `website/results.Rmd` gained a new "A Longer Baseline" section (the
  discharge-timeline chart + Cl/B cross-check, with a link to the new
  notebook) placed just before the existing 27 L/s poster-finding
  section; `website/project.Rmd` got a one-sentence tie-in linking
  "Michael Sorey's classic studies" to this specific 1992 report.
- **Full pipeline run (profile 3, skip-ingestion, `MODE="OPERATIONAL"`,
  `BUILD_WEBSITE=TRUE`) completed with 0 stage failures** after the
  `major_ions` fix; `docs/literature/` confirmed intact (43 files,
  including the new Sorey PDF) after `build_website()`'s
  literature-folder-protection wrapper ran (one harmless "Permission
  denied" warning on a file that was already present and unchanged,
  same benign pattern noted in Session 19).
- **Known pre-existing gap, not fixed this session (out of scope)**:
  website pages link to `notebooks/0N_*.html` (e.g. the new
  `notebooks/07_historical_context_sorey1992.html` link added this
  session), but nothing in `run_pipeline.R` or `build_website()` copies
  rendered notebook HTML (`output/reports/notebooks/`, gitignored) into
  `docs/notebooks/` -- these links are very likely already broken on
  the live GitHub Pages site for `06` and now `07` too, not something
  introduced this session.
- Backed up first to
  `database/archive/geochem_operational_pre_sorey1992_<timestamp>.sqlite`;
  verified against a scratch copy before applying to the real database.
  This session's file changes are **not yet committed/pushed to git**.

## Session 28 updates (2026-09-12, continued): 83A-6/Cox 1-1/GS-5 resolved, well-log date-parsing bug fixed

Follow-up to Session 27, per explicit user request to (1) try to resolve
`83A-6`, `Cox 1-1`, or the GS-numbered wells against NDWR/NBMG records,
and (2) dig into the malformed `"7-07-10"` `Water_Level_Observations`
timestamp flagged (not chased down) while building the Session 27
notebook.

- **`83A-6` and `Cox 1-1` resolved via exact NBMG name matches**, found
  directly in `data/raw/nbmg/Geothermal_Wells.csv`/`GEOTHERM06102019.csv`:
  `Well No. 83A-6` (API 27-031-90080, CPI production well, drilled 1987,
  P&A 2003, Sec 6 T17N R20E) and `Cox I-1` (API 27-031-90051, CPI
  injection well, originally drilled as observation well "Cox No. 1" for
  Phillips Petroleum in 1981, Sec 32 T18N R20E -- explicitly distinct
  from the nearby, differently-permitted `Well No. 65-32`/formerly
  "Cox I-2"). New `data/raw/wells/sorey1992_nbmg_resolved_wells.csv` +
  `register_sorey1992_resolved_wells()` (in
  `scripts/ingest/ingest_historical_sorey1992.R`) creates real `Wells`
  rows with these coordinates; `Cox I-1` also got `Well_Aliases` rows for
  `Cox 1-1`/`COX-1`/`Cox1-1`/`Cox well` (the spellings used in this
  report and flagged unresolved under those names in prior sessions).
- **"GS-58" and "GS-59" turned out not to be real well names at all --
  an OCR artifact, not a missing well.** Re-reading Table 1's own
  footnote list (`8From White (1968).` / `9New seep adjacent to well
  GS-5, analysis by Nevada Division of Health Laboratory.`) shows both
  are superscript footnote markers ("8" and "9") that the PDF's OCR
  layer fused directly onto a single real well name, **GS-5** --
  producing "GS-58" (= "GS-5" + footnote 8) and "GS-59" (= "GS-5" +
  footnote 9). Confirmed two independent ways: NBMG's statewide
  compilation has real wells `GS-1` through `GS-8` (the pre-Ormat USGS
  1950-51 thermal-gradient/chemistry test-hole program, White 1968 Plate
  1) but nothing numbered `GS-58`/`GS-59`; and GS-5's own NBMG record
  (API 27-031-80055, Sec 33 T18N R20E, drilled 1950-1951, chemistry
  suite including Cl) matches both the "Well GS-58" row's 1950 sample
  date and footnote 9's literal "new seep adjacent to well GS-5" text
  for the "Spring GS-59" row. Both `sorey1992_table1_chemistry.csv` rows
  now carry `matched_well_name = "GS-5"` and were renamed/recategorized
  accordingly (the GS-58 row -> "Well GS-5, 1950 sample (White 1968)";
  the GS-59 row -> "New seep adjacent to well GS-5 (1991)", stored as a
  `seep`-type Location, not `spring`, since that's literally what the
  footnote calls it).
- **`ingest_historical_sorey1992.R` extended with a coordinate/identity
  backfill path**: previously, once a Locations row existed (even with a
  NULL coordinate), a re-run would never touch it again. Now, for any
  `SOREY1992_*` Locations row with `latitude IS NULL`, a re-run
  re-attempts the `matched_well_name` lookup and -- only if it now
  resolves -- fills the coordinate AND corrects `name`/`site_type`
  (mirrors `register_well_coordinates.R`'s "only fill if currently NULL,
  never overwrite" idiom, extended here to also cover identity fields
  for this one well-justified correction event). Verified idempotent
  (0 further changes on a second re-run) on a scratch copy before
  applying to the real database.
- **Real, independent bug found and fixed while investigating the
  malformed timestamp**: `ingest_well_logs.R`'s `.safe_completion_date()`
  tries `as.Date(x, format = "%m/%d/%Y")` first, and R's `%Y` silently
  accepts a 2-digit year as a literal, unpadded year value (year 7 CE)
  rather than rejecting the format mismatch the way the function's
  design assumed -- so well-log document 104216's
  `completion_date_raw = "7/10/07"` "matched" this format immediately,
  producing the nonsensical `Water_Level_Observations.timestamp` value
  `"7-07-10"` instead of falling through to a better parse. Fixed by (1)
  adding an explicit `%m/%d/%y` format attempt, and (2) a
  plausible-year-range sanity check (1900 to next calendar year) that
  every candidate parse must pass before being accepted -- confirmed
  this doesn't change the result for any of the other 60+ real
  `completion_date_raw` values already in `Well_Log_Documents` (all
  either already 4-digit-year or unparseable OCR noise that still
  correctly returns `NA`). The one bad row (observation_id 153437) was
  corrected directly to `2007-07-10` (plausible: document 104216 is a
  "WELL DRILLER'S PLUGGING REPORT," i.e. an abandonment report, dated
  July 2007) -- this is now the only real `driller_report`-source
  timestamp correction needed database-wide; confirmed no other
  malformed timestamps exist in `Water_Level_Observations`.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_sorey_resolve_<timestamp>.sqlite`,
  verified against a scratch copy first): 3 new `Wells` rows (`83A-6`,
  `Cox I-1`, `GS-5`), 4 aliases added for `Cox I-1`, 4 Locations rows'
  coordinates/identities backfilled (`83A-6`, `Cox 1-1`, and both
  GS-5-derived rows), 1 `Water_Level_Observations` timestamp corrected.
  `notebooks/07_historical_context_sorey1992.qmd` updated with a new
  "4.1 Resolving 83A-6, Cox 1-1, and the GS-58/GS-59 OCR artifact"
  section and an updated timestamp-bug aside; re-rendered successfully
  against the real database.
- **Still unresolved, not attempted this session** (consistent with
  prior sessions' flags, none guessed): the stratigraphic test wells
  (`strat 2/5/6/7/9/13/14`), `Steinhardt`, `MacKay`, `Woods`, `Tangen`,
  `PTR-1/2`, `Bianco`, `Brown School`, `STMGID Went`, `OW-1`. "Hot spring
  6" also remains genuinely unresolved (no modern counterpart identified
  in this database) -- unchanged from Session 27, still flagged as
  thematically important for the thesis's own spring-remapping work.
- **Incidental catch-up noticed while re-running `register_well_network()`**
  to pick up the new `Cox I-1` aliases: a `14-33 -> Galena 3`
  `Production_Port_Links` row from Session 22's `dhakal_well_network.csv`
  edit had apparently never actually been applied to the real operational
  database until now (link_id 25) -- a harmless, idempotent catch-up, not
  a new decision.
- This session's file changes (`scripts/ingest/ingest_historical_sorey1992.R`,
  `scripts/ingest/ingest_well_logs.R`, `scripts/run_pipeline.R`,
  `data/raw/historical/sorey1992_table1_chemistry.csv`,
  `data/raw/wells/sorey1992_nbmg_resolved_wells.csv` [new],
  `data/raw/wells/well_aliases.csv`,
  `notebooks/07_historical_context_sorey1992.qmd`) are **not yet
  committed/pushed to git**. Several CRLF files (`ingest_historical_sorey1992.R`,
  `ingest_well_logs.R`, `run_pipeline.R`) were edited via the established
  `readLines()`/`writeLines()` round-trip since the `edit` tool's
  exact-string matching intermittently failed against them, same
  recurring caveat as many prior sessions -- notably, this session also
  found that a file freshly created by the `write` tool itself
  (`ingest_historical_sorey1992.R`, `07_historical_context_sorey1992.qmd`)
  can already come out CRLF-terminated on this Windows setup, not just
  pre-existing files -- worth remembering for any brand-new file, not
  just edits to old ones.

## Session 28 continued (2026-09-12): Sorey & Colvard (1992) Tables 3, 6-9, and Appendix G mined

Follow-up to the same session's 83A-6/Cox 1-1/GS-5 resolution work, per
explicit user request to "touch all of" Table 8 (stratigraphic test
wells), Appendix G (stream discharge/chloride flux), Table 3 (South
Truckee Meadows wells), and to scope Tables 4-7/9 -- read directly via
`pdftotext -layout` again, not guessed.

- **Table 8 (stratigraphic test wells) registered as real, coordinate-less
  provisional `Wells` rows** (strat 2, 5, 6, 7, 8, 9, 13, 14;
  `well_role='monitor'`) via new rows appended to
  `data/raw/wells/sorey1992_nbmg_resolved_wells.csv`. No coordinates exist
  anywhere in the source table; two real proximity clues from the report's
  own text are preserved as prose notes only, never converted into a
  fabricated coordinate: strat 13 "located next to CPI production well
  23-5" (independently corroborated by a real hydraulic-connection signal
  -- strat 13's water level rose during a 23-5 shut-in), and strats 2/5/9
  "in the general vicinity of the Cox 1-1 injection well". Real
  depth/formation/temperature/water-level-change facts captured in
  `notes` for all eight.
- **Table 3 (South Truckee Meadows ground-water wells) -- two new exact
  NBMG matches, one tentative, several still unresolved.** `Steinhardt`
  and `Brown School` are exact NBMG Geothermal_Wells name matches
  ("Steinhardt Geothermal Well"; "Brown School Geothermal Well", owned by
  "Brown Elementary School" -- an unambiguous identity confirmation), both
  independently corroborated by the report's own directional description
  (NE / N of the ACEC respectively) matching their real coordinates. `Bianco`
  is only a **surname match** in NDWR's Truckee Meadows WellLogQuery table
  ("BIANCO, U J", Log 5916, Sec 28 T18N R20E, completed 1961) --
  resolved to a bare PLSS-section centroid via the BLM PLSS REST service
  (`.convert_plss_to_latlon()`, reused from the well-log parser,
  `coordinate_uncertainty_m=800`), and flagged as **tentative, not
  confirmed**: its NDWR drill depth (232 ft) does not match Table 3's own
  Bianco depth (400 ft). `PTR-1`, `PTR-2`, `STMGID MW-3`, `STMGID MW-4`
  remain genuinely unresolved after a fresh NDWR/NBMG owner-name search
  (NBMG's only STMGID-named record, "STMGID Well 4 Shadowridge", is a
  production well, not this monitor-well pair, and was explicitly NOT
  used) -- all four registered as real, coordinate-less provisional
  `Wells` rows anyway, carrying their Table 3 depth/temperature/
  chloride-range/water-level-decline facts in `notes` rather than leaving
  them stranded in prose only. `Herz-2` (explicitly a *geothermal* well
  per the report's text, distinct from "the shallower Herz domestic
  well") could be either of NBMG's two already-ambiguous "Harold Herz
  Geothermal Well 1/2" candidates (flagged since Session 3, ~1.3 km
  apart) -- Table 3's own OCR for this well is split across multiple
  garbled rows and could not be confidently disentangled; left
  inconclusive, not guessed.
- **Tables 6/7 (CPI/SB GEO well-completion information) filled a
  currently-100%-empty field.** `Wells.top_perforation`/
  `bottom_perforation` were NULL for every CPI/SB GEO well in this
  database, even the already-coordinate-resolved ones. New
  `data/raw/wells/sorey1992_perforation_data.csv` +
  `register_sorey1992_perforation_data()` (in
  `ingest_historical_sorey1992.R`) fills them, but only after real,
  well-by-well verification -- the source table's OCR layout has visible
  column-alignment slippage across rows, so each well's casing-depth +
  open-hole-thickness was checked to reconcile exactly against its
  stated total depth before being trusted (confirmed for every SB GEO
  well and for 83A-6). Filled for `83A-6`, `Cox I-1`, `PW-1`, `PW-2`,
  `PW-3`, `21-5R`, `IW-3` (7 wells, 18 fields total) -- per-field,
  fill-only-if-NULL, never overwriting an existing value (mirrors
  `register_well_coordinates.R`'s idiom). **Two real, deliberately
  unfilled conflicts**: `23-5`'s 1990-era report depth (2422 ft) is 19%
  shallower than the 3001 ft already on record (NDOM-sourced), and
  `IW-2`'s 1990 report depth (1403 ft) is less than a third of the
  4700 ft on record -- both almost certainly explained by subsequent
  deepening of these still-active wells, not a data error or misread.
  Rather than overwrite or awkwardly average, the 1990 construction facts
  are recorded in `Wells.notes` as explicitly historical, and
  `top_perforation`/`bottom_perforation` were left NULL for both.
- **Appendix G (stream discharge and chloride flux) -- documented, not
  parsed further.** Confirms the real 1988-89 methodology behind the
  already-used Collar (1990) discharge numbers: chloride as a
  conservative tracer, an 820 mg/L thermal / 6 mg/L non-thermal
  end-member split, gaining/losing-reach mass-balance equations --
  methodologically almost identical to this project's own SBRR/SBBV Cl
  mass-balance approach, predating it by ~35 years. Four real synoptic
  survey dates identified (6/26-6/30/1988, 7/1-7/2/1988, 8/9/1988,
  3/4/1989) across ~40 named stream/ditch stations. **Deliberately not
  parsed further**: the raw per-station table (Table G-1) is visibly
  OCR-misaligned (values shifted relative to station-name rows, in some
  blocks by a full row) -- the same class of "real data trapped in a
  badly-OCR'd table" problem already flagged for the NDEP TFT Appendix D
  tables and well-log lithology tables. The aggregate numbers actually
  used in the discharge-timeline chart are already the synthesized
  output of this same appendix, so nothing new was lost by not parsing
  it further; a denser historical Cl-flux series would require reading
  the scanned page images directly, not the OCR text -- flagged as a
  much larger, separate effort, not attempted.
- **Table 9 (reservoir parameters) -- reference-only, no schema change.**
  Four dated aquifer/interference-test results (1980, 1986, 1987, 1988)
  with real transmissivity (~1,250-9,500 ft2/day) and storage-coefficient
  (~10^-4-10^-3) values, added as a plain reference table in the notebook
  since no table in the current schema models a dated aquifer test and
  no immediate analytical use was identified; worth revisiting if
  hydraulic-gradient work ever needs a real transmissivity/storage
  reference range.
- **Tables 4/5 (CPI/SB GEO production intervals since 1986) --
  deliberately NOT built.** Real, structured, dated on/off production
  intervals with net production rates exist in the source, but modeling
  them properly would need a new table distinct from the current
  `Production_Port_Links`/`well_role` (which model the *current*,
  2024-Dhakal-diagram flow network, not a historical day-by-day
  production record) -- flagged as a candidate future addition, not a
  quick add, and out of scope for this pass.
- **The 40 figures**: re-confirmed out of scope -- line-plot hydrographs
  with no accompanying data table, not extractable without digitizing
  pixel positions from scanned page images.
- **`notebooks/07_historical_context_sorey1992.qmd` substantially
  extended**: new subsections 4.2 (Table 3), 4.3 (Table 8), 4.4 (Tables
  6/7), a new "Appendix G and Table 9" section, updated cross-reference
  table/prose reflecting all of the above, and a new changelog row.
  Rendered successfully end-to-end against the real operational
  database (all new query chunks execute cleanly).
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_sorey_tables368_<timestamp>.sqlite`,
  verified against a scratch copy first): 15 new provisional/resolved
  `Wells` rows, 18 `top_perforation`/`bottom_perforation` fields filled
  across 7 wells, 9 historical-construction notes appended. Idempotent
  re-run confirmed (0 new rows/fields on a second pass).
  `export_geopackage()` re-run cleanly afterward (13 layers, `wells`
  186 rows up from 180, `locations` 171 up from 167, `major_ions` 2822
  up from 2805 -- no NULL-geometry regressions from the new
  coordinate-less rows, since none of them feed a GIS layer with an
  unconditional `geom_wkt` build). QC re-run clean (0 PHREEQC failures).
- **Not done this session**: no attempt to disambiguate `Herz-2` further
  (would need the actual scanned Table 3 page image, not just OCR text);
  Tables 4/5 not modeled; Appendix G's raw station-level data not
  digitized. This session's file changes are committed and pushed to
  git (see commit history) -- includes a `git add -f` for the new
  gitignored `data/raw/wells/sorey1992_perforation_data.csv`, per this
  project's standing convention for hand-maintained CSVs under the
  blanket-ignored `data/raw/`.

## Session 29 (2026-09-12, continued): Leapfrog 3D geologic model export -- scoped as a proposed direction, not built

User asked about Leapfrog-ready well-data layers, incorporating fault
data (from the Dhakal figure or literature) and eventually lithology/
alteration for a full 3D geologic model to inform PHREEQC end-member
grouping and a future MODFLOW build, and whether to overlay in ArcGIS
first. Checked feasibility directly against the database rather than
guessing, then wrote up the full scope as a new **"Planned: Leapfrog 3D
geologic model export"** section in `README.md` (right after the
existing "Planned: potentiometric surfaces" section) -- **nothing was
built this session**, this is documentation/scoping only, for a future
session to implement.

- **Well collar data: mostly ready.** 109 of 205 `Wells` rows have
  lat/lon + `elevation_m` + `total_depth` all populated (collar-ready);
  ~76 more have partial data. No deviation surveys exist anywhere in
  this project, so every hole would import as a straight vertical trace
  -- stated explicitly in the README, not silently assumed.
- **Lithology: not ready, a real gap.** `Well_Lithology` has only 5
  rows, all `well_id = NULL` and tagged
  `confidence=ocr_heuristic_unvalidated` (unusable OCR garbage from the
  well-log pipeline, see Sessions 9-11/24). 83 wells have
  `top_perforation`/`bottom_perforation` (casing/screen interval) --
  useful as a distinct "completion interval" layer, explicitly NOT the
  same thing as lithology.
- **No fault data or alteration data exists anywhere in this project.**
  The only Dhakal-sourced spatial data on disk
  (`data/raw/arcgis/dhakal .shp/`) is well points and power-plant
  polygons, not fault traces -- the Dhakal Figure 1 fault map (and
  possibly White et al. 1964, PP 458-B, Plate 1) are raster figures in
  PDFs, not georeferenced layers, and need manual digitizing (ArcGIS,
  using this project's own well coordinates as control points), not
  something OCR/scripting can extract. No alteration source has been
  identified at all yet.
- **Proposed design** (full detail in README.md): a new, separate,
  optional pipeline stage (`scripts/leapfrog/export_leapfrog.R`,
  `RUN_ANALYSIS$leapfrog_export`, default `FALSE`) mirroring
  `export_geopackage.R`'s pattern exactly -- never replaces or slows
  down the GeoPackage export. Proposed "ArcGIS out, ArcGIS back in"
  loop: export wells/locations to the GeoPackage (already possible
  today) as digitizing control points -> user digitizes faults/
  alteration in ArcGIS -> a new `ingest_fault_traces.R` (mirrors
  `register_facility_areas.R`'s `sf::st_read()` + reproject pattern)
  reads the shapefile back into new `Fault_Traces`/`Alteration_Zones`
  tables -> `export_leapfrog.R` reformats those same tables into
  Leapfrog's collar/survey/interval/polyline input format.
- **Three open decisions explicitly deferred to the user, not guessed**:
  (1) coordinate system for the Leapfrog export (lat/lon WGS84 vs. UTM
  Zone 11N meters -- leaning UTM but undecided); (2) who digitizes
  faults and how (ArcGIS-led with well-coordinate control points
  recommended over a rough automated pixel-referenced attempt); (3)
  alteration data source (White et al. 1964, PP 458-B is an unchecked
  candidate; otherwise stays out of scope).
- **Proposed 4-phase build order for the next session** (README has
  full detail): (1) `export_leapfrog_wells(con)` alone -- collar +
  assumed-vertical survey + completion-interval proxy, buildable today,
  no external dependency; (2) `Fault_Traces`/`Alteration_Zones` schema
  + ingestion, structure-only, testable against a synthetic/empty
  shapefile (same "build the capability, wait for real data" posture
  already used for PHREEQC mixing/inverse); (3) extend
  `export_leapfrog.R` once real digitized fault/alteration data exists,
  resolving the CRS decision then; (4) much later, out of scope for now
  -- a MODFLOW grid/zone export and revisiting PHREEQC end-member
  grouping by fault-bounded compartment.
- **Not done this session**: no code written, no schema changes, no
  database changes -- purely a README.md scoping section plus this
  AGENTS.md entry. `README.md` edited via the established
  `readLines()`/`writeLines()` round-trip (CRLF file, `edit` tool's
  exact-string matching failed against it, same recurring caveat as
  every other CRLF file in this project). Not yet committed/pushed to
  git.

## Session 30 (2026-09-25): Leapfrog export, real PHREEQC mixing/inverse, ArcGIS Cl points, statistics-driven Cl-timeline work, Steinhardt data-quality fix

Large session executing (not just scoping) the Leapfrog/PHREEQC/ArcGIS/
statistics plan from Session 29's scoping work, plus two new literature
documents and a real, previously-undetected data-quality fix.

- **New literature**: `Collar.pdf` (Collar, R.J. and Huntley, D. 1990,
  12th New Zealand Geothermal Workshop) and `of00-037.pdf` (Janik et al.
  2000, Anderson Springs/SE Geysers, explicitly flagged as a **different
  geothermal system**, methodological analog only -- same pattern as the
  Newman-Colorado flag). Collar & Huntley's Figure 1 is a real fault and
  air-photo-lineament map with 10 already-coordinated wells visible on it
  (a materially better fault-digitizing candidate than the Dhakal flow
  diagram); gives a second reservoir-parameter point (spring 42w, T=3000
  ft2/day, S=2.6e-3) and a discharge-deficit statistic (3-4 gpm measured
  vs. 34-40 gpm predicted, 1988). Cited in `references.Rmd` and
  `annotated_bibliography.qmd`; both added to `notebooks/
  07_historical_context_sorey1992.qmd` (new Section 4.6). Cox I-1's
  previously-NULL elevation filled (5050 ft = 1539.24 m) from this source.
- **`scripts/leapfrog/export_leapfrog.R` built and wired in**
  (`RUN_ANALYSIS$leapfrog_export`, default FALSE): collar/survey/
  completion-interval CSVs in UTM Zone 11N (EPSG:26911) -- resolves the
  CRS open decision from Session 29's scoping. 110 wells fully
  collar-ready, 95 partial (reference-only), all vertical (no deviation
  surveys exist), 74 with a completion-interval (explicitly NOT
  lithology) proxy.
- **`Fault_Traces`/`Alteration_Zones` schema built**
  (`database/schema/11_fault_traces_schema.R`), structure-only -- no real
  digitized fault/alteration data yet. Distinguishes mapped faults
  (inferred/concealed) from air-photo lineaments, per Collar & Huntley's
  own legend.
- **First REAL (non-synthetic) PHREEQC mixing and inverse runs.**
  Populated `data/raw/phreeqc/mixing_config.csv`/`inverse_config.csv`
  (previously header-only templates) with real sample_ids: thermal
  end-member = sample 816 (SBF_0001, Cl=815 mg/L), meteoric end-member =
  sample 829 (Boyd Domestic Well, Cl=45 mg/L) -- explicitly a
  typical/representative end-member pair, not a real-time-paired
  validation (same posture as Sorey & Colvard's own 820/6 mg/L split).
  Mixing run stored 1,443 real `PHREEQC_Mixing_Results` rows; found that
  `SBW_0002` (Cl=849) is slightly MORE concentrated than the chosen
  thermal reference itself (mixing fraction 1.044) -- a genuine, novel
  finding, not an error. Inverse run (target=Soccer Field Monitoring
  Well, sample 827; end-members 816+829; phases Calcite+Quartz) found 1
  real candidate solution (unlike the synthetic self-test, which finds 0
  due to a known C(-4) numerical quirk).
- **New `chloride_points` GeoPackage layer** (`export_geopackage.R`) --
  one row per real Cl sample/date/location, for ArcGIS's own
  interpolation tools to consume directly (Empirical Bayesian Kriging/
  IDW), distinct from the all-major-ions `major_ions` layer. 763 rows.
- **Statistics-driven Cl-timeline analysis, added to notebook 07**: a
  naive Cl-vs-year regression across all thermal-influenced samples is
  significant (p=0.0099) but this is confounded by which wells count as
  "thermal" -- excluding two 2024-only intermediate NDEP wells weakens it
  to marginal (p=0.099); reported honestly as an open question, not a
  confirmed trend. A proper two-sample t-test on real thermal Cl/B
  ratios (excluding Cox and the SBRR/SBBV creek mixing points) finds the
  1990-91 vs. 2024-2026 difference (19.6 vs. 21.9) is small but
  **statistically significant** (p=0.015) -- revises the earlier
  Session 27 "closely matching... essentially unchanged" claim to
  something more precise. Documented why the discharge-timeline chart
  has no confidence intervals (no source reports measurement
  uncertainty -- fabricating one would be worse than omitting it).
- **New database-computed discharge point**: this project's only real
  paired Cl+discharge dataset (SBRR Cl=17.1, SBBV Cl=126 mg/L, both
  2026-05-01; USGS gauge 10349300 discharge ~11.2 cfs near the SBRR
  sample time) gives Q_TW = 42.1 L/s using the same formula as the
  poster's own 27 L/s figure -- a real, reproducible, distinctly-dated
  point, not a re-quote of the poster. The ~56% gap versus the poster's
  averaged figure is larger than the ~25%-or-less seasonal Cl-flux
  variability Sorey & Spielman (2017) themselves document (already
  cited in this project, not a new source) -- flagged as a real,
  partially-explanatory effect (matches the user's own recollection of
  seasonal Cl-outflow variability from their poster), not a full
  reconciliation.
- **Real, previously-undetected data-quality fix: Steinhardt's chloride
  range.** Table 3 of Sorey & Colvard (1992) had (in Session 28-continued)
  attributed a "16-22 mg/L" chloride range to the Steinhardt well from
  the table's own OCR'd row position. Re-reading the report's narrative
  text (p.52) directly shows it unambiguously ties a 300-to-140 mg/L
  chloride DECLINE since 1987 to "the mixed-water Steinhardt well"
  specifically -- the narrative is far less prone to the already-flagged
  OCR row-misalignment than a table cell position. Corrected
  `Wells.notes` for both Steinhardt and Brown School (the table value
  most likely belongs to Brown School instead, or is itself
  unreliable -- left unconfirmed, not guessed) and added two real dated
  Lab_Analyses rows for Steinhardt (1987=300 mg/L, ~1990=140 mg/L,
  bracketing the described decline; a new Locations row created for it
  since it previously had none).
- **Plots reworked three times this session per direct, iterative
  critique** -- worth recording the exact feedback loop since it's a
  real example of catching a live analysis mistake: (1) well/spring
  labels and lines added to the Cl-timeline plot, connecting real repeat
  measurements, with the 6 single-snapshot 2026 FIELD samples dropped
  from that specific plot (shown elsewhere) to reduce crowding; (2) the
  discharge chart gained the two new points above with text labels; (3)
  the Cl/B plot was consolidated from two separate, confusingly similar
  attempts into one (date on the x-axis, not era-on-y), with t-test
  statistics moved into the figure caption -- and a live mistake was
  caught and fixed mid-session: an early re-run of this plot in the
  console forgot to exclude the background/domestic and intermediate
  wells, pulling in Boyd/Jeppson/Rogers' near-zero-boron ratios and
  inflating the "modern" mean to 83 instead of the correct 21.9; caught
  immediately by comparing against the already-correct notebook version
  before it was ever written anywhere permanent.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_steinhardt_fix_<timestamp>.sqlite`):
  Steinhardt/Brown School notes corrected, 1 new Locations row, 2 new
  Sampling_Events/Samples/Lab_Analyses rows, Cox I-1 elevation filled.
  QC re-run clean (0 PHREEQC failures); GeoPackage re-exported cleanly
  (14 layers now, up from 13, `major_ions` 2824 up from 2822, `locations`
  172 up from 171); Leapfrog export re-verified (110/95/220/74 rows,
  unchanged in count but now includes Cox I-1's elevation).
- **Not done this session**: Brown School's real chloride range remains
  genuinely unconfirmed (flagged, not resolved); no attempt yet to
  digitize real fault traces from Collar & Huntley Figure 1 (schema
  ready, no data); this session's file changes are committed and pushed
  to git (see commit history).

## Session 31 (2026-09-25, continued): README setup guide, barometric-pressure ingestion + real BE calculation, facies-clustering/fault-overlay Q&A

Follow-up covering three user requests: a deeper README setup/run
guide (written, no build needed); scoping a real barometric-pressure
source (answered: NOAA LCD or IEM ASOS for Reno Airport, no live web
fetch available this session); and, once the user supplied real IEM
ASOS pressure data, building the actual ingestion + a real barometric-
efficiency calculation. Also answered direct questions about the
existing facies-clustering work and fault-trace overlay status.

- **README.md**: new top-level "Setup and Running the Pipeline"
  section (prerequisites incl. optional feature-specific packages and
  the PHREEQC executable, first-time setup, non-interactive/scripted
  invocation with a real `RUN_INGEST`/`RUN_ANALYSIS` example, typical
  workflows, where outputs land) inserted right after Overview, plus a
  matching TOC entry. Edited via `readLines()`/`writeLines()` (default
  `"\n"` separator) since this is a CRLF file.
- **Facies clustering / fault-trace overlay -- answered, nothing new
  built** (direct answers to the user's questions, confirmed by reading
  the actual scripts): `scripts/analysis/cluster_hydrochemical_facies.R`
  and `facies_depth_map.R` are pure in-R/ggplot analyses -- cluster
  assignments are **not** written to any database table, have **no**
  GeoPackage layer, and there is **no** flag/metadata table recording
  which clustering method (Ward hierarchical, k, silhouette score,
  mclust cross-check agreement %) produced a given result -- all of that
  currently only exists as console messages and in-memory objects when
  `run_facies_clustering()` is called from the notebook. Real fault
  traces do NOT exist yet from any source, including Dhakal: the only
  Dhakal-sourced spatial data on disk (`data/raw/arcgis/dhakal .shp/`)
  is well points and power-plant polygons, not fault lines -- the
  best real fault-trace candidate remains Collar & Huntley (1990)
  Figure 1 (already flagged in Session 30, still not digitized). The
  `Fault_Traces`/`Alteration_Zones` schema (`11_fault_traces_schema.R`,
  Session 30) is structure-only and would receive Collar & Huntley
  traces once digitized in ArcGIS, per the Session 29 "ArcGIS out,
  ArcGIS back in" loop already scoped in README. Recommended next step
  if the user wants this taken further: (1) digitize Collar & Huntley
  Figure 1 in ArcGIS using this project's own well coordinates as
  control points, ingest via a new `ingest_fault_traces.R`; (2) add a
  small persisted `Facies_Clusters`/`Facies_Cluster_Assignments` table
  (method, k, silhouette/agreement metadata + per-sample cluster
  label) and a GeoPackage layer, so the clustering result can be
  overlaid against the digitized faults in ArcGIS the same way
  `chloride_points` already supports ArcGIS-side interpolation --
  neither built this session, both flagged as concrete next steps only.
- **Barometric pressure source scoping** (before the user supplied real
  data): recommended NOAA NCEI Local Climatological Data (LCD) for the
  same Reno Airport station already in `Weather_Stations`
  (`USW00023185`) as primary, with the Iowa Environmental Mesonet (IEM)
  ASOS archive (mesonet.agron.iastate.edu) flagged as a quicker
  bulk-download fallback -- explicitly caveated as not live-verified
  since web search/fetch was unavailable this session. The user then
  supplied real IEM ASOS data directly, matching the fallback recommendation.
- **New real barometric-pressure ingestion**:
  `data/raw/airpressure/README.md` (source, download process, file
  format, database landing spot, known limitations) +
  `scripts/ingest/ingest_barometric_pressure.R`
  (`ingest_barometric_pressure(con, base_dir = "data/raw/airpressure")`).
  Deliberately reuses the existing generic `Weather_Observations`/
  `Weather_Stations` tables (no new schema) -- `parameter = "MSLP"`,
  `unit = "hPa"`, `date` holds a full hourly timestamp (the table's PK
  is `(station_id, date, parameter)`, which tolerates this fine).
  Reuses station_id `USW00023185` (the same physical Reno Airport
  already used for NOAA GHCN daily temperature/precipitation) rather
  than registering a second station, even though IEM's own reported
  ASOS coordinate differs by ~2.7 km from the existing GHCN coordinate
  on file (both real points on/near the same airport; the existing
  coordinate is left untouched, per this project's "never overwrite an
  existing field" convention -- only logged to the console). Any file
  anywhere under `data/raw/airpressure/` whose header matches the IEM
  export's column signature is auto-detected, mirroring the existing
  NOAA-weather "new file just works" convention. Idempotent via
  `Weather_Files_Processed` + an anti_join on `(station_id, date,
  parameter)`. Wired into `run_pipeline.R` as
  `RUN_INGEST$barometric_pressure` (`TRUE` in profiles 1/2).
- **New real barometric-efficiency calculation**
  (`scripts/analysis/barometric_efficiency.R`,
  `run_barometric_efficiency()`), replacing the Session 27/29
  synthetic-only stub in `notebooks/07_historical_context_sorey1992.qmd`
  now that real paired data exists. Computes BE two ways per eligible
  well -- Sorey's original level-vs-pressure regression, and a
  first-differenced change-vs-change regression that removes any
  secular trend (a full calendar year of daily transducer data is not
  the same situation as Sorey's own one-week synoptic campaign, where a
  trend has no time to matter; both forms are reported side by side,
  neither presented as simply "more correct"). Deliberately prefers a
  Steamboat Hills-area well (reusing `facies_depth_map.R`'s own
  bounding box) for the overlay plot over whichever well has the most
  overlapping days region-wide, since most of this database's
  `Water_Level_Observations` network is the much wider South Truckee
  Meadows/Reno basin, not Steamboat-specific.
- **Real result**: only two wells qualify as both continuous
  (2025 daily transducer) AND inside the Steamboat field AND
  overlapping the new pressure record -- **STMGID MW10** and
  **STMGID MW3** (South Truckee Meadows GID monitoring wells, resolved
  in Session 4). BE = 0.58/0.60 (level method) and 0.34/0.29 (diff
  method) -- inside White (1968)'s 0.2-1.18 range and the same order
  of magnitude as Sorey & Colvard's own 0.42/0.45 for springs 6/12. Read
  as a real methodological validation that the calculation behaves
  sensibly on real data, explicitly **not** a claim that Steamboat's
  actual thermal springs share this BE -- neither well is a thermal
  spring, and getting a real spring-specific BE still needs continuous
  water level at an actual spring/CPI/SB GEO well overlapping a
  pressure record, which doesn't exist yet. `run_barometric_efficiency()`
  is written to pick up such a well automatically the moment one
  qualifies, not hardcoded to MW10/MW3.
- **Real bugs found and fixed while building/testing this** (all on a
  scratch copy first): `find_eligible_wells()`'s well x method_type
  grouping could return more than one row per `well_id`, causing a
  many-to-many join and duplicate rows in the results table -- fixed
  with `distinct(well_id, .keep_all = TRUE)`. The overlay plot's water-
  level series was pulled for the well's ENTIRE historical record
  (decades, in one case back to 2003) while the pressure series only
  covered 2025-2026 -- `facet_wrap(scales = "free_y")` silently hid the
  mismatch rather than erroring; fixed by restricting both series to
  the real intersecting date range before plotting.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_barometric_<timestamp>.sqlite`,
  verified against a scratch copy first): 15,154 new hourly MSLP
  `Weather_Observations` rows (2025-01-01 through 2026-09-24). Notebook
  07's barometric section rewritten from stub to real result + new
  changelog row; rendered successfully end-to-end against the real
  operational database (`quarto render`, confirmed clean in this
  session, not just assumed).
- **Not done this session**: no `Facies_Clusters` persistence table or
  GeoPackage layer built (recommended above, not requested as a build
  yet); no fault traces digitized; this session's file changes are not
  yet committed/pushed to git.

## Session 32 (2026-09-25, continued): data-folder README sweep, real earthquake catalog, temp-pressure/precip/seismicity analysis, well-completion visualization, fault-trace ingest built

Large follow-up covering a full documentation sweep plus several new
real (not synthetic) analyses requested together: pulling the original
Sorey & Colvard (1992) barometric hydrographs, precipitation-recharge
and earthquake cross-checks, a well-completion/confining-layer
visualization, and scoping PHREEQC's conceptual role -- all written up
in `notebooks/07_historical_context_sorey1992.qmd`.

- **Data-folder README sweep**: new top-level `data/README.md` (the
  three-layer raw→ingest→database→derived pattern, reproducibility
  rules, a full subfolder index table) plus 13 new per-folder
  `README.md` files for previously-undocumented `data/raw/` subfolders
  (`arcgis`, `conductivity`, `discharge`, `earthquakes`, `historical`,
  `images`, `isotopes`, `nbmg`, `ndom`, `noaa`, `phreeqc`, `usgs`,
  `wells`) -- `field`/`ndep`/`ndwr`/`loggers`/`lab` already had
  adequate `README.Rmd`/`README.md` documentation from earlier
  sessions and were left as-is rather than duplicated.
- **Real USGS earthquake catalog ingested for the first time**: pulled
  directly via the USGS FDSN Event Web Service (`webfetch`, not a
  search -- a real, cited data API), 139 events, greater Reno/Washoe
  Valley/Tahoe region, 2025-01-01 to 2026-09-25, M≥1.5. New
  `database/schema/12_earthquake_schema.R` (`Earthquake_Events`,
  pre-computed haversine distance to the Steamboat field center) +
  `scripts/ingest/ingest_earthquakes.R`, wired into `run_pipeline.R` as
  `RUN_INGEST$earthquakes`. `data/raw/earthquakes/README.md` documents
  the exact reusable query URL. Verified idempotent on a scratch copy
  before applying to the real database.
- **Real cross-checks against this catalog, both honestly reported**:
  the 3 nearest real events (M1.5-1.6, ~3-4 km, near Virginia City, May
  2025) overlap the STMGID water-level record but show **no detectable
  step-change** beyond the ~0.1-0.2 ft baseline daily noise at either
  MW10 or MW3 -- a real negative result, not omitted. **No earthquake
  in the catalog overlaps the temperature-logger deployment window at
  all** (loggers started 2026-04-14; every event within ~15 km predates
  that) -- stated plainly as a real data gap, not stretched into a
  comparison against a distant (>16 km) later event.
- **Real hourly temperature-vs-barometric-pressure test, testing the
  boiling-point-suppression ("inverse relationship") hypothesis
  directly**: at hourly, first-differenced resolution, well **A009**
  (`SBW_0002`, the hottest real logger, 62.8-77.2°C) shows a real,
  highly significant inverse coupling (r=-0.17, p<1e-10, n≈1400) --
  small effect size but directionally consistent with the mechanism.
  This flips sign from a naive **daily**-resolution test (r=+0.35,
  p=0.0045) -- explained, not just noted, as daily-averaging aliasing
  the true short-lag coupling. Fumarole **A005** (13.8-88.0°C, the
  widest range of any logger) shows **no significant coupling** at
  either resolution and no spike-vs-pressure-drop alignment -- a real,
  mixed (not uniformly positive) result across the two most
  boiling-adjacent sites.
- **STMGID MW10 vs. MW3 barometric-efficiency correlation-quality gap,
  explained**: per the user's own observation that MW10 "is not very
  well correlated" -- confirmed (MW10 diff-method R²=0.25 vs. MW3's
  R²=0.38) and traced to a real, physical, falsifiable candidate cause:
  MW10's screened interval is 480 ft (220-700 ft) vs. MW3's 100 ft
  (186-286 ft) -- a well open across 5x the interval length is more
  likely averaging more than one real hydrostratigraphic zone's
  response, adding noise to a clean single-zone barometric signal.
  Documented as a real hypothesis consistent with the data, not proven
  outright (no true nested piezometer pair exists yet to test it
  directly).
- **Real precipitation-recharge check**: the largest 2025-2026 storm
  (2025-12-25, 46.2 mm, part of a 2025-12-21 to 12-26 >110 mm system)
  produces a real, visible ~0.27 ft rise at MW10 (deep/long-screened)
  peaking on the storm date, with **no comparable signal at MW3**
  (shallow/short-screened) -- reported with the honest caveat that a
  big storm also brings a real barometric-pressure drop, so this one
  event alone cannot cleanly separate a recharge response from a
  barometric one at MW10.
- **Sorey & Colvard's original 1988 barometric hydrographs (Figures
  39-40) rendered and embedded directly** in the notebook (via
  `pdftools::pdf_convert()` on pages 96-97 of the real PDF, regenerated
  on demand rather than committing a static image, consistent with
  this project's reproducibility rule) -- read carefully alongside the
  real 2025-2026 STMGID result: the original figures show the same
  tension (a real but modest barometric coupling, easily dominated by
  a slower multi-day water-level trend), not a cleaner historical
  signal than what the current data shows.
- **New well-completion-interval / confining-layer visualization**
  (`scripts/analysis/well_completion_profile.R`,
  `plot_well_completion_profile()`) -- explicitly a completion-interval
  inventory, **not lithology**: `Well_Lithology` has only 5 rows, all
  `well_id = NULL`, tagged `confidence = ocr_heuristic_unvalidated`
  (unusable OCR garbage, confirmed directly rather than assumed from
  memory). Flags wells with a real screened interval >200 ft as
  `long_open_interval` (likely multi-zone: `21-5R`, `STMGID MW10`,
  `Cox I-1`, `83A-6`, `PW-3`). **Honest limitation stated plainly**: no
  two wells in this database currently sit close together with
  different screen depths AND a current water level, so a real
  vertical-head-difference (confining-layer) argument cannot yet be
  made from head data alone -- checked directly (STMGID MW10/MW3 are
  ~2.5 km apart at very different elevations, so their head difference
  is dominated by topography, not a shared confining layer).
- **Real, minor data-quality bug found and fixed while building the
  completion-interval plot**: well_id 149 ("Unidentified Well (NDWR
  Log 129060)") had `top_perforation`/`bottom_perforation` reversed
  (84/35 instead of 35/84) -- an OCR/parsing ordering slip, fixed
  directly in the database (a one-row, unambiguous correction, not a
  parser rewrite).
- **PHREEQC's role in this composite picture scoped, not built**: gas-
  phase equilibria (`12_run_phreeqc_gas_phase.R`) is flagged as the
  most direct conceptual link (a `GAS_PHASE` model is fundamentally a
  pressure-equilibrium calculation, physically the same mechanism
  tested against A009/A005 above) -- running a real gas-phase model
  across this project's real MSLP range for a real dissolved-gas
  sample would let PHREEQC predict the response and test it against
  the real A009 finding directly; not attempted this session (needs a
  real dissolved-gas-bearing sample identified first). A second
  possibility (SI tracking through a real before/after recharge event)
  is similarly scoped, not run -- no well currently has real chemistry
  both before and after a real precipitation event.
- **`ingest_fault_traces.R` built and wired into `run_pipeline.R`**
  (`RUN_INGEST$fault_traces`, mirrors `register_facility_areas.R`'s
  `sf::st_read()` + reproject-to-EPSG:4326 pattern, for LINESTRING
  geometry instead of polygons) -- this is the receiving end of the
  "ArcGIS out, ArcGIS back in" loop scoped in README's Leapfrog
  section; currently a safe no-op (confirmed by running it against the
  real database) since no fault shapefile has been digitized yet.
  Ready the moment the user saves a digitized fault-trace shapefile
  under `data/raw/arcgis/faults/` (Collar & Huntley 1990 Figure 1
  remains the best candidate source, per Session 30/31's notes).
- **Statistical summary table added to the notebook**, consolidating
  every test run this session (STMGID BE x2 methods, 4 logger
  temp-pressure correlations, 2 earthquake cross-checks, 1
  precipitation-response comparison) with n, r/BE, and p-value for
  each -- all reproducible directly from the notebook's own live code
  chunks against `geochem_operational.sqlite`, none hand-transcribed.
- **Full notebook rendered successfully end-to-end** (`quarto render`,
  confirmed clean, all new chunks including the on-demand PDF-page
  rendering and the completion-interval plot execute without error)
  against the real operational database. QC re-run clean (0 PHREEQC
  failures, 0 logger outliers, 1 logger without observations -- A011,
  correctly "standby" status).
- **Not done this session**: real fault traces still not digitized
  (blocked on the user's own ArcGIS work, per their stated intent to
  source lineaments from literature figure overlays next); no
  `Facies_Clusters` persistence table (flagged in Session 31, still
  not built); `data/derived/qc/` remains untracked (regenerable QC
  output, consistent with the "derived is disposable" convention).
  This session's file changes ARE committed and pushed to git (see
  commit history) -- including several previously-uncommitted files
  from Session 30/31 (`cluster_hydrochemical_facies.R`,
  `facies_depth_map.R`, `ingest_mariner_janik_1995.R`,
  `qc_temperature_vs_air.R`, `barometric_efficiency.R`,
  `ingest_barometric_pressure.R`) discovered untracked while preparing
  this commit despite earlier session notes claiming they'd been
  pushed -- swept in now rather than left stranded again.

## Session 33 (2026-09-25, continued): Facies_Clusters persistence, BE-based aquifer classification, real deviation survey/lithology, Leapfrog extension, historic figures

Implemented via an approved Plan-mode plan
(`.posit/assistant/plans/2026-09-26-2002-plan.md`). Covers a persisted
facies-clustering table + GeoPackage layer, a barometric-efficiency-
derived aquifer-type label per well, the project's first real (not
assumed-vertical) well deviation survey, a Leapfrog export extension,
two more historic comparison figures, and PHREEQC/statistics/
potentiometric-surface write-ups -- all landing in
`notebooks/07_historical_context_sorey1992.qmd`.

- **`Facies_Cluster_Runs`/`Facies_Cluster_Assignments`** (new schema,
  `database/schema/13_facies_clusters_schema.R`) persist
  `run_facies_clustering()`'s result for the first time (previously
  console-only) -- one row per run with method/k/silhouette/mclust-
  agreement metadata, one row per clustered sample per run. New
  `scripts/analysis/register_facies_clusters.R`. New
  `vw_facies_clusters_gis` view + `facies_clusters` GeoPackage layer
  (132 real points, latest run only) so cluster assignments can be
  overlaid against digitized fault traces in ArcGIS. Wired into
  `run_pipeline.R` as `RUN_ANALYSIS$facies_clusters` (opt-in). Real
  run persisted: k=4, mclust agreement 70.1%, 157 samples.
- **Aquifer type classification from real barometric efficiency**
  (`Wells.aquifer_type`/`aquifer_type_basis`,
  `database/schema/14_aquifer_classification_schema.R`,
  `classify_aquifer_type()` in `barometric_efficiency.R`). Thresholds
  grounded in this exact site's own historical BE range (White 1968:
  0.2-1.18 for confined vents at Steamboat), not an arbitrary generic
  cutoff -- BE >= 0.2 (diff-method, p<0.05) -> "confined"; <0.1 ->
  "unconfined"; 0.1-0.2 -> "semi-confined_leaky"; not significant ->
  "unknown" (never guessed). Applied project-wide (every well with
  real BE evidence, not just the 2 Steamboat-field wells): **7 wells
  classified "confined"**, including both real Steamboat-field wells
  (STMGID MW10, MW3). Wired into `run_pipeline.R` as
  `RUN_ANALYSIS$aquifer_classification` (opt-in).
- **First real (non-assumed-vertical) well deviation survey**: a
  project-wide keyword search of all 65 `Well_Log_Documents` OCR
  texts (`DEVIATION`/`AZIMUTH`/`INCLINATION`/`DIRECTIONAL`/`DOGLEG`)
  confirmed, again, zero real hits -- NDWR public driller's reports
  genuinely never carry directional data for this field. Real data
  instead came from literature: the user added (then, after
  confirming the pipeline had already handled it correctly, deleted)
  a `docs/literature/well_logs/` folder -- 12 of 14 files turned out
  to be exact-duplicate NDWR PDFs already ingested; the other 2 were
  not well logs at all. One (`1033641.pdf`) was an exact duplicate of
  an already-known literature PDF. The other, **`1034459.pdf`**
  (Akerley et al. 2021, GRC Transactions Vol. 45, "Drilling Challenge
  and Pumping Innovations for the Steamboat Hills Enhancement"), was
  genuinely new and turned out to describe a real directional well --
  **83C-6ST1** (well_id 98, total depth 3000 ft, an exact match to
  this project's on-record depth): vertical to a ~1600 ft kick-off
  point, then built toward the NE at up to 4.75°/100ft, intersecting a
  target fracture at 2687 ft MD before reaching 3000 ft TD. New
  `Well_Deviation_Surveys` table
  (`database/schema/15_well_deviation_surveys_schema.R`, self-seeding
  4 real rows for 83C-6ST1 on schema load) -- 2 rows are real, precise
  `surveyed_station`s (vertical 0-1600 ft); 2 are `narrative_derived`
  with `azimuth_deg`/`inclination_deg` deliberately left `NULL`
  (the paper gives the target fracture's own orientation and a build
  *rate*, not the wellbore's own station-by-station survey -- computing
  a specific final inclination would fabricate precision the source
  doesn't support). Real lithology for the same well also added to
  `Well_Lithology`: Gardnerville formation grading into schist/
  conglomerate/quartzite (whole-hole generalization, flagged as such)
  plus a precisely-bounded 1960-2031 ft swelling-clay interval that
  caused real drilling problems -- the file the citation came from was
  deleted by the user after the excerpt needed was already captured in
  conversation; only what was already read could be transcribed
  (flagged to the user as a real limitation, not silently worked
  around). **`docs/literature/well_logs/` folder deleted by the user**
  after this was extracted -- confirmed nothing else of value was lost
  (the 12 well-log duplicates were already ingested; `1033641.pdf` is
  still on file at the top level of `docs/literature/`).
- **A second, real lithology find deliberately NOT promoted to a named
  well**: re-reading well-log `61248` (rather than trusting its
  original OCR-heuristic parse) found a genuinely legible lithologic
  table (basaltic andesite 0-72 ft, metamorphosed volcanic rock 72-125
  ft, metamorphosed sedimentary rock 125-3001 ft) with strong
  circumstantial evidence it's well **23-5** (coordinates ~160 m apart,
  an exact 3001 ft total-depth match, owner "Phillips Petroleum Co." --
  a documented historic pre-Ormat operator) -- stored in
  `Well_Lithology` with `well_id = NULL` and a flag for human
  confirmation, per this project's standing rule against guessing an
  identity from circumstantial evidence alone. Promoting it would set
  `well_id = 96`.
- **A related lead checked and self-corrected in the same session**:
  well-log `104216` (owner "N.D.O.T.") initially looked like a
  candidate for the long-unresolved "NDOT" NDEP station, but rendering
  Klein et al. (2007) Figure 1 directly confirmed the real NDOT sits
  ~2.5 km north of this log's coordinate, in the Herz/Curti/Soccer
  Field cluster -- so it's a different, real N.D.O.T.-owned well.
  Both the lead and the correction are recorded in
  `data/raw/ndep/PRR/staged_ndep_location_map.csv`'s notes for the
  `NDOT` row.
- **`scripts/leapfrog/export_leapfrog.R` extended**: `survey.csv` now
  checks `Well_Deviation_Surveys` first per well, falling back to the
  assumed-vertical two-point trace only when no real survey exists
  (109 of 110 collar-ready wells still fall back; 83C-6ST1 is the one
  real exception). New `lithology.csv` output includes only
  `well_id`-confirmed `Well_Lithology` rows (candidate/pending rows
  like log 61248's correctly excluded). Verified end-to-end against
  the real database: 110 collar-ready, 95 incomplete, 222 survey rows,
  2 real lithology intervals, 74 completion intervals.
- **Two more historic comparison figures** rendered on demand into
  `output/figures/literature_reference/` (disposable/regenerable, like
  the Sorey Figures 39-40 from the prior session): **Klein et al.
  (2007) Figure 1** (labeled production/injection/monitor-well map
  with the sinter-deposit extent -- independently confirms several
  already-resolved names: NDOT, STMGID 3/4, Zolezzi, Peigh, Mackay,
  Stuart, Johnson/Woods, ST-1/2/4/5) and **White (1968) Plate 1**
  (generalized geologic map -- sinter/alluvium/basaltic-andesite/
  granitic-metamorphic units, mapped faults, GS-1 through GS-8 drill
  holes) -- both embedded directly in `notebooks/07_historical_context_sorey1992.qmd`.
- **New "known issue" tracking, not fixed**: the user noticed some
  GeoPackage well coordinates don't exactly match satellite imagery.
  No automated fix attempted (pixel-level satellite matching is out of
  scope) -- new `data/derived/well_coordinate_review.csv` scaffold +
  a README.md note under "GIS Export and Spatial Integration" for
  logging confirmed mismatches by hand as they're found.
- **New notebook sections, all rendered and verified**: PHREEQC
  next-steps table (5 real directions, each with what real data is
  still missing to run it), a potentiometric-surface-mapping
  feasibility + software recommendation (checked real coverage
  directly: only 2-3 wells inside the field itself have usable water
  level, vs. 21 in the wider-but-different South Truckee Meadows
  basin; recommended ArcGIS Pro Geostatistical Analyst/EBK as primary,
  with an R `gstat` cross-check and QGIS as a free alternative; noted
  Leapfrog would inform *which wells get kriged together*, not the 2D
  interpolation itself), and a master statistics-summary table
  consolidating every real test run anywhere in the notebook.
- **Full notebook rendered successfully end-to-end** (`quarto render`,
  confirmed clean) against the real operational database, including
  all new chunks (facies persistence, aquifer classification,
  deviation survey, lithology, both new historic figures,
  potentiometric coverage query). `scripts/pipeline_report.Rmd`
  extended with the 4 new tables and test-rendered cleanly.
  `qc_data_integrity_checks.R` re-run clean (0 PHREEQC failures, 0
  logger outliers). GeoPackage re-exported cleanly (`facies_clusters`
  layer confirmed, 132 rows).
- **Not done this session**: real fault traces still not digitized
  (unchanged, blocked on the user's ArcGIS work); the deeper
  production/injection/monitor wells' water levels are still not on
  file (Session 4's NDEP request remains the concrete blocker for any
  real potentiometric surface); no gas-phase-vs-pressure PHREEQC run
  attempted (needs a real dissolved-gas sample first, per the
  next-steps table). This session's file changes are committed and
  pushed to git (see commit history).

## Session 34 (2026-09-25, continued): well-log 23-5 promotion, statistical
synthesis notebook, documentation/console-UX polish, notebooks consolidated
into one PDF

Large multi-part follow-up covering a real database promotion, a new
cross-cutting statistics notebook, a documentation sweep across
previously-undocumented script folders, console UX (a printed flag
reference table + a README console-command cheat sheet), and stitching
all 8 living-reference notebooks + the annotated bibliography into one
combined PDF -- the last of which surfaced and fixed several real,
previously-latent structural bugs.

- **Well-log 61248 promoted to well 23-5**, per explicit user
  instruction (the circumstantial-evidence match flagged for review
  since Session 33: coordinate ~160 m match, exact 3001 ft
  total-depth match, owner 'Phillips Petroleum Co.' -- a documented
  historic pre-Ormat operator). Added to
  `data/raw/ndwr/well_log_document_map.csv`, ran
  `promote_well_log_documents(con)` (fills `Wells` fields only when
  currently `NULL`), then manually set the 3 `Well_Lithology` rows
  sourced from this document to `well_id=96`. **Real merge bug found
  and fixed while doing this**: `promote_well_log_documents()` only
  fills `Well_Log_Documents.well_id` when it is currently `NULL` --
  but this document already had a NON-NULL `well_id` (182, a
  provisional 'Unidentified Well (NDWR Log 61248)' row created by an
  earlier session's `register_provisional_well_logs()`), so the
  promotion silently kept pointing at the wrong (provisional) well
  instead of the newly-confirmed 23-5. Fixed by directly merging the
  now-redundant provisional well_id 182 into canonical well_id 96
  (repointed its one `Well_Work_Events` row, updated
  `Well_Log_Documents.well_id`/`match_method`, deleted the empty
  provisional `Wells` row) -- verified clean on a scratch copy first,
  then applied identically to the real, backed-up
  `geochem_operational.sqlite` (backup:
  `geochem_operational_pre_23-5_promotion_<timestamp>.sqlite`). QC
  re-ran clean afterward. This is a real, generalizable gap worth
  remembering: any future well-log promotion needs to check for and
  merge a pre-existing provisional well_id, not assume `well_id` is
  `NULL` just because a document was never manually promoted before.
- **New action-items document**: `docs/action_items_for_user.md` --
  NDEP data requests (what/why/blocking-what), the fault-digitization
  reminder (Collar & Huntley 1990 Figure 1, save target
  `data/raw/arcgis/faults/`), unresolved well-identity confirmations
  pending user judgment, the water-level-data gap stated plainly, and
  confirmation that git status was clean and `docs/literature/` stays
  permanently gitignored per this session's explicit instruction (not
  just 'still open' as several earlier session notes had implied).
- **New notebook**: `notebooks/08_statistical_synthesis.qmd` --
  equations paired with the exact production code that implements
  each (charge balance, SI, mixing fraction, Cl mass-balance
  discharge, Na/K geothermometers, D'Amore-Panichi gas
  geothermometer, barometric efficiency, the boron-exclusion guard);
  real PHREEQC SI/charge-balance-error distribution analysis (sentinel
  `-999.999`/`+/-100` values identified and excluded, Shapiro-Wilk
  testing, `fitdistrplus` AIC model comparison against logistic/
  Cauchy alternatives, bootstrap 95% CIs on the small n=7-8 real
  thermal-sample means); new cross-cutting methods not used elsewhere
  in the project -- Kruskal-Wallis + pairwise Wilcoxon on Cl by site
  type, a significance-tested Pearson correlation matrix
  (`Hmisc::rcorr`) on major ions, a PCA biplot colored by the
  persisted facies clusters, a population-level (not
  facies-restricted) `lme4::lmer` mixed-effects Cl-vs-year trend
  across all 157 clustered samples (complementing, not replacing,
  `07`'s facies-restricted `glmmTMB` model), and an exploratory
  `gstat` semivariogram on all real geolocated Cl samples (explicitly
  caveated as all-time-pooled, not synoptic, so not yet a kriging-
  ready result). New packages installed: `fitdistrplus`, `Hmisc`,
  `gstat` (`boot`, `lme4`, `corrplot` were already present). Rendered
  successfully end-to-end against the real operational database.
- **Documentation sweep**: new `scripts/README.md` (top-level folder
  index) plus new per-folder READMEs for every previously-
  undocumented `scripts/` subfolder (`analysis/`, `phreeqc/`,
  `documentation/`, `templates/`, `leapfrog/`) and a new
  `database/schema/README.md` (one row per numbered schema file,
  01-15, plus the two `*_map.R` files). **Found and fixed real
  documentation staleness**: `scripts/ingest/README.Rmd`/`.md` and
  `scripts/qc/README.md` still only documented 3-4 scripts each from
  an early project phase, missing essentially all ~24 sources/checks
  added across Sessions 3-33 -- both substantially rewritten with a
  full per-script table (reads/writes/notes), re-knit via
  `rmarkdown::render(..., output_format='github_document')` for the
  `.Rmd`-backed one.
- **Console UX**: `run_pipeline.R` gained `print_pipeline_help()`,
  called automatically right after `RUN_INGEST`/`RUN_ANALYSIS` are
  finalized -- prints every flag's name, current value, and a
  one-line description, so a user can `source('scripts/run_pipeline.R')`
  and immediately see what a run will/won't do without opening the
  script. Verified the existing PIPELINE SUMMARY table already covers
  every newer stage (facies clusters, aquifer classification,
  earthquakes, fault traces, Leapfrog export) since they all go
  through the shared `run_step()`/`.log_stage()` wrapper -- no gap
  found there. README.md gained a new 'Quick Console Commands for
  Common Tasks' section with copy-pasteable snippets for every
  routine workflow (full/chemistry-only/skip-ingestion profiles,
  PHREEQC-only, real mixing/inverse/gas-phase config runs, GeoPackage-
  only export, Leapfrog-only export, single/all-notebook rendering,
  website-only rebuild, QC-only).
- **Notebooks consolidated into one PDF**: new
  `notebooks/00_full_report.qmd`, transcluding `01`-`08` plus the
  annotated bibliography via `{{< include >}}`, front matter linking
  the GitHub repo and live website, and a Key Figures appendix.
  Renders to a real 225-page, ~13 MB PDF
  (`output/reports/notebooks/00_full_report.pdf`) via TinyTeX/
  LuaLaTeX (confirmed already installed in this environment). Getting
  there required real debugging, not just assembly, and surfaced
  several genuine, previously-latent bugs in the individual notebooks
  themselves (all fixed at the source, and re-verified standalone
  after fixing):
  1. **Duplicate knitr chunk labels across files** (`setup`/`cleanup`/
     `load`/`connect`, each independently reused by 2-7 of the 8
     notebooks) -- knitr requires document-wide-unique labels once
     `{{< include >}}` flattens everything into one document; fixed
     by renaming the ~11 colliding labels to be file-suffixed
     (`setup-01`, `connect-02`, etc.) directly in
     `01`/`02`/`03`/`05`/`06`/`07`/`08`. `options(knitr.duplicate.label
     = 'allow')` does NOT help here (that only applies to
     `knit_child()`-based inclusion, not raw-text `{{< include >}}`,
     which knitr sees as genuinely one file at parse time, before any
     chunk executes).
  2. **Root-directory pinning compounds across chapters.**
     `01`/`02`/`03` each unconditionally computed
     `root.dir = normalizePath(file.path(getwd(), '..'))` in their own
     setup chunk -- correct in isolation (cwd starts at `notebooks/`),
     but since `opts_knit\$set(root.dir=...)` persists globally across
     ALL subsequent chunks in a merged document, chapter 2's setup ran
     with cwd already pinned to the project root by chapter 1, so its
     own `'..'` climbed one level too far (landing one directory
     above the real project root) -- broke every relative `db_path` in
     chapters 2 onward. Fixed by wrapping all three in
     `if (basename(getwd()) == 'notebooks') { ... }`, mirroring the
     guard `06` already had (Session 18). `04`'s two hardcoded
     `'..'`-prefixed paths (for `source()` and `db_path`) had the
     same underlying problem and were rewritten to the
     file.exists()-based fallback pattern `05`/`07` already used.
  3. **`knitr::include_graphics()` mishandles a path when `root.dir`
     is pinned**, even an absolute one -- it recomputes the path
     relative to the ORIGINAL document directory (`notebooks/`) for
     the rendered output, and that recomputation is what actually
     failed ('Cannot find the file(s): ../output/figures/...'), not
     the caller's own `file.exists()` check (which had already passed
     on the correct absolute path). This broke the 4 on-demand
     literature-figure embeds in `07` (Sorey Figs. 39-40, Klein
     2007 Fig. 1, White 1968 Plate 1) only in the combined-document
     context -- each rendered fine standalone, where `root.dir` is
     never pinned to begin with. Fixed by bypassing
     `include_graphics()` entirely for these 4 chunks: emit a raw
     markdown image tag directly via
     `knitr::asis_output(sprintf('![...](%s)', path))` (with
     `#| results: asis` on each chunk) using a path built fresh from
     `normalizePath(getwd())` at execution time -- immune to knitr's
     internal path-rewriting since it never touches
     `include_graphics()`'s special-cased logic.
  4. **Stale `_freeze/` caches masked source fixes** mid-debugging --
     `_freeze/07_historical_context_sorey1992` (dated Sep 12, i.e.
     from that notebook's last STANDALONE render) was silently reused
     for the SAME chunks when transcluded into the new combined
     document, even after editing the source and even after deleting
     `_freeze/00_full_report` specifically -- quarto's freeze cache is
     keyed by the underlying source file's own identity, not just the
     outer including document. Had to `rm -rf _freeze` (all of it, not
     just the master document's own slot) before a source edit would
     actually take effect in a combined-doc render. Worth remembering
     for ANY future edit-then-re-render cycle on a document that
     transcludes other, independently-frozen `.qmd` files.
  5. **Pandoc/quarto metadata merging across transcluded files is
     last-wins**, which silently overwrote this document's own
     `title`/`subtitle`/`author` YAML with whichever chapter's own
     front matter was processed last (first the bibliography's, then
     -- after that file was excluded from the merge, see below --
     notebook `08`'s). `title-block-style: none` did NOT suppress the
     resulting stray auto-title page; a `pandoc-args`/`-M` metadata
     override was ALSO tried and did not take effect (order of
     precedence between YAML-block metadata and `-M` flags did not
     work the way expected). **Two real fixes landed, one workaround
     accepted**: (a) the annotated-bibliography chapter -- the file
     most directly under this project's own control -- is no longer
     transcluded via `{{< include >}}` at all; a chunk now reads it
     with `readLines()`, strips everything up to and including its
     second `---` line (its YAML block), and emits the rest via
     `knitr::asis_output()`, so it can never contribute frontmatter to
     the merge; (b) an explicit, correct title block was added directly
     in this document's own body (a LaTeX `titlepage` environment for
     PDF + a plain `# ...` heading for HTML/other formats) so the
     INTENDED title always appears correctly on what is now page 2;
     (c) the underlying stray page 1 (now carrying notebook `08`'s
     title, since the bibliography no longer contributes) was NOT
     further chased -- a full fix would need the same YAML-stripping
     treatment applied to all 8 transcluded notebooks, which was
     judged not worth the additional multi-file edit risk for a purely
     cosmetic, one-extra-page issue. Documented in
     `00_full_report.qmd`'s own body as a known limitation for future
     editors, including an explicit warning about the next bullet.
  6. **`pdftools::pdf_subset()` corrupted the rendered PDF** when
     tried as a quick way to drop the stray page 1 -- silently reduced
     it from a real 13 MB, 225-page file to a broken 190 KB one full of
     'Unknown compression method in flate stream' errors (a real
     poppler/pdftools incompatibility with this specific lualatex
     output, not a usage mistake). Caught immediately by re-checking
     file size/page text after the 'fix,' reverted by re-rendering from
     source rather than attempting to repair the corrupted file. **Do
     not use `pdf_subset()` on this project's rendered PDF output
     without first confirming it round-trips cleanly on a throwaway
     copy.**
- Standalone rendering of every edited notebook (`01`, `04`, `07`
  spot-checked directly; `02`/`03`/`05`/`06`/`08` share the same fix
  patterns) was re-verified working correctly after all of the above
  -- none of the combined-document fixes broke independent use.
- Cleaned up incidental artifacts from this session's many render
  attempts (`phreeqc.log` at the repo root, an accidental
  `scripts/ingest/README.html` from re-knitting the `.Rmd`) before
  committing.
- **Not done this session**: the DEMO database was not rebuilt with
  the well-log-23-5 promotion; the stray PDF title-page cosmetic issue
  (above) remains unresolved by design (documented, not silently
  worked around further); `data/derived/qc/` remains untracked
  (disposable/regenerable QC output, consistent with existing
  convention).

## Session 35 (2026-09-25/26, continued): real well-log transcriptions, Boyd Domestic Well link, outreach docs, sampling proposal, Sorey (2000) elevated

Follow-up to Session 34, covering real user-transcribed well-log data
for 5 NDWR logs (one with an attached lithology-table image), continued
human-confirmed well mapping from published figures, two new outreach
documents, a calibration-sampling cost-benefit mini-proposal, and
elevating Sorey (2000) to a critical reference.

- **New, broader well-log manual-transcription tooling**:
  `apply_well_log_manual_transcriptions()` (a sibling of Session 34's
  water-level-only override) reads
  `data/raw/ndwr/well_log_manual_transcriptions.csv` (total depth,
  hole/casing diameter, cased-to depth, perforation interval, static
  AND pumping water level, lat/lon corrections, free-text notes for
  first-water depth/max temperature) and
  `well_log_lithology_manual.csv` (mirrors Well_Lithology's own
  schema) -- a human-transcribed value from directly reading a scan
  always overwrites whatever OCR did or didn't produce, logged either
  way. Water_Level_Observations gets a NEW `method='driller_report_pumping'`
  row for pumping-level readings (no schema change needed --
  `method`/`method_type` are free text, no CHECK constraint). Wired
  into `run_pipeline.R` right after the Session 34 override call.
- **Real transcribed data applied to the real database** for logs
  5711 (48 ft, 8"/6" hole/casing, static WL 10 ft, first water 30 ft,
  lithology 0-10 black sandy loam/10-40 fine sand/40-48 coarse sand),
  5731 (300 ft, static WL taken as 26 ft [first water, no separate
  static value given], chief aquifer 120-180 ft, reported temperature
  up to 360 deg F/~182 C, full 8-interval lithology from the user's
  attached 'Log of Formations' image), 8188 (56 ft, perf 32-52 ft,
  static WL 19 ft), 8771 (cased to 90 ft, perf 55-84 ft, static WL
  8 ft, pumping WL 68 ft), and 21796 (300 ft, static AND pumping WL
  both reported as 215 ft -- recorded as-given, flagged not assumed
  to be a slip). 16 Well_Log_Documents field updates, 5
  Water_Level_Observations rows, 11 Well_Lithology intervals; verified
  on a scratch copy first, then applied to the real, backed-up
  `geochem_operational.sqlite` (backup:
  `geochem_operational_pre_well_log_transcriptions_<timestamp>.sqlite`).
  21796's water-level rows were skipped (garbled OCR completion date,
  same `.safe_completion_date()` guard as always) -- the raw values are
  still recorded on `Well_Log_Documents`/notes.
- **Real identity resolved, and a genuine mistake caught mid-session**:
  log 8188 is `Boyd Domestic Well`. Initially misidentified this as a
  `Wells.well_id=151` "merge" case (mirroring the 61248->23-5 pattern
  from Session 34) based on a garbled recollection of an earlier bash
  query's two-query output -- re-checking directly found `Wells.well_id=151`
  is actually an unrelated `Unidentified Well (NDWR Log 138974)`, and
  "Boyd Domestic Well" is really `Locations.location_id=151` (already
  sourced from this exact log per Session 4/5's own notes -- coordinate
  39.38325/-119.73992 vs. this document's 39.38325/-119.74, and owner
  cross-reference "BOYD, VERNON D"). Fixed correctly by *linking* (not
  merging) -- `Wells.well_id=186` (the provisional well created from
  log 8188's OCR/crossref data) got `location_id=151` and
  `well_name='Boyd Domestic Well'` via a plain `UPDATE`, confirmed no
  other well already claimed that `location_id`. A real reminder that
  `Wells` and `Locations` are different ID spaces and a coincidentally-
  matching integer from an earlier query needs re-verifying before
  acting on it, not just recalling from context.
- **8188/8771's coordinates needed no correction** -- the user's own
  independent re-derivation of "-119.74" for both (after doubting an
  implausible-looking value on the original 1960s scan) matches what
  was already on file from the NDWR cross-reference for each.
- **Continued human-confirmed well mapping from Klein (2007)/White
  (1968)'s already-rendered figures** (read directly via the image
  tool, not from memory): both are schematic maps with a scale bar and
  north arrow but no coordinate grid, so **no new coordinates were
  written** -- reading a position off a flat scan without a real
  georeferencing tool would be a visual guess, against this project's
  standing rule. Real outcomes anyway: a genuinely new historic name
  spotted on White (1968) Plate 1 ("Steamboat Resort," adjacent to
  "Steamboat wells"/"Steamboat Cold Spring" -- distinct from the
  user's own SBW_0001/0002 sample series, which the user confirmed IS
  what "resort well" meant for the sampling-proposal work below);
  visual confirmation (not new resolution) that PTR#1, Trans Sierra
  #3/#4, Johnson/Woods, Flame, Mackay Geoth/Geoth B/Dom, Stuart Dom,
  Peigh Pool New/Peigh Pool/Peigh Dom, STMGID 3/4, ST-1/2/4/5, and
  several named springs are all real, clearly labeled, and spatially
  clustered near the already-resolved Herz/Curti/Soccer Field/NDOT
  group. Documented in `notebooks/07` with the concrete recommended
  next step: georeference these two scans directly in ArcGIS using
  already-known-coordinate wells as control points (the same "ArcGIS
  out, ArcGIS back in" workflow already scoped for fault digitizing).
- **New outreach documents**: `docs/outreach/ndep_data_request.qmd`
  and `ormat_data_request.qmd` (+ rendered PDFs) -- real, ready-to-send
  letters reusing content already assembled in
  `docs/action_items_for_user.md` and Session 4's drafted-email notes.
  NDEP's asks are chemistry/water-level/location-focused (the standing
  monitoring-network requests); Ormat's are well-identity/location-
  focused (the still-unmatched Dhakal-network wells, their own
  production/injection/monitor well water levels, and fissure-site
  access) -- deliberately different content per party, not a shared
  template.
- **New `manuscript/06_calibration_sampling_proposal.qmd`** -- a
  decision-facing mini-proposal, deliberately separate from
  `notebooks/09`'s raw statistics per explicit user request: a reasoned
  (not power-analysis-computed, since no real Cl-EC paired data exists
  yet to compute one against) n=15-20 minimum / n=30-40
  seasonally-defensible calibration-sample-count target; real
  discussion of pairing Cl with major ions (mixing-model cross-check,
  already used in `notebooks/06`) and isotopes (the only way to
  distinguish evaporation from conservative mixing); cost/benefit of
  adding the active fissure (Ormat-access-gated) and SBW_0001/0002 (the
  "resort" wells, already known/sampled, low incremental cost) as
  sites; a tiered 20/40/60+ total-analyses-per-year table with an
  explicit Tier-2 (~40) recommendation as the realistic one-person-
  thesis target.
- **Sorey (2000) elevated to a critical reference**, not just a
  bibliography entry: a `callout-important` added directly above its
  `docs/literature/annotated_bibliography.qmd` entry, and a new,
  substantive discussion paragraph added to
  `notebooks/07_historical_context_sorey1992.qmd`'s discharge-through-
  time section framing its real 2000 finding (spring flow had not
  resumed even after the groundwater-decline driver partly blamed for
  its cessation had itself reversed) as the direct historical baseline
  for asking whether the 2025 eruption is a genuine reawakening of the
  *same* system or a mechanistically different event -- tied explicitly
  to this project's own poster conclusion (conduit reactivation, not a
  new source).
- **Verified**: `ingest_well_logs.R`/`run_pipeline.R` still parse and
  have no CRLF corruption; `notebooks/06`/`07` and
  `manuscript/06_calibration_sampling_proposal.qmd` all re-render
  cleanly standalone after these edits; QC re-run clean on the real
  database (0 new PHREEQC failures introduced by this session's
  changes).
- **Committed and pushed** to `origin/main` (commit `22b8ff5`) --
  includes this session's work plus Session 34's still-uncommitted
  `ROADMAP.md`/`manuscript/` skeleton/`notebooks/09`/well-log-override
  tooling, all in one batch. The three new well-log CSVs under
  `data/raw/ndwr/` needed the usual `git add -f` treatment (gitignored
  directory).
- **Not done this session**: no new coordinates were added for any of
  the still-unresolved named wells (PTR#1, Trans Sierra #3/#4, etc.) --
  genuinely blocked on a real georeferencing step, not attempted as a
  guess; the DEMO database was not rebuilt with any of this session's
  changes; `manuscript/01`/`04`/`05` remain stubs/partial drafts as
  explicitly scoped in Session 34.

## Session 36 (2026-09-27): DEMO database finally rebuilt end-to-end; five real pipeline-crashing bugs found and fixed; k-means facies cross-check; website notebooks/qc_summary fixes; proximity audit

Closed out the "DEMO database has never actually been rebuilt" gap
flagged across dozens of prior sessions, plus four other independent
follow-ups from the same request. Full plan at
`.posit/assistant/plans/2026-09-27-2040-plan.md`.

- **DEMO database (`geochem_demo.sqlite`) rebuilt completely for the
  first time**, exercising every schema addition (well-network,
  PHREEQC, facies-clustering, NDOM/Skalbeck, earthquakes, fault
  traces, aquifer classification, Leapfrog export) via profile-1
  `RUN_INGEST` + `RUN_ANALYSIS` flags. **Five real, previously-latent
  bugs were found and fixed** -- this is almost certainly why the
  DEMO rebuild had silently never completed before, not just time
  pressure:
  1. `database/schema/15_well_deviation_surveys_schema.R`'s hardcoded
     `well_id=98` seed INSERT crashed outright (`FOREIGN KEY
     constraint failed`) the moment `Wells` is genuinely empty (a
     freshly-reset/never-built DEMO database) -- fixed to check
     well-existence first and skip gracefully with a message.
  2. `scripts/ingest/helpers/align_timeseries.R`'s rolling join
     crashed (`stopifnot(inherits(..., "POSIXct"))`) on a zero-row
     result (e.g. a station with no overlapping USGS coverage --
     common on DEMO's smaller real dataset) -- fixed to return a
     well-typed empty result instead.
  3. `scripts/analysis/calc_gradients.R`'s `st_as_sf()` crashed
     ("missing values in coordinates not allowed") the moment any
     `vw_hydraulic_head_clean` row lacks a coordinate (a provisional
     Wells row from the well-log/NDOM paths) -- fixed to drop those
     rows first, with a message.
  4. Three bare dplyr generics (`lag()` in `qc_conductivity_checks.R`,
     `first()` x2 in `extract_ndep_samples.R`, `count()` in
     `ingest_field.R`) broke under a `conflicted`-package session
     (loaded transitively by `tidymodels`, which this project's own
     sampling-frequency workstream uses) -- fixed by qualifying all
     four `dplyr::`. Worth remembering: this class of bug is
     session-dependent (only bites when `conflicted` happens to be
     loaded), so it can look intermittent.
  5. `run_pipeline.R`'s `.interp_zero_crossing()` helper (geothermometer
     website export) crashed (`seq_len(-1)`) on a single-row
     `PHREEQC_Temp_Sweep` group -- fixed with a `length(temps) < 2`
     guard.
  A sixth failure (`SKALBECK (2001) HYDROGEOLOGIC DISSERTATION:
  cannot open the connection`, and the resulting `LEAPFROG WELL
  EXPORT: no such column: surface_elevation_m` knock-on) turned out
  to be a **transient** issue (network/file-lock blip during a
  heavy-ingestion moment) -- confirmed by manually re-running
  `fetch_skalbeck2001_point_elevations(con)` and the Leapfrog export
  functions directly against the live DEMO connection, both succeeded
  immediately on retry with no code change needed.
  Final verified counts (DEMO): 264 Wells, 64 Well_Log_Documents, 911
  PHREEQC_Solutions/8289 PHREEQC_Results, 157 Facies_Cluster_Assignments
  (k=4, kmeans-vs-hc agreement 98.1%), 49 NDOM_Well_Records, 241
  Geophysical_Depth_Model_Points (all with real USGS-3DEP elevation),
  17-layer GeoPackage export clean, full Leapfrog CSV set. Total
  runtime ~19 min (dominated by ~14 min of well-log OCR, matching the
  historical estimate). Not committed (gitignored `.sqlite`).
- **k-means added as a third, independent facies-clustering
  cross-check**, alongside the existing hierarchical (Ward)/mclust
  pair -- `scripts/analysis/cluster_hydrochemical_facies.R` (same
  scaled/log-transformed matrix, same silhouette-selected k, `nstart
  = 25`), `register_facies_clusters.R` and
  `database/schema/13_facies_clusters_schema.R` (additive migration:
  `Facies_Cluster_Runs.kmeans_agreement_pct_hc`/
  `_mclust`, `Facies_Cluster_Assignments.facies_cluster_kmeans`),
  `build_facies_diagnostic_plots.R`'s `plot_facies_agreement_heatmap()`
  (now a faceted 3-way pairwise comparison when k-means data is
  present, falls back to the original 2-way plot otherwise). Real
  result against the operational database: hierarchical-vs-mclust
  70.1%, hierarchical-vs-kmeans 98.1%, mclust-vs-kmeans 77.7% (k=4,
  n=157) -- k-means and Ward hierarchical agree closely, both diverge
  from mclust's Gaussian-mixture assumption similarly. Registered as
  a new real run (`run_id=33` on the operational DB) with notes.
- **`docs/notebooks/*.html` broken-link gap fixed**: website pages
  (`project.Rmd`, `references.Rmd`, `results.Rmd`) have linked to
  `notebooks/<name>.html` since they were added, but nothing ever
  copied the real rendered notebook HTML
  (`output/reports/notebooks/`, gitignored) into `docs/notebooks/` --
  confirmed via a real, protected `build_website()` run that these
  links were 404ing. New `copy_notebook_html_to_docs()` in
  `run_pipeline.R`, called from inside `build_website()` right after
  the existing `docs/literature/` restore, every time (not just once)
  -- same root cause class (`render_site()` deletes anything under
  `docs/` with no counterpart in `website/`'s own input tree).
  `docs/notebooks/` committed to git for the first time (11 HTML + 2
  PDF files).
- **`docs/data/qc_summary.csv`'s render_site()-survival gap fixed**
  (flagged since Session 12, never closed): `qc_data_integrity_checks.R`
  now writes to a stable `data/derived/qc/qc_summary.csv` instead of
  directly into `docs/data/`; `export_website_data_files()` copies it
  into `docs/data/qc_summary.csv` on both of its existing before/after
  `build_website()` call sites, exactly matching every other website
  CSV's protection.
- **New systematic coordinate-proximity audit**:
  `scripts/qc/qc_location_proximity.R` /
  `qc_location_proximity(con, threshold_m = 200)` -- generalizes the
  one-off SBRR/SB5/SB6/STBT02Steamboat-2a discovery (which produced
  the `Location_Aliases` table) into a standing report. Scans
  `Locations` pairwise (covers every Conductivity_Loggers/
  Temperature_Loggers point too, since neither table has its own
  coordinate -- both resolve only via `location_id`) plus a separate
  `Wells`-vs-`Locations` pass (`Wells` has its own independent
  coordinate). Excludes pairs already resolved in `Location_Aliases`.
  Wired into `run_pipeline.R` unconditionally, right after
  `register_location_aliases(con)`. Writes
  `data/derived/location_proximity_candidates.csv`, never
  auto-matches. **Real result this session (against the operational
  database, 200 m threshold)**: 892 candidate pairs, but essentially
  all of them trace to three already-understood, deliberate,
  non-confusion patterns, not new SBRR-style duplicates: (1) ~41
  exact-0m pairs are historical-chemistry-ingestion `Locations` rows
  (`SOREY1992_*`/`MJ1995_*`/`KLEIN_*`/Skalbeck-sourced, no
  `external_station_code`) deliberately coordinate-copied from an
  existing `Wells` row to attach old chemistry to a location record
  -- by design, documented in each row's own `notes`; (2) real,
  intentionally-paired NDWR shallow/deep monitoring wells 1-3 m apart
  (e.g. "4th Street Deep MW"/"4th Street Shallow MW") -- a real
  hydrogeological pattern, not a data error; (3) closely-spaced
  `SBO_000xx` field-observation/photo points (sub-meter to a few
  meters apart) -- legitimately dense, not duplicates. **No new
  alias rows were added** -- nothing found rose to the SBRR level of
  "two independently-sourced records for the literal same real-world
  monitoring point," so nothing was proposed to the user for
  confirmation this round. Re-runnable any time real new data sources
  are added.
- **Real, unrelated data-loss incident caused and fully recovered
  this session**: while testing the notebook/qc_summary fixes, a
  bare `rmarkdown::render_site("website")` call (made before the
  `build_website()` wrapper's protections were re-verified in this
  session) deleted **47 tracked `docs/` files** it has no protection
  for (`docs/site_libs/` -- leaflet/plotly/crosstalk JS bundles,
  several `docs/figures/*.png`, `docs/outreach/*.pdf/.qmd`,
  `docs/action_items_for_user.md`, several `*_files/figure-html/*.png`)
  -- the same root-cause class as the Session 13 literature incident,
  just hitting files that were never given the same backup/restore
  treatment (only `docs/literature/`, and now `docs/data/`/
  `docs/notebooks/`/`docs/figures/data_availability_timeline.png`,
  are protected). **Fully recovered via `git checkout --` against
  each file's last-committed version** (all were tracked, unlike the
  gitignored `docs/literature/` in the 2013 incident) -- confirmed
  zero content loss. **Standing lesson reinforced**: never call
  `rmarkdown::render_site()` directly on this project outside the
  `build_website()` wrapper, even for quick testing -- it has no
  protection of its own, and more of `docs/` is vulnerable than just
  literature/data/notebooks/figures.
- Not done this session: `docs/site_libs/`, `docs/figures/*.png`
  (beyond `data_availability_timeline.png`), `docs/outreach/`, and
  `docs/action_items_for_user.md` remain **unprotected** against a
  future bare `render_site()` call -- worth generalizing
  `build_website()`'s backup/restore pattern to the whole `docs/`
  tree (backup everything under `docs/` before `render_site()`,
  restore anything render_site() didn't itself regenerate) rather
  than enumerating protected subpaths one at a time, next time this
  bites someone. Committed and pushed to `origin/main` (commit
  `f86bb1e`).

## Session 36 continued (2026-09-27): generalized docs/ backup/restore; real sample_flow/temp_flow join-correctness bug found and fixed

Direct follow-up to the two items flagged at the end of the previous
turn (generalize `build_website()`'s protection to all of `docs/`;
investigate the still-0-row `sample_flow`/`sample_flux` joins). Both
turned into real, substantive fixes, not just investigation.

- **`build_website()`'s docs/ protection generalized.** Previously
  only `docs/literature/` had a dedicated backup/restore around
  `rmarkdown::render_site()`'s cleanup. Added a second, generic
  backup covering everything under `docs/` EXCEPT `docs/literature/`
  (excluded only to avoid a redundant ~500 MB copy every call, since
  literature already has its own protection) -- backs up before
  `render_site()`, then after, restores any file that is missing but
  does NOT overwrite anything `render_site()` correctly regenerated
  fresh (a "fill the gaps" merge, not a rollback). **Verified with a
  real, live `render_site()` call** (not a synthetic test): confirmed
  it reproduced the exact same deletion pattern as the earlier
  incident (`docs/site_libs/`, several `docs/figures/*.png`,
  `docs/outreach/`, `docs/action_items_for_user.md`, several
  `*_files/figure-html/*.png`), and this time the new restore step
  caught it automatically -- `"[WEBSITE] Restored 45 file(s) under
  docs/ that render_site() removed but did not regenerate"` -- with
  zero manual `git checkout` intervention needed. Before/after file
  listing diff confirmed 0 missing files (273 before, 273 after).
- **Real, previously-undetected join-correctness bug found and fixed
  in `scripts/ingest/helpers/align_timeseries.R`'s grouped branch**
  (used by both `build_temp_flow()` and `build_sample_flow()`).
  Confirmed via a minimal reproducible example that data.table's
  rolling-join convention overwrites the "on" column named on the
  x-side (here, `right_dt`'s `right_time`) with the i-side's matched
  KEY VALUE (`left_dt`'s `left_time`) in the join output --
  `right_dt`'s real matched timestamp is not retained anywhere else
  in the result. The grouped branch only ever preserved `left_time`
  (via a `join_time` side-channel) before this fix, so `right_time` in
  every aligned row was silently just a copy of `left_time`, making
  `time_diff_min` always exactly 0 and the `max_diff_minutes` filter a
  complete no-op -- confirmed this let real 1974-2024 chemistry
  samples "match" a 2025-2026 USGS discharge reading with an apparent
  0-minute gap, and (for `temp_flow`) meant EVERY temperature-logger
  reading ever matched a USGS discharge point regardless of true time
  distance (0% of rows were ever filtered out, in every prior pipeline
  run, going back to whenever this table was first built). Also traced
  why `sample_flow` looked like a "coverage gap" rather than a bug:
  spatial/station mapping was never the problem (matches ~1200 of
  1515-1517 samples to a real nearest USGS station); the real,
  separate limitation is that USGS live discharge data only covers
  2025-01-01 through 2026-06-06 while most chemistry samples are much
  older (Sorey 1992/Mariner & Janik 1995/Skalbeck 2001/NDEP going back
  to 1974) -- only 73 samples fall inside the gauge's real coverage
  window at all, and 73 is exactly the correct post-fix row count.
  **Fix**: mirrored the already-correct ungrouped branch's pattern --
  preserve BOTH sides' real timestamps in side-channel columns
  (`join_left_time`/`join_right_time`) immune to the join's own
  column-aliasing, then restore both afterward; join `on=` now also
  includes `group_col` itself (previously the "grouped" branch never
  actually joined by group at all, only sorted by it, so a sample
  could silently match a reading from the WRONG station when two
  stations' timestamps happened to tie -- confirmed this duplicate-
  station-tie pattern directly before the fix, e.g. sample 826
  matching both `USGS-10349300` and `USGS-10349849` at an identical
  timestamp).
- **Applied and verified against both databases**: DEMO
  (`geochem_demo.sqlite`) -- `temp_flow` 193656 -> 103693 rows (real
  time filtering now removes ~46%, not 0%), `sample_flow` 826 -> 73
  rows, `sample_flux` 0 -> 54 rows. Operational
  (`geochem_operational.sqlite`, backed up first to
  `database/archive/geochem_operational_pre_align_timeseries_fix_<timestamp>.sqlite`)
  -- same corrected counts (73 `sample_flow` / 54 `sample_flux` /
  103693 `temp_flow`). GeoPackage re-exported cleanly for both (16
  layers each, `sample_flow`/`temp_flow` layers now reflect the real,
  time-correct join). QC re-run clean on the operational database
  afterward.
- **Not done this session**: `build_temp_gradient_links.R` already
  explicitly passes `group_col = NULL` (the correct, ungrouped branch)
  and was unaffected -- not re-verified beyond a code-read confirming
  this, since its own filtering behavior (204622 -> 2160 rows,
  observed in the DEMO rebuild) was already consistent with real
  filtering happening correctly. The DEMO database's `temp_flow`
  GeoPackage layer was not separately re-exported after this fix
  (the DEMO GeoPackage was already re-exported once earlier this
  session for the Skalbeck/Leapfrog fix, before this join fix existed)
  -- worth doing on the next full DEMO rebuild. This session's file
  changes (`scripts/run_pipeline.R`,
  `scripts/ingest/helpers/align_timeseries.R`, `AGENTS.md`, plus the
  regenerated `docs/*.html`/`docs/site_libs/*`/`docs/data/qc_summary.csv`/
  `data/derived/qc/qc_summary.csv` from the live build_website() test)
  are not yet committed/pushed to git.

## Session 36 continued (2026-09-27, part 3): DEMO GeoPackage re-export, spot-check, and other-vulnerable-joins audit

Three quick follow-ups to the align_timeseries.R join fix.

- **DEMO GeoPackage re-exported** after re-running `build_temp_flow()`/
  `build_sample_flow()`/`build_sample_flux()` against
  `geochem_demo.sqlite` with the fixed join -- confirmed identical
  corrected counts to the operational database (`temp_flow` 103693,
  `sample_flow` 54, `sample_flux` matching). 16-layer GeoPackage export
  clean.
- **Spot-checked the 73 real `sample_flow` matches against known
  field-visit dates** -- all `time_diff_min` values now fall in a
  sensible 0-2.5 minute range (matches the USGS 15-minute reporting
  cadence), and the 73 rows cluster into exactly 7 real, independently
  documented field-visit days: 2025-04-17/2025-08-27 (NDEP grab
  samples), 2026-04-04/04-11 (the dense `SBO_000xx` steaming-ground
  survey walk), 2026-04-14 (temperature-logger deployment day), and
  2026-04-29/05-01 (the FIELD sampling campaign). **Precise
  cross-check**: the `SBRR` row (sample 819, 2026-05-01 12:37) gives a
  matched USGS discharge of 0.317 m3/s = exactly 11.2 cfs -- the same
  figure already independently documented in Session 30's real Cl+
  discharge Q_TW=42.1 L/s calculation. This is strong, independent
  confirmation the fix produces trustworthy, physically sensible
  matches, not just a plausible row count.
- **Audited the rest of the codebase for the same data.table
  on-column-aliasing quirk** -- grepped for every `roll =`/`on = .(...)`
  /`on = c(...)` rolling-join pattern project-wide. Only 5 files use
  `data.table` at all (`align_timeseries.R`, `nearest_station.R`,
  `sample_flow.R`, `sample_flux.R`, `temp_flow.R`), and only
  `align_timeseries.R` itself contains a rename-style `on=` join (two
  call sites -- the now-fixed grouped branch and the already-correct
  ungrouped branch). `nearest_station.R` uses a cross-join +
  `which.min()` (no rolling join, not vulnerable). `sample_flux.R`
  uses a plain `merge(by = "sample_id")` equi-join (no column
  renaming, not vulnerable -- it inherits correctness from
  `sample_flow` being fixed upstream). All three real call sites of
  `align_timeseries()` (`build_temp_flow`, `build_sample_flow`,
  `build_temp_gradient_links`) are covered by the one shared-helper
  fix -- **no other vulnerable instance of this bug exists anywhere
  else in the project.**

## Session 37 (2026-09-26): Skalbeck (2001) Table B-2/A-2/Table-3 completion, Leapfrog geologic model, logger uncertainty

Retroactively documenting a block of work that landed between the
prior "Session 35" and "Session 36" entries without its own session
note (commits `4fa34e7` through `f3b79d2`). Covers finishing the
Skalbeck (2001) subsurface dataset and building the first real
Leapfrog-facing geologic model artifacts.

- **Skalbeck (2001) Table B-2 (monthly Cl/B/temperature/water-depth
  monitoring, 1985-1998)** completed well-group by well-group, each a
  careful cross-check against the scanned page images, not blind OCR
  trust: Herz Geothermal (48 rows) + Herz Domestic (45 rows); Peigh
  Domestic (102 rows) + Pine Tree Ranch #1 (48 rows, correctly
  truncated to its real 1984-1990 sampling window); later, Herz
  Domestic (+29 rows, Nov89-Dec92) and Curti Domestic (+7 rows, gap
  1990-91) from additional user-supplied images. **Flame and
  Steinhardt were attempted but explicitly not resolved** -- ambiguous
  Cl/temperature range overlap broke the ordered-range parser;
  flagged honestly as needing better scans, not force-transcribed.
  Real bugs caught while transcribing: several Herz-Geothermal
  "depth" values were actually column-bleed from Herz-Domestic's Cl
  column (set to `NA`, not guessed); ~9 Herz-Domestic months excluded
  via a B>5 mg/L sanity check.
- **Table A-2 (241/353 spatial points) and Table 3 (41 wells: 10
  matched to existing `Wells`, 31 registered provisional) ingested**,
  with 112 genuinely ambiguous Table A-2 rows logged to
  `data/derived/skalbeck2001_table_a2_ambiguous_rows.csv` for human
  review rather than guessed. Real **TH-1/2/3 water-depth series**
  (160 readings, 1985-1998) is a rare multi-decade pre-2000 continuous
  water-level record. New `Well_Lithology.formation_unit` controlled
  vocabulary (`Qal`/`Tv`/`AltKgdpKm`/`Kgd`) classifies both existing
  and Table-3-derived lithology rows. **Real bug fixed later in this
  same block (`cc0ab92`)**: `AltKgdpKm` is the altered *cap* of the
  `Kgd` bedrock body (Skalbeck's own naming), not a separate layer
  between `Tv` and a disconnected deeper `Kgd` -- 19 already-inserted
  `Well_Lithology` rows were relabeled after cross-sections/mini-log
  plots made the mislabeling visually obvious.
- **New Leapfrog-facing geologic surfaces**: gridded IDW surfaces +
  quasi-3D plotly view of the Table A-2/Table-3 point cloud; later,
  `scripts/analysis/skalbeck_cross_sections.R` projects each real
  point onto its nearest Table-1 flight line (median perpendicular
  distance ~0.35 m, confirming points genuinely sit on the mapped
  lines) and draws sharp point-to-point "hard line" cross-sections as
  an alternative to the smoothed IDW grid, per direct user feedback
  that IDW blurs real geologic contacts. **Real bug fixed**:
  meter-based `Well_Lithology` intervals were silently treated as feet
  in the Leapfrog export -- fixed. No literature source gives
  per-formation-unit hydraulic conductivity -- documented as a real,
  stated gap, not filled with an assumed value.
- **New `Logger_Specifications`/`Logger_Calibration_Checks` schema**
  (real HOBO U24-002-C / Elitech LogEt 8 accuracy specs; 10 real
  temperature checks auto-detected from `Field_Measurements`).
- **New schema files `16_geophysical_depth_points_schema.R`,
  `17_formation_unit_schema.R`, `18_logger_uncertainty_schema.R`**
  (database/schema/ now runs 01-19, see Session 38 below for `19`).
- Vaughan et al. (2005) added to the bibliography as a qualitative
  (no numeric K value) cross-reference for `AltKgdpKm` alteration.
  Steamboat Ditch checked as a possible recharge end-member: dilute
  (Cl 0-5 mg/L, one flagged Cl=1100 mg/L ambiguous-date outlier),
  confirmed Cl alone can't separate Truckee-Ditch recharge from
  Whites Creek runoff since zero isotope samples exist for either --
  fed into the Steamboat Ditch losing-reach field-measurement proposal
  in `docs/action_items_for_user.md`. Little Washoe Lake checked as an
  end-member candidate: no `Locations` row or chemistry exists for it
  at all.
- **Two real PDF-render bugs fixed** while embedding new facies
  PCA/heatmap figures into notebook 07: the 3D plotly Skalbeck view
  broke PDF/LaTeX builds (now branches on `knitr::is_latex_output()`,
  static 2D fallback for PDF); an unescaped underscore in a
  kableExtra LaTeX caption ("Field_Measurements") hard-failed the PDF
  compile (escaped for LaTeX only). `notebooks/_freeze/` cleared and
  `00_full_report.pdf` regenerated to confirm.

## Session 38 (2026-09-26, continued): NDEP site_type fix, Location_Aliases, new diagnostic figures, tidymodels Cl~conductance (synthetic)

Also retroactively documented (commits `0c82e26` through `82d7543`).

- **Root-cause fix**: `scripts/ingest/helpers/ndep_locations.R` had
  hardcoded `site_type = "background"` for *every* NDEP station
  regardless of what kind of site it actually was. Replaced with a
  real classifier (Creek/Ditch name-pattern match on
  `WATERBODYNAME`/`STATIONNAME`); a retroactive, idempotent backfill
  reclassified all 15 existing `'background'` rows to `'creek'`
  (confirmed by name: all 15 are real creek/ditch surface-water
  stations, not wells). `'background'` remains in the schema as a
  legitimate "genuinely unclassified" fallback, not removed.
- **New `Location_Aliases` table** (`database/schema/
  19_location_aliases_schema.R`) groups multiple external
  names/codes that refer to the *same real-world monitoring point*
  under one canonical name, without merging or re-pointing any
  `location_id` (a deliberate, safer alternative to a merge, per
  explicit user decision). Seeded with real, coordinate-confirmed
  groupings: **SBRR group** (`SB5`/"Steamboat Creek @ Rhodes Road",
  `SB6`/"Steamboat Ditch @ Rhodes Road", `STBT02Steamboat-2a`, all
  within ~150 m of `SBRR` and the co-located USGS gauge 10349300) and
  **SBGG group** (`SB7`/"Steamboat Creek @ Geiger Grade", confirmed by
  Sorey & Spielman's own literature that SBGG = "Geiger Grade").
  Explicitly checked and NOT grouped: `SB44` (a different creek,
  despite being geographically closer to SBGG than SB7 is). New
  `get_location_family_chemistry(con, canonical_name)` helper
  (`scripts/analysis/location_aliases_helpers.R`) does a read-time
  UNION across an alias group's real `Samples`/`Lab_Analyses` rows --
  never blends or anonymizes the underlying rows.
- **Skalbeck flag-not-exclude convention implemented**: Table B-2's
  `.ingest_skalbeck2001_b2_well()` extended with a `flag` column
  (blank for normal rows, e.g.
  `possible_column_bleed_from_neighboring_well` for recovered
  ambiguous ones); flags are written into `Lab_Analyses.qualifier`
  (already existed, previously unused) / `Water_Level_Observations.
  notes`, so a future analysis can include/exclude flagged rows
  explicitly via `qualifier IS NULL` instead of them being silently
  absent. 8 new rows (3 Herz Domestic, 5 Curti Domestic) recovered
  from clearer images under this convention.
- **New diagnostic figures**
  (`scripts/analysis/build_facies_diagnostic_plots.R`,
  `build_mixing_and_distribution_plots.R`): facies dendrogram,
  silhouette plot, hclust-vs-mclust agreement heatmap, site-type
  alluvial diagram, per-cluster ion raincloud plot, PHREEQC
  mixing-fraction distribution, 3-way SI-by-group comparison. **Real
  bug found**: `cluster_hydrochemical_facies.R`'s PHREEQC SI join
  queried nonexistent columns (`mineral`/`saturation_index` instead of
  the real `parameter`/`value`), silently swallowed by a `tryCatch` --
  SI columns were never actually attached to the clustering output
  despite code comments claiming otherwise. New
  `scripts/analysis/facies_random_forest.R` (`ranger`): Na > Mg > Cl >
  Ca > K > Alkalinity > SO4 importance ranking, 97.4% held-out
  accuracy for facies-membership classification.
- **`run_pipeline.R` crash-fix**: `RUN_INGEST$skalbeck2001` (and by
  extension any flag) had no `is.null()` fallback default unlike every
  other flag -- a caller supplying a partial `RUN_INGEST` list (e.g.
  README's own documented "skip ingestion" snippet) crashed deep in
  the ingest stage with an opaque "argument is of length zero." Fixed
  generally: any `RUN_INGEST` list now backfills missing flags from
  the safest preset. Also fixed: a `count()` call masked by another
  package (qualified to `dplyr::count()`); a website heatmap chunk's
  NaN-only cleanup missed real `NA` `Temp` values introduced by the
  new Skalbeck rows (`is.nan` -> `is.na`); a missing `'creek'` entry in
  `site_colors` for the newly-reclassified creek-type samples; ~16
  tracked `docs/` files that `render_site()` had deleted mid-build,
  restored via `git checkout`.
- **First tidymodels Cl~conductance workflow, explicitly synthetic-
  only**: `scripts/analysis/sampling_frequency/03_chloride_models.R`'s
  synthetic data-generating process gained a real lag (default 6
  days/2 steps -- it previously had none at all, making a lagged-
  conductivity feature untestable); removing seasonal `doy_sin`/
  `doy_cos` terms dropped the lm's RMSE 1.26 -> 0.91 on lag-free
  synthetic data (they were actively hurting it). New
  `03b_chloride_models_tidymodels.R`: full recipe/workflow/
  workflow_set with `rsample::rolling_origin()` CV and `tune_grid()`
  for `mtry`/`min_n` (an apparent `min_n=15` boundary effect resolved
  into a genuine interior optimum ~20-25 once the grid was extended to
  30). Winning model
  (`models/chloride_prediction/tidymodels_lagged_lm_20260926_200611.rds`,
  lm on lagged sc_25c/temperature_c, RMSE=1.00 rolling-origin CV) saved
  and logged to `models/MODEL_REGISTRY.csv`. **No real paired Cl/
  conductivity field data exists yet** -- this entire workflow is a
  synthetic self-test/methods demonstration, not a real predictive
  model, exactly like the sampling-frequency framework it extends.

## Session 39 (2026-09-27): chloride mass-balance formula corrected (two-station flux, not single-station ratio)

- **Real formula error found and fixed.** A live notebook-07 chunk
  (commit `7fa5041`) had replaced an earlier hardcoded, non-reproducible
  "42.1 L/s" thermal-discharge figure with a live-computed value using
  a *single-station* concentration-ratio formula -- but re-reading the
  GRC 2026 poster PDF directly (`pdftotext`, not memory) found the
  poster's real formula is a **two-station chloride-flux difference**
  (Q_TW = (flux at SBBV minus flux at SBRR) / 820 mg/L, the thermal
  end-member concentration per Sorey & Colvard's own convention). New
  `scripts/analysis/chloride_mass_balance.R` implements the correct
  formula once, as the single source of truth; wired into
  `run_pipeline.R` as an always-on reporting step, writing
  `data/derived/chloride_mass_balance/chloride_mass_balance.csv`
  (copied into `docs/data/` for the website). Notebook 07's chunk and
  every downstream reference (a hardcoded tribble value, inline prose
  in `website/results.Rmd`) were rewritten to call this one script
  rather than re-deriving the formula inline.
- **Real result for the only paired SBRR/SBBV date on file
  (2026-05-01): 58.7 L/s** -- differs from the poster's own averaged
  ~27 L/s (a multi-date average, not yet reproducible with only one
  date on file) and from the two earlier, now-superseded 42.1/62.6 L/s
  figures from this same correction sequence -- presented transparently
  as a single real, dated data point, not silently reconciled with the
  poster's own multi-date average.
- `website/results.Rmd`'s "A First Answer" section: fixed the LaTeX
  formula display, added a live chunk, removed a stale "not yet
  reproducible" caveat. Rebuilt via the protected `build_website()`
  wrapper, confirmed 0 missing `docs/` files afterward.

## Session 40 (2026-09-27, continued): documentation catch-up, tidiness fixes, Cl/B t-test regression fixed, curated publication figures

Direct response to a request to refocus/tidy the project, catch
`AGENTS.md` up on undocumented work (Sessions 37-39 above), and curate
a small set of publication-quality figures tied to clearly stated
questions.

- **Two real, isolated bugs fixed**: `notebooks/02_sc_discharge_
  weather.qmd` had a stray leftover edit-artifact fragment
  ("`and interpratibility? ---`") sitting before its own YAML `---`
  delimiter (harmless to rendering, since pandoc happened to tolerate
  it, but a real tidiness defect); `notebooks/05_data_inventory_and_
  well_network.qmd` had an accidentally duplicated sentence about NDOM
  coordinate discrepancies (two adjacent, identical "ArcGIS uncertainty
  and are worth a manual look..." sentences). Both fixed; both
  notebooks re-rendered standalone to confirm no breakage. A project-
  wide grep for the same leftover-edit pattern found no other
  instances.
- **Real, previously self-flagged Cl/B t-test regression fixed** in
  `notebooks/07`'s `cl-b-test` chunk (see that notebook's own
  "Fixed 2026-09-27" note, added in this session, replacing a
  "this is not fixed here" flag from 2026-09-26): the chunk's query
  (`data_source != 'NDEP'`) was correct only while the curated Sorey &
  Colvard (1992) end-member set (n=7) and this project's own FIELD
  samples (n=6) were the only non-NDEP Cl+B sources on file. Once
  Skalbeck (2001) Table B-2's monthly domestic-well data (8 distinct
  `Skalbeck...` source labels, also `!= 'NDEP'`) landed, the query
  silently grew "1950-1991" from 7 to 604 rows (several with
  detection-limit `B=0`, producing `Inf`/`NaN`), breaking the `t.test()`
  outright (`p = NA`). **Fix**: scope the query explicitly to
  `data_source IN ('Sorey & Colvard 1992', 'FIELD')` -- the deliberate,
  narrow comparison Sorey & Colvard's own methodology intends -- which
  reproduces the original 19.6 vs. 21.9, p = 0.015 result exactly.
  Verified via a live re-render of notebook 07 (rendered HTML confirmed
  `p-value = 0.01538`). The separate "bootstrap-CI companion" figure
  (which deliberately uses the larger, Skalbeck-inclusive population as
  an alternate view) is unaffected and was left as-is, with its own
  cross-reference note updated to point at the now-fixed chunk instead
  of an open regression.
- **New shared plotting theme**: `scripts/analysis/plot_theme.R`
  (`theme_steamboat()`, a colorblind-safe `palette_steamboat` keyed to
  this project's recurring site_type/era/facies vocabulary). Does not
  retroactively touch already-generated PNGs -- applies the next time a
  figure's generating code is edited or re-run.
- **Five curated, captioned, publication-quality figures** saved to
  `output/figures/manuscript/` (regenerated on demand, not committed
  static images, consistent with this project's existing convention):
  `cl_b_ratio_by_era.png` (the corrected Cl/B comparison, well-name
  labels, t-test in caption), `geothermometer_comparison.png` (Na/K vs.
  quartz divergence, now aggregated to per-well means across all 67
  real geothermometer rows -- including Mariner & Janik 1995's wells,
  not just the original 8-sample set -- rather than the earlier
  cluttered all-rows plot), `sampling_frequency_error_curve.png`
  (notebook 09's real EC-based Monte Carlo reconstruction-error curve,
  with a 5%-reference line added). The other two curated figures
  (`facies_pca_biplot.png`, `facies_rf_importance.png`) already existed
  from Session 38's diagnostic-figures work and were reused as-is.
- **`manuscript/04_results.qmd` rewritten** from a bullet-point findings
  checklist into an illustrated results section: each of the five
  figures above is embedded with a question-first framing paragraph
  (what question it answers, why it matters, the real statistic behind
  it) plus an explicit "What these results do not yet show" closing
  section (the still-ambiguous Cl-vs-time trend, PHREEQC mixing on
  representative-not-paired end-members) so the chapter doesn't
  overstate what's actually been shown. Verified by a direct
  `quarto render 04_results.qmd --to html` (renders cleanly).
- **Notebook-07 restructuring was scoped but deliberately NOT executed
  this session**: direct investigation confirmed notebook 07
  (`07_historical_context_sorey1992.qmd`, 2,782 lines / 62 chunks) has
  become a grab-bag covering far more than its "Historical Context:
  Sorey & Colvard (1992)" title promises -- it now also carries the
  entire Skalbeck (2001) subsurface-model thread, most of the project's
  cross-cutting statistics (duplicating/coupling with notebook 08), and
  several "homeless" hydrology side-analyses (Steamboat Ditch,
  Truckee-Ditch separation, local seismicity, temperature-vs-pressure).
  A physical split (e.g. a new `notebooks/10_subsurface_geologic_
  model.qmd` for the Skalbeck thread) was judged too high-risk to do
  safely without dedicated time for careful line-range surgery plus a
  full standalone + combined-report re-render cycle (per the Session 34
  lesson about `{{< include >}}`/duplicate-chunk-label/stale-freeze
  pitfalls) -- deferred as a concrete, scoped next step rather than
  attempted partially. One genuine finding from the investigation,
  worth recording: notebook 08's facies-cluster PCA section does
  **not** actually require notebook 07 to have executed first in the
  same session, as earlier framing suggested -- it queries the
  *persisted* `Facies_Cluster_Assignments`/`Facies_Cluster_Runs` tables
  directly (populated via `run_pipeline.R`'s
  `RUN_ANALYSIS$facies_clusters` flag or a manual
  `register_facies_clusters()` call), so the real dependency is "has
  anyone ever persisted a facies-clustering run," not "did notebook 07
  run in this session" -- a smaller, easier-to-document reproducibility
  note than a structural coupling.
- **Not done this session**: the Skalbeck Steinhardt/Flame Table B-2
  transcription gaps remain open (flagged, not blocking); no new
  statistical-modeling directions were opened (the one clear candidate,
  real Cl~conductivity prediction, is correctly blocked on real paired
  field data, per Session 38 -- no action needed there beyond what's
  built); this session's file changes are not yet committed/pushed to
  git as of this note.

## Session 41 (2026-09-30): ~40-page thesis proposal assembled from the manuscript/ chapter skeleton

Built the full thesis-proposal document requested: a single, cohesive,
grad-student-voiced ~40-page PDF assembled from the six `manuscript/`
chapter files, covering background/chronology, geochemical background,
database/methods/QA-QC, results, discussion/future work, and the
calibration sampling proposal, with a real summarized bibliography and
a handful of curated figures. Planned in Plan mode
(`.posit/assistant/plans/2026-09-30-2226-plan.md`) and executed in full
in the same session.

- **New master document**: `manuscript/00_thesis_proposal.qmd` --
  title page, abstract, and `{{< include >}}` assembly of all six
  chapters, mirroring `notebooks/00_full_report.qmd`'s already-proven
  transclusion pattern (no duplicate chunk labels across the six
  chapters, confirmed by grep before assembling). Renders cleanly to a
  43-page PDF via the existing TinyTeX/LuaLaTeX toolchain. Inherits,
  and explicitly documents inheriting (in its own front-matter note),
  the same known cosmetic stray-title-page limitation
  `notebooks/00_full_report.qmd` already has and deliberately does not
  fix, for the same reason (fixing it would require stripping YAML
  from all six chapter files, breaking their standalone rendering).
- **All six chapters drafted/expanded from their prior stub/partial
  state**: `01_introduction.qmd` (new -- study area, a chronology
  table + new timeline figure spanning 1950-2026, the chloride-tracer/
  conductivity-proxy motivation, three explicit thesis questions);
  `03_methods.qmd` (expanded -- new "Database architecture, data
  sources, and quality control" section covering sources/pipeline
  design/real QC fixes at a top level, field methods, conductivity-
  as-Cl-proxy methods, a condensed sampling plan, and a new
  "Hydrologic and geologic modeling directions" section covering
  potentiometric mapping and the Leapfrog/ArcGIS fault-digitizing
  workflow); `04_results.qmd` (rewritten from a findings checklist
  into flowing prose, adding a new live discharge-through-time section
  and figure); `05_discussion_and_future_work.qmd` (new -- revisits
  the three thesis questions, restates the chemistry-first modeling
  principle, sequences the three real roadblocks from `ROADMAP.md`
  into prose, closes with a summary). `02_geochemical_background.qmd`
  and `06_calibration_sampling_proposal.qmd` (already drafted) were
  left largely as-is; `02` gained one new subsection (below).
- **`references.bib` expanded from ~15 to ~35 real entries**, pulled
  from `docs/literature/annotated_bibliography.qmd`'s 48
  already-read, individually-verified sources (Skalbeck 2001, Lindsey
  et al. 2026, the Irvin & Lindsey 2026 poster, McCleskey et al.
  2012/2016, Thompson & White 1964, Silberman et al. 1979, Cohen &
  Loeltz 1964, Nehring 1979, Arehart 2003, Johnson & Hulen 2006,
  Bjornsson 2014, Combs & Goranson 1994, Goranson 1995/2000, Newman
  2026 and Janik et al. 2000 -- the last two kept explicitly flagged
  as different-system methodological analogs, not Steamboat, Nevada
  data). A new "Related literature: reservoir engineering, structure,
  and regional analogs" subsection was added to `02_geochemical_
  background.qmd` specifically to give the less-central sources (slim-
  hole monitoring, magmatic-heat-source evidence, the 83C-6ST1
  directional-drilling account, regional Truckee Meadows hydrogeology)
  a real, brief summary and a citation, rather than leaving them in
  the bibliography unused. Confirmed via render log + a
  literal-`@`-leftover grep that every citation key resolves and the
  generated References section (pandoc citeproc, cites only what's
  actually referenced in prose -- about 27 of the ~35 entries) renders
  correctly.
- **Two new figures**, built via a new script,
  `scripts/analysis/manuscript_figures.R`
  (`build_manuscript_figures(con)`): `discharge_through_time.png`
  (factored out of `notebooks/07`'s own `discharge-plot` chunk into a
  reusable function so the manuscript and the notebook stay in sync
  automatically, using `chloride_mass_balance.R`'s real, corrected
  Q_TW calculation -- confirmed the real live value, 58.7 L/s for the
  single 2026-05-01 paired SBRR/SBBV date, matches Session 39's
  already-documented result exactly) and `steamboat_timeline.png` (a
  new, simple horizontal timeline figure spanning 1950-2026, built
  from dates already documented elsewhere in this project --
  `website/timeline.Rmd`, notebook 07's own discharge table, the
  annotated bibliography -- not estimated fresh). Both regenerated on
  demand, consistent with this project's "no static committed
  figures" convention; verified visually before use. The chapters
  otherwise reuse three already-existing figures
  (`cl_b_ratio_by_era.png`, `geothermometer_comparison.png`,
  `sampling_frequency_error_curve.png`) plus the facies PCA/RF-
  importance pair.
- **`manuscript/README.md` updated**: status table now shows all six
  chapters (plus the new master document) as drafted rather than
  stub/partial, and the "Honest status" note dated to this session.
- **Not done this session**: no new database ingestion, schema
  changes, or PHREEQC runs (this was a documentation/writing task
  only, reusing already-computed real results); no fault digitization
  or Leapfrog build-out (the proposal describes both as future work,
  per the existing README "Planned:" section); DEMO database untouched.
  This session's file changes are not yet committed/pushed to git.
  Also flagged to the user, separately from the plan: several
  standing action items remain open independent of this proposal --
  the NDEP/Ormat data requests, digitizing Collar & Huntley (1990)
  Figure 1, resolving the remaining ambiguous well identities, and the
  still-deferred notebook-07 restructuring (Session 40) -- none
  addressed this session.

## Session 42 (2026-09-30, continued): NDEP PRR outlet-station promotion, chemistry-by-port summary, WETLAB Appendix D parser

Three related tasks executed via an approved Plan-mode plan
(`.posit/assistant/plans/2026-09-30-2226-plan.md`), following up on the
prior turn's finding that most "Ormat well chemistry" in the NDEP PRR
source was either unpromoted (the six port-outlet samples) or unparsed
(the TFT Compliance Reports' Appendix D).

- **Six staged NDEP PRR outlet samples promoted** (`Galena 1/2/3
  Outlet`, `SB2 Outlet`, `SB3 Outlet`, `SBHR Outlet` -- 38 rows each,
  228 total, staged since Sessions 3-6, never promoted). Filled the six
  blank rows in `staged_ndep_location_map.csv` using the corresponding
  `Sampling_Ports` row's own real coordinate (ArcGIS facility-polygon
  centroid from `register_facility_areas.R`, Session 7) -- the same
  physical pad, not an independent survey point, documented as such.
  `SB2 Outlet`/`SB3 Outlet` both resolve to the single `SB2/3` port
  centroid (kept as two distinct Locations, since they're two distinct
  named taps). Filled `Sampling_Ports.location_id` (dangling NULL since
  Session 5) for the four 1:1 ports (`Galena 1/2/3`, `SBHR`); left NULL
  for `SB2/3` (fed by two distinct outlet locations, can't be one FK).
  Real result: all six now show genuinely thermal chemistry (Cl 740-860
  mg/L, Na 640-720 mg/L) in `vw_major_ions` -- but are **not**
  PHREEQC-eligible (`get_phreeqc_eligible()` correctly rejects all 12
  sample-rows with "missing temperature; missing pH", since this 2024
  semi-annual source never recorded field parameters for these outlets,
  and `build_phreeqc_solutions()` only ever pulls pH/temp from the
  *same* `sample_id`, never a cross-location/date fallback).
- **Real, project-wide bug found and fixed**: `vw_major_ions`'s analyte
  filter listed a literal `'HCO3'` code only -- never this project's
  own standard `'Alkalinity'` code (the Session 15-16 convention,
  HCO3-mass-equivalent, unit-converted from whatever raw CaCO3/HCO3
  basis a source used). This silently excluded 736 real Alkalinity rows
  (NDEP main + NDEP PRR + Sorey & Colvard 1992 + Mariner & Janik 1995)
  from the major-ions view project-wide, not just the newly-promoted
  outlet samples. Fixed additively (`IN (...,'HCO3','Alkalinity')`);
  `major_ions` GeoPackage layer grew from 2824 to 4355 rows as a direct
  result. Also added a missing `sgs_analyte_map` entry for `"Alkalinity,
  Hydroxide (As CaCO3)"` (previously fell through unmapped), following
  the existing `_dup`/excluded-code convention.
- **New chemistry-by-sampling-port summary**
  (`scripts/analysis/port_chemistry_summary.R`,
  `compute_port_chemistry_summary()`/`build_port_chemistry_report()`):
  joins the newly-promoted outlet samples to their port via an explicit,
  human-reviewed lookup table (needed since `SB2/3` can't be a single
  FK), reports n/mean/min/max per port/analyte (deliberately no SD --
  n=2 per port, n=4 for `SB2/3`), and includes a second, best-effort join
  through `Production_Port_Links` -> `Wells` -> chemistry that
  currently contributes nothing (confirmed: zero production/injection
  wells have both a populated `location_id` and real chemistry) but is
  ready for when that data exists. Writes
  `data/derived/port_chemistry/port_chemistry_summary.csv` and
  `output/figures/port_chemistry/port_chemistry_by_port.png` (every
  real point plotted, not just a bar-chart mean, given n=2). Wired into
  `run_pipeline.R` as an always-on read-only reporting step (mirrors
  `chloride_mass_balance.R`'s pattern). New Section 6 added to
  `notebooks/05_data_inventory_and_well_network.qmd` presenting this
  live, with the n=2 caveat stated in prose.
- **TFT Compliance Report Appendix D -- built, but a real scope
  correction first.** The two TFT reports on file
  (`data/raw/ndep/PRR/PPR_05_26_2026/`) do **not** contain chemistry
  broken out by individual production well -- each contains exactly one
  real WETLAB (Western Environmental Testing Laboratory) lab sample: a
  single required UIC-permit injection composite ("G2 Injection",
  confirmed via the accompanying U230 form: "Injection Piping downstream
  of HX in Plant"), not chemistry for well 24-5 itself despite that
  well's name being in one report's filename (it refers to a production-
  well-group flow narrative elsewhere in the document). Flagged to the
  user in the plan before building.
- **This project's first position-aware PDF parser**:
  `scripts/ingest/helpers/parse_wetlab_appendix_d_pdf.R`
  (`parse_wetlab_lab_report()`, `is_wetlab_format()`), using
  `pdftools::pdf_data()` word-level x/y coordinates instead of the
  existing `pdftotext -layout` + regex-split approach (confirmed, by
  direct inspection, to badly misalign this specific table -- e.g. a
  naive line-based read attributes the wrong result to "Total
  Alkalinity" vs "Bicarbonate"). Clusters words by exact y into rows,
  assigns each word to the nearest header column via midpoints between
  the real header row's own x-positions (general to any WETLAB report's
  exact pixel layout, not hardcoded), and recovered a complete, clean,
  self-consistent 42-analyte panel per report -- including real pH
  (6.75, 6.56) and temperature (24C, 22C), the field parameters the six
  outlet samples above are missing. Cross-checked several recovered
  values against independently-known plausible ranges (Cl 794/682 mg/L,
  Na 600/600 mg/L -- consistent with the other Galena-port outlet
  values from the same session) as informal validation that the parser
  is right, not just self-consistent.
- **Wired into `ingest_ndep_prr.R`**: `is_wetlab_format()` checked
  before the existing SGS-format attempt (which would otherwise
  silently produce zero rows on a WETLAB PDF, as it always had for
  these two files); a `.normalize_wetlab_station_name()` helper maps
  known composite-sample patterns ("G1/G2/G3 Injection", "SBHR",
  "SB2"/"SB3") to a stable canonical station name so repeat samples at
  the same physical point (different dates) resolve to the same
  Location, falling back to the raw `customer_sample_id` (kept
  distinct/unresolved) for any pattern not yet seen. New
  `force_reprocess`/`force_reprocess_pattern` parameters (mirrors
  `ingest_well_logs.R`'s own convention) let a re-parse target only
  specific filenames (e.g. `"TFT"`) after an extraction-logic change,
  without needlessly re-staging and duplicating already-working sources
  like the SGS-format Semi-Annual Digital Submittal.
- **Real, independent bug found and fixed while testing this**:
  `promote_staged_ndep.R`'s `staging_id` backfill
  (`UPDATE ... SET staging_id = rowid WHERE staging_id IS NULL`) only
  ever ran inside the one-time `ALTER TABLE ADD COLUMN` block -- any row
  appended by a *later* `ingest_ndep_prr.R` run (exactly this session's
  new WETLAB rows) kept a permanently NULL `staging_id`, which broke the
  final `"WHERE staging_id IN (...)"` promotion-marking `UPDATE` with an
  opaque `"no such column: NA"` error the moment such a row was
  promoted. Fixed by running the backfill unconditionally (a no-op once
  every row already has one) -- a real, previously-latent bug that
  would have hit *any* future new NDEP PRR ingest, not just this one.
- **Added new `sgs_analyte_map` entries** for the WETLAB-specific names
  with no SGS equivalent: `"Temperature at pH"` -> `temperature`,
  `"pH"` -> `pH`, `"Total Alkalinity"` -> `Alkalinity` (factor 1.2189),
  `"Bicarbonate (HCO3)"` -> `HCO3_as_CaCO3_dup`, `"Carbonate (CO3)"` ->
  `CO3_as_CaCO3_dup`, `"Total Suspended Solids (TSS)"` -> `TSS`,
  `"Total Dissolved Solids (TDS)"` -> `TDS`, `"Silica"` -> `SiO2`,
  `"Nitrate Nitrogen"` -> `NO3`. Trace metals (Aluminum, Barium,
  Beryllium, Cadmium, Chromium, Copper, Iron, Manganese, Molybdenum,
  Nickel, Silver, Zinc, Lead, Selenium, Thallium, Mercury) and the lab's
  own charge-balance QC rows (Anions/Cations/Error) are left unmapped
  (logged, not dropped) -- not needed for major-ions/PHREEQC purposes
  this session.
- **Real, positive result**: the two Galena 2 injection-composite
  samples (2025-07-09, 2026-04-07) are the **first NDEP-PRR-sourced
  samples ever to pass `get_phreeqc_eligible()`** (real pH+temperature+
  Na+Cl from the *same* sample). Ran the real PHREEQC speciation
  pipeline against both (`run_phreeqc_pipeline(con, sample_ids = ...)`,
  auto-recommended WATEQ4F for trace-metal speciation), storing 54 real
  result rows.
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_prr_outlets_<timestamp>.sqlite`;
  every step verified against a scratch copy first): 228 new outlet
  Lab_Analyses rows, 84 new WETLAB Lab_Analyses rows, 4 Sampling_Ports
  location_id fields filled, `vw_major_ions`/`create_gis_views()`
  rebuilt, `PHREEQC_Solutions` rebuilt (1522 rows, 314 complete),
  GeoPackage re-exported cleanly (16 layers; `major_ions` 2824 -> 4355,
  `locations` 198). QC re-run clean -- the only 2
  `PHREEQC_Run_Failures` rows are pre-existing (2026-09-26, unrelated
  wells `21-5`/`83A-6`), confirmed nothing new broke.
- **CRLF editing note for future sessions**: `scripts/ingest/
  promote_staged_ndep.R` and `scripts/ingest/ingest_ndep_prr.R` turned
  out to have *inconsistent* internal line endings (some physical lines
  LF, others CRLF, within the same file) -- worse than the usual
  "whole file is CRLF" caveat documented in many prior sessions. Even
  the established `readLines()`/`writeLines()` round-trip wasn't tried
  here; instead, every multi-line `edit` old_string on these two files
  failed unpredictably regardless of content correctness (verified
  byte-for-byte against the actual file each time), while every
  **single-physical-line** old_string succeeded reliably, including
  when the new_string itself spanned many lines. Worth trying
  single-line-anchored edits first on any file that mysteriously
  rejects an exact-match multi-line edit, before assuming the content
  itself is wrong.
- **Not done this session**: no attempt to recover chemistry for named
  individual production wells (24-5, 78-29, etc.) from any other source
  -- the TFT reports don't have it and no other candidate source is on
  file; DEMO database untouched.

### Correction (same session, continued): real U230 field pH/temperature/conductivity added for the Galena 2 injection composite

The "six outlet samples lack field pH/temperature" statement above is
about a *different, separate* NDEP document (the 2024 Semi-Annual
Digital Submittal) and remains accurate for those six. It does NOT
apply to the Galena 2 Injection Composite (TFT) sample from Task 1 --
the user supplied direct photos of that same sample's UIC Form U230
(Field Sampling & Monitoring Summary), a document `ingest_ndep_prr.R`
had previously skipped entirely as scanned/no-text-layer. That form
gives a real, field-measured pH (6.25), temperature (24.4C), and
specific conductance (3560 uS/cm) for the 2025-07-09 11:15 sample --
independent of, and different from, the WETLAB lab's own re-measured
pH (6.75) and temperature (24C) for the same sample (the lab report's
own "Were any holding times exceeded? YES, pH" flag on the U230 form
plausibly explains the divergence: the pH held past its holding time
before lab analysis).

- **Applied to the real database**: a new `Data_Sources` row ("Nevada
  DEP (Public Records Request) - U230 Field Form", distinct from the
  WETLAB lab report's own source) and 3 new `Field_Measurements` rows
  (pH, temperature, conductivity) for sample_id 1530. Backed up first
  to `database/archive/geochem_operational_pre_u230_field_data_<timestamp>.sqlite`.
- **Real effect, confirmed by design, not a bug**:
  `build_phreeqc_solutions()` already prioritizes `Field_Measurements`
  over `Lab_Analyses` for the same sample's pH/temperature (a real
  field instrument reading over a lab-reported one) -- rebuilding
  `PHREEQC_Solutions` correctly shifted sample 1530's modeled pH/
  temperature from 6.75/24.0C to 6.25/24.4C with no code change needed.
  Re-ran real PHREEQC speciation for this one sample with the updated
  values (27 result rows). QC re-run clean afterward.
- **Not done**: no equivalent U230 form has been supplied yet for the
  second real sample (sample_id 1531, 2026-04-07) -- it still uses its
  lab-reported pH/temperature only.

### Addendum: NDEP_compiled_U230_Steamboat_reports.pdf -- OCR unblocked, one real field sample added, SB2 Outlet coordinate upgraded

User asked to review this 138-page compiled U230 document (previously
recorded, Session 3, as "scanned, no extractable text, OCR required,
not attempted"). Retested using the already-built well-log OCR
helpers (`.ensure_tesseract()`/`.ocr_pdf()` from
`parse_well_log_pdf.R`) -- **OCR now succeeds on the whole document**
(138 pages, ~205,000 characters, confirmed via page-separator count).

- **Structural fields are legible; handwritten numeric fields
  mostly are not.** The document is a repeating ~2-page-per-event
  U230 (Field Sampling & Monitoring Summary + Facility/Permit Info)
  pattern, 68 distinct "SAMPLING INFORMATION" pages found. The typed/
  stamped `Location sample taken` field reliably distinguishes three
  real sample-type groups across many repeat rounds: the five named
  outlets (Galena 1/2/3, SB2, SBHR -- SB3 not yet confirmed in the
  pages checked), several "From Monitoring well pump outlet" events,
  and several "Water discharged from residence" / "Water from
  external faucet of residence" events (real domestic-well samples) --
  confirming the user's own description of monitoring-well samples
  appearing later in the report. The specific well/residence name for
  each (on the paired Facility/Permit page) and the handwritten
  pH/S.Conductivity/Temperature values were NOT reliably recovered by
  automated OCR (e.g. "pH: 7 -9@", "S. Conductivity :37 of") -- unlike
  the well-log driller's-report OCR work (Sessions 9-11), where the
  target fields are typed/stamped, not handwritten. A real, tolerant
  parser for this document (mirroring `parse_well_log_pdf.R`'s
  multi-fallback approach) is a concrete, scoped next step, not
  attempted this session given OCR's demonstrated unreliability on
  the numeric fields specifically.
- **One real event added directly from the two page-images the user
  supplied** (read directly, not via the noisy OCR of the same page):
  SB2 Outlet, 2025-08-04 14:20, sampler Bruce Wilkes, field pH = 7.56,
  temperature = 13.1 C, specific conductance = 3704 uS/cm (new
  `Field_Measurements` rows, new `Data_Sources` row distinguishing
  this bulk compiled document from the single TFT-report-specific
  U230 form added earlier this session). No accompanying lab
  chemistry exists for this date/tap, so this is a field-parameter-
  only sample (real, but not major-ion-complete).
- **SB2 Outlet's coordinate upgraded**: the same form gives a real,
  precise DMS coordinate for SB2 Outlet specifically (39 23'46.39"N,
  119 44'45.27"W) -- not a borrowed port centroid like the earlier
  `sampling_port_facility_centroid` approximation (~130-150 m away).
  Replaced, with the old value and reasoning kept in `notes` for
  context, `coordinate_source = 'ndep_u230_form'`,
  `coordinate_uncertainty_m = 15`.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_u230_compiled_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean.
- **Not done**: no attempt to transcribe the other ~67 events (the
  remaining outlets, monitor wells, and domestic-well residences) --
  awaiting either more user-supplied images (the working pattern used
  for SB2 Outlet and the Galena 2 TFT sample) or a decision to invest
  in a real tolerant OCR parser for this specific form layout.

### Addendum: 2026 Table 2 (wellhead/flow re-observation), Galena 3 Outlet added, second P&A re-confirmation

User supplied the 2026-04-07 TFT Report's own Table 2 (same document
as the already-ingested 2026-04-07 Galena 2 injection composite,
`sample_id 1531`) plus a second compiled-U230 form pair, this time for
Galena 3 Outlet.

- **All 13 wells' `Wells.notes` got a second, appended entry** with
  the 2026-04-07 flow rate, enthalpy temperature, wellhead temperature,
  and wellhead pressure (per the user's explicit "account for pressure
  and flow too" instruction, mirrored from the 2025 table's own
  treatment) -- e.g. `24-5` flow dropped from 883.3 to 835 kph and
  wellhead temperature from 310 to 301.5 F between the two reports, a
  real, small production change now on record for both dates rather
  than only the most recent.
- **IW-3 and Cox I-1 re-confirmed P&A**: a second `Well_Work_Events`
  row (`event_date = '2026-04-07'`) was added for each -- a real,
  independently-dated re-observation of the same status, not a
  duplicate of the 2025-07-09 row, so the status history correctly
  shows P&A persisting across both reports rather than only being
  recorded once.
- **New real sample: Galena 3 Outlet, 2025-08-04 13:15** (from the
  compiled U230 document, same field-visit day as the already-added
  SB2 Outlet sample, different tap/time) -- field pH = 7.42,
  temperature = 13.5 C, specific conductance = 3705 uS/cm (the
  conductivity and temperature digits are the least legible of the
  three on the handwritten form; recorded as read, not independently
  verified against a second source the way SB2's values were not
  either).
- **Galena 3 Outlet's coordinate upgraded** the same way SB2 Outlet's
  was: a real, precise DMS coordinate from its own U230 form
  (39 23'04.32"N, 119 44'48.62"W) replaces the `Sampling_Ports`
  facility-centroid approximation -- **a ~498 m difference**, notably
  larger than SB2's ~140 m, flagged explicitly (not silently accepted)
  since it suggests the real G3 sample tap sits meaningfully off the
  G3 facility polygon's centroid, more so than at SB2/3's pad.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_tft_table2_2026_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean.
- **Not done**: SB3, Galena 1, SBHR outlet U230 forms and the
  monitoring-well/residence pages from the compiled document remain
  unprocessed as of the previous paragraph -- SB3 Outlet is now done,
  see below.

### Addendum: SB3 Outlet added, same 2025-08-04 field-visit round

User supplied the SB3 Outlet U230 form pair from the same 2025-08-04
compiled-document field-visit round as SB2/Galena 3 Outlet, plus
confirmed Galena 3 Outlet's temperature reading (135 -> 13.5 C,
degrees with no unit letter specified on the form, following the same
Celsius convention already used for the other outlets this session).

- **New real sample: SB3 Outlet, 2025-08-04 14:10** -- field
  pH = 6.93, temperature = 13.5 C, specific conductance = 3825 uS/cm.
- **SB3 Outlet's coordinate upgraded** the same way SB2/Galena 3's
  were: a real, precise DMS coordinate from its own U230 form
  (39 23'36.92"N, 119 44'47.97"W) replaces the shared `SB2/3`
  Sampling_Ports facility-centroid approximation -- **~163 m away**,
  and now measurably different from SB2 Outlet's own (independently
  upgraded) coordinate, confirming these really are two distinct
  physical taps rather than two names sharing one point.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_sb3_outlet_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean.
### Addendum: SBHR Outlet added, same 2025-08-04 field-visit round, large coordinate discrepancy flagged

User supplied the SBHR Outlet U230 form pair from the same 2025-08-04
field-visit round.

- **New real sample: SBHR Outlet, 2025-08-04 13:25** -- field
  pH = 6.67, temperature = 14.0 C, specific conductance = 362.6 uS/cm.
  **Flagged, recorded as read, not corrected**: this conductance is
  roughly 10x lower than the other three 2025-08-04 outlet readings
  (SB2/SB3/Galena 3 all ~3700-3825 uS/cm) -- plausibly a real
  operational difference at this specific outlet, or a handwriting/
  transcription artifact (e.g. a misplaced decimal), but not silently
  "corrected" to fit the pattern per this project's standing rule
  against guessing.
- **SBHR Outlet's coordinate upgraded**, same as the other three, to
  a real, precise DMS coordinate from its own U230 form
  (39 22'16.54"N, 119 45'59.97"W) -- but this one is **~1,248 m** from
  the previous SBHR-port-centroid approximation, far larger than SB2
  (~140 m), Galena 3 (~498 m), or SB3 (~163 m). Applied anyway (the
  form's own coordinate is the more authoritative, tap-specific
  source), but flagged explicitly in `Locations.notes` as worth a
  manual sanity check (e.g. satellite imagery) rather than assumed
  correct without question.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_sbhr_outlet_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. **Not yet committed to git**, per
  explicit user instruction to batch commits across this whole run of
  outlet-sample addenda rather than committing after each one.

### Addendum: Galena 1 Outlet added -- completes the 2025-08-04 five-outlet round; real low-conductivity pair confirmed

User supplied the Galena 1 Outlet U230 form pair from the same
2025-08-04 field-visit round, completing all five named outlets for
that date.

- **New real sample: Galena 1 Outlet, 2025-08-04 12:30** -- field
  pH = 7.09, temperature = 14.4 C, specific conductance = 365.7 uS/cm.
  No lat/long is given on this form's facility page (left blank) --
  Galena 1 Outlet's coordinate is unchanged (still the
  `Sampling_Ports` facility-centroid approximation from earlier this
  session).
- **Real, consistent pattern confirmed, not a one-off transcription
  error**: comparing all five outlets' 2025-08-04 conductivity
  together -- Galena 1 (365.7) and SBHR (362.6, flagged in the prior
  addendum) sit in a tight, mutually consistent ~360 uS/cm cluster,
  while SB2 (3704), SB3 (3825), and Galena 3 (3705) sit in a distinct
  ~3700-3825 uS/cm cluster. Two independently-transcribed forms
  landing within 3 uS/cm of each other is a real signal, not
  coincidence -- worth investigating further (e.g. whether Galena 1
  and SBHR are on a different, less-thermally-influenced flow path
  than the other three ports on this date) rather than treating either
  reading as suspect.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_galena1_outlet_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean.
- **Not yet committed to git**, per the same explicit batching
  instruction as the prior three addenda -- this completes the full
  five-outlet 2025-08-04 round, a natural point to commit all of these
  addenda together if the user is ready.

- **Not done**: the monitoring-well/residence pages from the compiled
  document remain unprocessed, per the same OCR-unreliability caveat
  as the prior addenda.

### Addendum: Galena 2 Outlet added -- a much larger (~2.8 km) coordinate discrepancy flagged, NOT confidently resolved

User supplied the Galena 2 Outlet U230 form pair, same
"compiled U230" document. Exact date/time were not visible in the
provided crop (only the facility-info and field-measurements pages
were shown, not the sampling-info header) -- inferred as the same
2025-08-04 round by form layout/sampler pattern, flagged as inferred
rather than directly read, unlike the other five outlets this session.

- **New real sample: Galena 2 Outlet** -- field pH = 6.97,
  temperature = 14.1 C, specific conductance = 289.4 uS/cm (the
  lowest of all six outlets' 2025-08-04 readings, extending -- not
  breaking -- the low-conductivity cluster already flagged for
  Galena 1/SBHR).
- **Coordinate change applied but explicitly NOT trusted the way the
  other five were.** This form's own coordinate (39 23'49.34"N,
  119 45'11.79"W) is **~2,822 m** from the previous Galena-2-port-
  centroid approximation -- more than double the next-largest gap
  found this session (SBHR, ~1,248 m) and an order of magnitude beyond
  SB2/SB3/Galena 3's 140-500 m gaps. Applied per this session's
  standing "the form is the more authoritative source" policy, but
  recorded in `Locations.notes` as the single most suspect coordinate
  change made this session -- a transcription error on this specific
  handwritten form, or an error in the underlying Galena 2
  facility-polygon digitization, are both real possibilities. The
  outlet is described on its own form as "in pipeline 10 feet from
  wellhead," i.e. it should sit very close to the Galena 2 plant, which
  makes a multi-km discrepancy harder to explain than the smaller gaps
  already accepted for the other outlets. **Recommend checking this
  one directly against satellite imagery before relying on it.**
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_galena2_outlet_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git, per the
  same batching instruction.

### Addendum: first real "monitoring well" sample from the compiled U230 document -- Soccer Field, real Cl cross-check confirms plausibility

User supplied the first non-outlet event from the compiled document:
a "From Monitoring well pump outlet" page pair for **Soccer Field
Monitoring Well** (already a known `Locations` row, `location_id 154`,
resolved via NBMG exact-name match in Session 3-6 -- this is the same
real location, not a new one).

- **New real sample: 2025-08-27 09:15**, sampler Alex Benitez (SGS
  Laboratories - Reno), grab sample from pump discharge, 300 gallons
  purged -- field pH = 6.61, temperature = 50.7 C, specific
  conductance = 2,262 uS/cm.
- **Two real notation ambiguities resolved by inference, flagged in
  `Field_Measurements.instrument` rather than silently assumed**: the
  form's conductivity reads "2.262us" -- interpreted as 2,262 uS/cm
  (a comma-as-thousands-separator style), not literally 2.262 uS/cm,
  since the latter is implausible for any real groundwater. The
  temperature (50.7) has no unit letter on the form; assumed Celsius
  for consistency with every other outlet reading this session.
- **Real cross-check, not just an assumption**: this location's two
  already-on-file 2024 chemistry samples show Cl = 570 and 470 mg/L --
  genuinely thermal-signature chloride, not background -- which
  independently supports a real 50.7 C reading being plausible rather
  than a units error, since this monitoring well already shows other
  evidence of real thermal influence.
- **Template artifact noted, not treated as meaningful**: the form's
  own "Non-well location: Plant Injection Outlet Pipe" text
  contradicts its own "Monitoring" location-type checkbox and real
  well-construction fields (400 ft total depth, steel casing) --
  almost certainly leftover boilerplate from the same template used
  for this session's plant-outlet forms, not describing this well.
  Real construction facts (400 ft total depth, steel casing, status
  "Inactive - Only used for sampling") appended to `Locations.notes`
  regardless, since they're genuinely new information.
- No coordinate given on this form (field left blank) -- Soccer
  Field's existing NBMG-sourced coordinate is unchanged.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_soccerfield_monitor_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: Herz Domestic Well added -- confirms unit conventions, real time-of-day tracking, real water-level decline

User asked directly whether sample TIME (not just date) was being
captured, specifically to support later shallow-well diurnal/time-of-
day comparisons -- confirmed yes, every sample this session has a real
`collection_time`/`Sampling_Events.date` down to the minute (e.g.
Soccer Field 09:15, this well 09:45, same day), specifically for that
purpose.

- **New real sample: Herz Domestic Well, 2025-08-27 09:45** -- field
  pH = 6.91, temperature = 33.2 C, specific conductance = 1,037 uS/cm.
- **This form independently validates two unit-interpretation
  decisions made on the Soccer Field form just before it**: it
  explicitly labels temperature "33.2 deg C" (confirming the Celsius
  assumption used everywhere this session a form omitted units), and
  writes conductivity as "1.037us" -- the same decimal-as-thousands-
  separator style as Soccer Field's "2.262us" -- read as 1,037 uS/cm,
  not 1.037 uS/cm.
- **Real water-level data**: last gauged 2025-06-27 (depth to water
  56.8 ft, sounding tape) and a new measured water level of 57.3 ft on
  this 2025-08-27 sample date -- a real ~0.5 ft decline over two
  months. No `Wells` row exists for this `Locations`-only well (same
  situation as Soccer Field Monitoring Well), so this water-level
  history is recorded in `Locations.notes` rather than
  `Water_Level_Observations` (which requires a `well_id` FK).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_herzdom_<timestamp>.sqlite`).
### Addendum: Eich Well sample added, Soccer Field/Herz Domestic given real Wells rows, a real historical cross-check found

User supplied Eich Well's U230 form pair (same 2025-08-27 monitoring-
well round as Soccer Field/Herz Dom), plus asked to give Soccer Field
"a well id" and its water-level observation "(it is a well)."

- **New real sample: Eich Well, 2025-08-27 10:05** -- field pH = 7.12,
  temperature = 33 C, specific conductance = 1,733 uS/cm (form reads
  plain "1.733," no "us" suffix this time -- same thousands-separator
  convention as Soccer Field/Herz Dom, applied for consistency).
- **Soccer Field Monitoring Well given a real, genuinely NEW Wells
  row** (`well_id 267`, `well_role='monitor'`, `total_depth=400` ft,
  linked to `location_id 154`) -- confirmed via a direct pre-check
  that no Wells row existed for it before. Its own U230 form's Water
  Level section is entirely N/A, so there is no real number to give it
  yet -- stated plainly rather than fabricated.
- **Real finding while attempting the same for Herz Domestic Well**:
  it already had a Wells row (`well_id 210`), silently linked to
  `Locations 156` since the Skalbeck (2001) Table 1 ingestion --
  confirmed by a pre-insert check that correctly skipped creating a
  duplicate. Its existing `total_depth` (34, in meters) converts to
  111.5 ft, matching the new U230 form's independently-reported 110 ft
  total depth to within 1% -- a genuine cross-validation between two
  unrelated sources, left as-is rather than overwritten. Two new real
  water-level readings (2025-06-27: 56.8 ft; 2025-08-27: 57.3 ft,
  sounding tape) added to `Water_Level_Observations` alongside the
  pre-existing 1985-1988 Skalbeck readings (in meters, magnitudes
  7-12 vs. 56-57 ft, making the unit difference self-evident rather
  than silently mixed).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_eich_soccerfield_herz_wells_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: NDOT resolved as a real well record (still no coordinate) -- notably warm reading flagged

User supplied NDOT's U230 form pair, same 2025-08-27 monitoring-well
round. NDOT has been a standing, multi-session unresolved identity
(flagged since Session 4, a real NDWR log candidate rejected in
Session 33 as being 2.2-4.4 km from the expected cluster) -- this
form gives real construction/status/chemistry data but, like every
other NDOT lead so far, no coordinate.

- **New Locations row (`location_id 246`, coordinate-less/
  provisional) and new Wells row (`well_id 268`, `well_role='monitor'`,
  total_depth 100 ft, diameter 4 in, steel casing)** -- registered per
  this session's Soccer Field precedent ("it is a well," give it a
  real Wells row) rather than left entirely stranded, since a real
  form now documents it. The long-standing coordinate gap is
  unchanged: this form's own Well Location field is blank, so nothing
  here helps resolve it.
- **New real sample: 2025-08-27 10:05** -- field pH = 7.21,
  temperature = 74.4 C, specific conductance = 3,130 uS/cm.
  **Flagged**: 74.4 C is notably warmer than every other monitoring-
  well reading this session (Herz Dom 33.2, Eich 33.0, Soccer Field
  50.7) -- a real, worth-noting finding (possibly indicating more
  direct thermal influence at this location than the others), not
  treated as an error.
- **Real coincidence checked, not a duplicate**: this sample shares
  the identical recorded time (10:05) with the same day's Eich Well
  sample -- confirmed every other field (pH, conductivity,
  temperature, purge volume, collection method) is genuinely
  different, so this is a real, distinct sample.
- Two real water-level readings (2025-06-27: 55.0 ft; 2025-08-27:
  56.6 ft, sounding tape) added to `Water_Level_Observations`.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_ndot_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: Boyd Domestic Well added, same 2025-08-27 field-visit round, real low-conductivity pair confirmed

User supplied the Boyd Domestic Well U230 form pair from the same
2025-08-27 field-visit round as Soccer Field/Herz Dom/Eich/NDOT.

- **New real sample: 2025-08-27 10:50** -- field pH = 7.76,
  temperature = 24.2 C, specific conductance = 568 uS/cm. No lat/long
  is given on this form (left blank) -- Boyd Domestic Well's existing
  NBMG-sourced coordinate is unchanged.
- No real water-level number exists on this form (water-level section
  reads "Domestic water sourced from residential home") -- consistent
  with this being a residential tap rather than a monitoring well,
  not a data gap.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_boyd_domestic_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: Jeppson Domestic Well sample added, same 2025-08-27 round

User supplied Jeppson Domestic's U230 form pair, same 2025-08-27
field-visit round as Soccer Field/Herz Dom/Eich/NDOT/Boyd Domestic.
The form itself calls this well "Jeppson Domestic," matching this
project's existing "Jeppson Geothermal Well" Location by the same
station-name mapping already on file (`staged_ndep_location_map.csv`).

- **New real sample: 2025-08-27 11:05** -- field pH = 7.17,
  temperature = 26.4 C, specific conductance = 460 uS/cm. Purge volume
  recorded in minutes (10 minutes), not gallons, unlike every other
  domestic-well form this session -- recorded as given.
- No coordinate or real water-level number on this form (residential
  tap, not a monitoring well) -- existing coordinate unchanged.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_jeppson_domestic_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: Rogers Domestic Well added -- completes the 2025-08-27 monitoring/domestic-well round on file so far

User supplied Rogers Domestic's U230 form pair, same 2025-08-27
field-visit round as Soccer Field/Herz Dom/Eich/NDOT/Boyd/Jeppson.

- **New real sample: 2025-08-27 11:05** -- specific conductance =
  482 uS/cm only. This form's own pH and Temperature fields are both
  genuinely "N/A" -- not recorded on the form at all, not a parsing
  gap -- so only conductivity was added.
- No coordinate or water-level number given (residential tap, not a
  monitoring well) -- existing coordinate unchanged.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_rogers_domestic_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: two new injection-side samples (2025-09-30), Galena 1 given a new location, Galena 2 attached to its existing TFT injection location

User supplied two new U230 form pairs, a later round (2025-09-30) than
the 08/04/25 outlet-sampling round, this time describing the
injection side "inside plant" rather than the plant discharge
outlets.

- **Galena 1**: no pre-existing injection-side location existed (only
  "Galena 1 Outlet," the discharge tap sampled 2025-08-04), so a new
  Location was registered -- `Galena 1 Injection Outlet`
  (`location_id 247`, `NDEP_U230_Galena1_Injection`), anchored to the
  Galena 1 `Sampling_Ports` facility centroid (no coordinate on this
  form). New sample, 2025-09-30 16:15: pH 6.24, temperature 43.4 C
  (converted from the form's own 110.2 F -- the first Fahrenheit
  reading this session, everything else so far was Celsius),
  conductivity 3,551 uS/cm.
- **Galena 2**: correctly recognized as the SAME physical point as the
  already-registered `Galena 2 Injection Composite (TFT)`
  (`location_id 245`, from the WETLAB Appendix D reports) -- both
  describe "injection...inside plant"/"downstream of HX in Plant." A
  third real sample was added to that existing location rather than
  creating a duplicate: 2025-09-30 08:30, pH 5.91, temperature 38.3 C
  (converted from 101 F), conductivity 3,300 uS/cm.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_galena1_injection_<timestamp>.sqlite`
  and `..._pre_galena2_injection2_<timestamp>.sqlite`). Views rebuilt,
  QC re-run clean. Still not committed to git.

### Addendum: Galena 3 and SB2 injection-outlet samples added, same 2025-09-30 injection-side round

User supplied U230 form pairs for Galena 3 and SB2's injection side
(same round as Galena 1/2's injection samples above). Neither had a
pre-existing injection-side location (Galena 2 was the only one with
one, from the WETLAB reports), so two new Locations were registered,
same pattern as Galena 1 Injection Outlet: anchored to their
respective Sampling_Ports facility centroids (no coordinate given on
either form).

- **Galena 3 Injection Outlet** (`location_id 248`,
  `NDEP_U230_Galena3_Injection`) -- 2025-09-30 15:55: pH 6.12,
  temperature 37.2 C (converted from the form's 99 F), conductivity
  3,500 uS/cm.
- **SB2 Injection Outlet** (`location_id 249`, `NDEP_U230_SB2_Injection`)
  -- 2025-09-30 16:48: pH 6.32, temperature 22.8 C (converted from
  73 F), conductivity 3,420 uS/cm. Distinct from "SB2 Outlet" (the
  discharge tap sampled 2025-08-04).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_galena3_injection_<timestamp>.sqlite`
  and `..._pre_sb2_injection_<timestamp>.sqlite`). Views rebuilt, QC
  re-run clean. Still not committed to git.

### Addendum: SB3 injection-outlet sample added, completes the 2025-09-30 injection-side round

User supplied the SB3 Outlet U230 form pair's injection side, same
2025-09-30 round as Galena 1/2/3 and SB2's injection samples above.

- **SB3 Injection Outlet** (`location_id 250`, `NDEP_U230_SB3_Injection`,
  new -- no pre-existing injection-side location for SB3, same as
  SB2/Galena 1/3) -- 2025-09-30 17:15: pH 6.06, temperature 39.4 C
  (converted from 103 F), conductivity 3,524 uS/cm. Distinct from "SB3
  Outlet" (the discharge tap sampled 2025-08-04).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_sb3_injection_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: SBHR injection-outlet sample added, same 2025-09-30 injection-side round, large coordinate discrepancy flagged

User supplied the SBHR Outlet U230 form pair's injection side (same
2025-09-30 round as Galena 1/2/3 and SB2/SB3's injection samples
above) -- completing the full five-port injection-side set matching
the 2025-08-04 outlet round.

- **SBHR Injection Outlet** (`location_id 251`,
  `NDEP_U230_SBHR_Injection`, new -- no pre-existing injection-side
  location for SBHR) -- 2025-09-30 09:00: pH 5.98, temperature 38.9 C
  (converted from 102.1 F), conductivity 3,201 uS/cm. Distinct from
  "SBHR Outlet" (the discharge tap sampled 2025-08-04, which itself
  was already flagged with an unusually large ~1,248 m coordinate
  discrepancy).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_sbhr_injection_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean. Still not committed to git.

### Addendum: IW-3/Cox I-1 marked Plugged & Abandoned from the 2025 TFT Report's Table 2

User supplied the same 2025 TFT Report Technical Memorandum's Table 2
("Well Summary During Tracer Flow Testing", tracer test date
2025-07-09) as a clean image, covering 24-5 (production) and 12
injection wells (IW-1 through IW-6, 23-33, 64A-32, 43-33, 21-32,
42A-32, Cox-1). Cross-referenced against `Wells`/`Well_Aliases`:

- **IW-3 (well_id 103) and Cox I-1 (well_id 190, alias `COX-1`)** are
  listed "P&A" (0 flow, 0 wellhead temperature/pressure, not tested) --
  added a real `Well_Work_Events` row for each (`work_type =
  'abandonment'`, `event_date = '2025-07-09'`, `source_document_id`
  NULL since this is an NDEP PRR document, not a `Well_Log_Documents`
  driller's report -- provenance instead recorded in `notes`). Cox I-1
  now correctly shows `display_status = 'plugged_abandoned'` in
  `vw_wells_gis`; IW-3 does not yet (no coordinate on file for it at
  all, so it's outside `vw_wells_gis`'s coordinate-having filter --
  the event itself is recorded and will surface the moment IW-3 gets a
  real coordinate).
- **IW-2 is "Idle"**, a real, different status from P&A -- not
  recorded as a `Well_Work_Events` abandonment (would misrepresent it),
  captured only in its `Wells.notes` entry below.
- **All 13 wells** (including the 11 "Online"/"Normal" ones) got a
  real, appended (never overwritten) `Wells.notes` entry transcribing
  this table's own status/flow-rate/enthalpy-temperature/wellhead-
  temperature/wellhead-pressure/comments for each -- so the table's
  real data isn't only captured for the two P&A wells.
- Applied directly to the real database (backed up first to
  `database/archive/geochem_operational_pre_tft_table2_<timestamp>.sqlite`).
  GIS views/GeoPackage re-exported (`well_work_events` layer 42 -> 43
  rows -- only Cox I-1's new event is currently mappable, per the
  coordinate gap above); QC re-run clean. No git-trackable file
  changed (this was a direct, documented database update, not a new
  script/CSV), so nothing new to commit for this addendum.

This session's file changes are not
  yet committed/pushed to git.

### Addendum: a third real field round (2025-09-15) for Soccer Field and Herz Domestic Well

User supplied two more U230 form pairs -- Soccer Field Monitoring Well
and Herz Domestic Well -- from a THIRD, later field-visit round
(2025-09-15), following the same two locations' 2025-08-27 samples
already on file.

- **New real sample: Soccer Field Monitoring Well, 2025-09-15 09:30**
  -- field pH = 6.94, temperature = 46.0 C (form gives no unit letter;
  assumed Celsius, consistent with this well's own prior 08/27/25
  reading, which was equally unitless), specific conductance =
  2,227 uS/cm (form reads "2.227us"; same comma/decimal-as-thousands-
  separator convention as this well's prior "2.262us" = 2,262 uS/cm
  reading). Real trend: temperature dropped from 50.7 C (08/27) to
  46.0 C (09/15), conductivity dropped slightly (2,262 -> 2,227
  uS/cm) -- a real, modest cooling/dilution signal across the two
  visits, not treated as anomalous.
- **New real sample: Herz Domestic Well, 2025-09-15 09:55** -- field
  pH = 7.39, temperature = 33.3 C (form explicitly labels "33.3 deg
  C"), specific conductance = 1,050 uS/cm (form reads "1.050us"; same
  convention as the prior "1.037us" = 1,037 uS/cm reading). Real,
  small changes from 08/27 (pH 6.91->7.39, temp 33.2->33.3 C, cond
  1,037->1,050 uS/cm) -- broadly stable, consistent with a domestic-
  use well rather than a highly dynamic thermal feature.
- **New real water-level reading for Herz Domestic Well**: this
  form's Facility page gives "Last date well/sample location gauged:
  08/27/25, Depth to water - last event: 57.3'" (matching, not
  contradicting, the 57.3 ft reading already on file for that date)
  and a NEW "Measured Water Level: 57.5'" for this 2025-09-15 visit --
  a real, small ~0.2 ft further decline (56.8 -> 57.3 -> 57.5 ft
  across the three real readings now on file: 06/27, 08/27, 09/15).
  No equivalent water-level section exists on Soccer Field's own form
  (still N/A, same as every prior visit for this well).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_soccerfield_herzdom_0915_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean (2 pre-existing, unrelated PHREEQC
  failures unchanged). Still not committed to git.

### Addendum: "Herz Deep" resolved as a real, distinct monitoring well for the first time; Eich given a real Wells row; same 2025-09-15 field round

User supplied U230 form pairs for "Herz Deep" and "Eich - Monitoring
Well," both from the same 2025-09-15 field-visit round as Soccer
Field/Herz Dom above. "Herz Deep" is a long-standing (Session 3/4)
unresolved NDEP monitoring-station name with no Locations row and no
coordinate found in any NDWR/NBMG source checked -- this is the first
real data on file for it under any source.

- **New Locations row for "Herz Deep"** (`location_id 252`,
  `NDEP_HerzDeep`, coordinate-less/provisional -- this form's own Well
  Location field is blank too, so the coordinate gap remains open) and
  a new Wells row (`well_id 269`, `well_role='monitor'`, real total
  depth 552 ft, 5 in steel casing -- per this session's "it is a well"
  precedent). **New real sample, 2025-09-15 10:10**: field pH = 7.88,
  temperature = 30.1 C, specific conductance = 1,877 uS/cm (form reads
  "1.877us," same convention as every other outlet/well reading this
  session). **New real water-level reading**: measured water level
  61.9 ft (sounding tape) -- the first on file for this well; no prior
  gauging date given (N/A).
- **Eich Well given a real Wells row for the first time**
  (`well_id 270`, linked to the existing `location_id 155`,
  `well_role='monitor'`, total depth 45 ft [estimated], 10 in steel
  casing) -- same precedent as Soccer Field/Herz Deep. **Real, noted-
  not-reconciled discrepancy**: this form's 45 ft matches the NDEP
  permit table's own "Eich (Shallow, 45 ft.)" description already
  flagged in this Location's notes, while the existing NDWR-log-
  derived total depth on file (log 10437) is 100 ft -- left as two
  real, differently-sourced numbers, not merged. **New real sample,
  2025-09-15 10:40**: field pH = 7.49, temperature = 33.2 C, specific
  conductance = 2,144 uS/cm (form reads "2.144us," same convention).
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_herzdeep_eich_0915_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean (same 2 pre-existing, unrelated
  PHREEQC failures). Still not committed to git.

### Addendum: NDOT and Boyd Domestic Well given a second real sample, same 2025-09-15 round -- a real reversal in NDOT's water-level trend

User supplied U230 form pairs for NDOT and Boyd Domestic Well, both
from the same 2025-09-15 field-visit round as Herz Deep/Eich above --
both locations already exist on file with a first real sample from
2025-08-27.

- **New real sample: NDOT, 2025-09-15 10:50** -- field pH = 7.45,
  temperature = 74.5 C (form gives no unit letter; assumed Celsius,
  consistent with this well's own prior 08/27/25 reading of 74.4 C,
  also unitless) -- confirms NDOT is a genuinely, consistently warm
  well rather than a one-off anomalous reading. Specific conductance =
  3,254 uS/cm (form reads "3.254us," same convention used throughout
  this session).
- **Real reversal in NDOT's water-level trend, not a monotonic
  decline like the other wells this session**: this form's facility
  page confirms the prior 08/27/25 gauging (56.6 ft) as its own
  last-gauged value, then gives a NEW measured water level of 55.9 ft
  for this 2025-09-15 visit -- a real ~0.7 ft DECREASE in depth to
  water (i.e., the water level rose), the opposite direction from the
  small declines already seen at Herz Domestic Well this session.
  Recorded as a real, dated `Water_Level_Observations` row, not
  smoothed or flagged as suspect.
- **New real sample: Boyd Domestic Well, 2025-09-15 11:15** -- field
  pH = 7.90, temperature = 23.8 C (form explicitly labels "23.8 deg
  C"), specific conductance = 611 uS/cm (form reads "0.611us," same
  convention). No coordinate or water-level number on this form
  (residential tap, "Domestic water sourced from residential home") --
  existing coordinate unchanged.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_ndot_boyd_0915_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean (same 2 pre-existing, unrelated
  PHREEQC failures). Still not committed to git.

### Addendum: Jeppson Domestic Well and Rogers Domestic Well given a second real sample, same 2025-09-15 round

User supplied U230 form pairs for Jeppson Domestic Well and Rogers
Domestic Well, both from the same 2025-09-15 field-visit round as
Herz Deep/Eich/NDOT/Boyd Domestic above -- both locations already
exist on file with a first real sample from 2025-08-27.

- **New real sample: Jeppson Domestic Well, 2025-09-15 11:30** --
  field pH = 7.57, temperature = 28.1 C (form explicitly labels
  "28.1 deg C"), specific conductance = 480 uS/cm (form reads
  "0.480us," same comma/decimal-as-thousands-separator convention
  used throughout this session). Purge volume recorded in minutes
  (10 minutes), consistent with this well's own prior 08/27/25 form.
  No coordinate or water-level number given (residential tap, "This
  is a domestic water source") -- existing coordinate unchanged.
- **New real sample: Rogers Domestic Well, 2025-09-15 11:45** --
  field pH = 7.65, temperature = 26.8 C (form explicitly labels
  "26.8 deg C"), specific conductance = 478 uS/cm (form reads
  "0.478us," same convention). No coordinate or water-level number
  given (residential tap) -- existing coordinate unchanged. Unlike
  this well's own prior 08/27/25 form (pH and temperature both "N/A"
  and only conductivity recorded), this visit's form has a complete
  set of all three field parameters.
- Applied to the real database (backed up first to
  `database/archive/geochem_operational_pre_jeppson_rogers_0915_<timestamp>.sqlite`).
  Views rebuilt, QC re-run clean (same 2 pre-existing, unrelated
  PHREEQC failures). Still not committed to git.

### Addendum: 42-row OCR batch (pages 55-138) inserted after user review -- real 3-month, 14-site time series now on file

User reviewed/corrected the OCR draft CSV from the prior addendum
(fixed all temperature values, fixed every previously-flagged
"1.xx"-misread pH to its correct "6-8.xx" value, added new real
water-level readings for Herz Dom/Herz Deep/NDOT) and asked for it to
be applied to the database.

- **All 42 rows inserted** (`data_source = 'NDEP_U230_Compiled_OCR'`,
  `Data_Sources.source_id` reused from the existing "Compiled U230
  Field Forms" source): 6 injection-side outlets (Galena 1/2/3, SB2,
  SB3, SBHR) x 3 rounds (10/29, 11/25, 12/10/2025) + 8 monitoring/
  domestic wells (Soccer Field, Herz Dom, Herz Deep, Eich, NDOT, Boyd,
  Jeppson, Rogers) x 3 rounds (10/24, 11/21, 12/12/2025) = 42 real new
  Field_Measurements-bearing samples, extending every one of these 14
  sites' already-on-file 2025-08/09 U230 samples into a real, roughly
  monthly time series spanning September through December 2025.
- **Garbled OCR dates fixed by cross-validating against round-mates**:
  several rows had a clearly-wrong digit (e.g. "44/25/25", "41/21/25",
  "42/12/25", one row even showed the wrong YEAR, "11/21/2024") --
  corrected to the shared round date by matching against the other
  13 sites sampled the same day (not guessed in isolation), since
  every site within a round was visited within minutes to hours of
  each other per the already-established field-visit pattern.
- **Garbled OCR times left NULL rather than guessed** for any row
  where the extracted string wasn't a clean, valid `H:MM` (hour <= 23)
  -- about half of the 42 rows kept a real time, the rest store
  date-only, consistent with how several other NDEP-sourced dates in
  this database already work.
- **One conductivity value flagged, not excluded**: Herz Domestic
  Well's 10/24/2025 reading (9,933 uS/cm) is ~7-9x every other reading
  on file for this well (1,037-1,425 uS/cm across all other rounds
  this session and prior sessions) -- the user's edits fixed this
  round's temperature and pH but didn't touch this specific value.
  Inserted as-is (not silently corrected or dropped) with an explicit
  flag in the `Field_Measurements.instrument` text calling it out as
  very likely an OCR misread, pending a check against the original
  scanned page.
- **9 new `Water_Level_Observations` rows** (Herz Dom well_id 210,
  Herz Deep well_id 269, NDOT well_id 268; 3 rounds each): 57.8/58.5/
  58.2 ft (Herz Dom), 61.2/61.6/61.9 ft (Herz Deep), 56.8/57.2/56.2 ft
  (NDOT) for 10/24, 11/21, 12/12/2025 respectively -- each round's
  facility-page "last gauged"/"depth to water last event" fields
  independently reproduce the prior round's own measured value exactly
  (e.g. Herz Deep's 11/21 form reports "last gauged 10/24, depth 61.2"
  -- matches the 10/24 round's own new 61.2 ft reading), a real,
  internally-consistent cross-validation chain across all three wells
  and all three rounds, not just a single unverified reading per round.
- **Conductivity convention applied per-row, not globally**: the
  6 injection-outlet rows were already OCR'd as full-scale numbers
  (3200-3500 range, e.g. "3440") needing no conversion; the 8 well
  rows were OCR'd in the "X.XXXus" small-decimal form (e.g. "2.187us")
  and converted via this project's established x1000 convention.
  Detected automatically per-row by magnitude (<20 -> multiply), not
  hardcoded by site.
- **A real, substantive pattern across the full 14-site dataset,
  worth noting for the modeling-approach discussion below**: the
  6 injection-side ports consistently read pH 5.8-6.3 (acidic-of-
  neutral) across all 3 new rounds, while every shallow monitoring/
  domestic well consistently reads pH 7.0-8.1 (neutral-to-mildly-
  alkaline) -- a systematic ~1.5-2 pH-unit gap between the injection
  fluid and the shallow groundwater network that holds across every
  round, not just one snapshot.
- Applied to the real `geochem_operational.sqlite` (backed up first to
  `database/archive/geochem_operational_pre_ocr_bulk_insert_<timestamp>.sqlite`).
  Views rebuilt; QC re-run clean (1,600 total samples, up from 1,558;
  same 2 pre-existing, unrelated PHREEQC failures). Still not committed
  to git. The review CSV and its README remain on file at
  `data/derived/u230_ocr_extraction/` as the documented provenance
  trail for this batch.
- **Not done**: the remaining non-well-construction facility-page
  fields (diameter/casing/total depth/non-well-location text) in the
  same CSV were not inserted -- these are mostly unchanged boilerplate
  ("N/A") for already-fully-documented sites and weren't part of the
  user's requested "apply these changes" scope this round.

### Addendum: new figure + manuscript/action-items/talking-points docs built on the real 42-row U230 time series

Follow-up to the 42-row OCR batch addendum above, per explicit user
request to reflect the new data in the thesis proposal, the project's
own documentation, and a standalone PDF for a groundwater-hydrology
advisor meeting.

- **New figure**: `build_u230_timeseries_figure()` added to
  `scripts/analysis/manuscript_figures.R` (now a 3-figure module,
  wired into `build_manuscript_figures()`) -- a 2-panel plot (pH by
  injection-port vs. shallow-well group, pooled across all 3 real
  rounds; and NDOT temperature / Herz Deep conductance trends,
  Sept-Dec 2025), saved to
  `output/figures/manuscript/u230_timeseries.png`. Required adding
  `patchwork` to combine the two ggplot panels (newly installed).
- **`manuscript/04_results.qmd`**: new section, "A real three-month,
  14-site field-parameter time series (Sept-Dec 2025)," presenting the
  new figure and both real patterns (the stable injection-vs-shallow
  pH gap; Herz Deep's rising conductance / NDOT's falling temperature)
  in prose, with the one flagged Herz Dom conductivity outlier
  explicitly excluded from the characterization.
- **`manuscript/05_discussion_and_future_work.qmd`**: new short
  section, "What the new three-month field-parameter time series
  implies for modeling choice," framing the pH gap as favoring a
  reactive-transport read over conservative mixing (at least for pH),
  and the two wells' uncorrelated trends as a caution against treating
  any single field parameter as a universal thermal-fraction proxy --
  explicitly flagged as discussion points, not resolved findings.
- **`manuscript/README.md`**: "Honest status" section updated
  (2026-10-01) to record the third figure and both new chapter
  sections. Edited via the established `readLines()`/`writeLines()`
  round-trip (CRLF file, `edit` tool's exact-string matching failed
  against it, same recurring caveat as many prior sessions).
- **`docs/action_items_for_user.md`**: item 1's "chemistry for the
  standing monitoring network" bullet annotated as partially
  addressed (real field parameters now exist for these 7 wells
  through 12/12/2025, but lab chemistry/chloride is still the real
  gap); new item 4b added specifically flagging the Herz Dom
  conductivity outlier (9,933 uS/cm, ~7-9x this well's established
  range) for a 2-minute check against the original scanned page next
  time it's open.
- **New standalone document**: `docs/outreach/professor_talking_points.qmd`
  (+ rendered `professor_talking_points.pdf`, 4 pages) -- written for a
  15-20 minute spoken conversation with the user's groundwater
  hydrology advisor, not a thesis excerpt: why the new dataset matters,
  the same 2-panel figure, the discharge-estimate long-run context (27-
  59 L/s now vs. 60-90 L/s 2008-2016 vs. >1,000 L/s in the 1950s-60s,
  per White 1968/Sorey & Spielman/this project's own poster), four
  direct discussion questions (reactive transport vs. mixing; how to
  read two wells trending in uncorrelated directions; what first
  modeling step fits the current real water-level data density; how
  this bears on prioritizing the Cl-conductivity calibration field
  season), the same outlier-value transparency note, and a one-
  paragraph spoken summary for if time is short. Mirrors
  `docs/outreach/ndep_data_request.qmd`/`ormat_data_request.qmd`'s
  existing pattern (Quarto -> PDF, `format: pdf`, no toc/section
  numbers). **Real bug hit and fixed while rendering**: the same
  `knitr::include_graphics()`-mishandles-a-pinned-`root.dir` issue
  already flagged for `notebooks/07`/`00_full_report.qmd` in Session
  34 recurred here -- fixed the same way, bypassing
  `include_graphics()` with a `knitr::asis_output()`-emitted raw
  markdown image tag built from `normalizePath(getwd())` at execution
  time.
- **Verified**: both manuscript chapters (`04_results.qmd`,
  `05_discussion_and_future_work.qmd`) re-rendered to HTML cleanly
  with the new sections/figure; `professor_talking_points.pdf`
  rendered cleanly and was visually spot-checked (title page +
  figure page) via `pdftools::pdf_convert()` + the `read` image tool,
  not just assumed correct from the render log.
- **Not done**: no attempt to regenerate `00_thesis_proposal.qmd`'s
  own combined PDF in this pass (the two edited chapters were each
  verified standalone only); this session's file changes are not yet
  committed/pushed to git.

## Session 43 (2026-10-04): injection pressure/rate history from NDEP UIC Temporary Permit UNEV2007204T2025-1

User supplied a new NDEP UIC Temporary Permit (UNEV2007204T2025-1,
issued 2025-05-30, authorizing a field-wide injection-rate-limit
increase from 49,500 to 55,000 gpm for `IW-1`, `IW-4`, `IW-5`, `IW-6`,
`21-32`, `42A-32`, `64A-32`) and raised a substantial research
direction: whether subsurface pressure/chemistry changes from
geothermal operations correlated with, and may have contributed to,
the hydrothermal changes preceding the Lower Sinter Terrace eruption.

- **New `Injection_Operating_History` table**
  (`database/schema/20_injection_operations_schema.R`, sourced after
  01-19, both at initial connection and in the DEMO reset block) --
  long-format (well, parameter [`pressure_psig`/`rate_gpm`],
  metric_type, value, document_name, document_date, permit_number,
  notes), one row per transcribed value per document, so future NDEP
  permits/reports with the same table structure accumulate as
  additional dated snapshots rather than requiring a schema change.
- **New source CSV**: `data/raw/ndep/injection_pressure_rate_history.csv`
  -- Tables B (wellhead pressure: max allowable / historic peak /
  current / newly authorized, psig) and C (injection rate: permitted
  limit / max flow at allowable pressure / flow at full production /
  change authorized, gpm) transcribed in full for all 12 named
  injection wells plus the field-wide 55,000 gpm combined limit.
  Ranges given in the source (e.g. "4,250-4,700 gpm") are stored as a
  midpoint `value` plus explicit `value_min`/`value_max` columns, not
  silently collapsed. Two real transcription notes flagged, not
  silently resolved: `23-33`'s current pressure (135 psig) exceeds its
  own newly-authorized limit (120 psig) per the permit's own table
  (recorded as-given); Table C's "14A-22" row is almost certainly a
  typo for `14A-33` (matches Table B's own row and the well's known
  production-well status), noted but not silently renamed in the raw
  CSV.
- **New ingest script**: `scripts/ingest/ingest_injection_operating_history.R`
  / `ingest_injection_operating_history(con)` -- idempotent on
  `(well_name, parameter, metric_type, document_date, document_name)`;
  resolves `well_id` via exact `Wells.well_name` match on
  `canonical_well_name`, falling back to `Well_Aliases`, left `NULL`
  (never guessed) when unresolved (e.g. `TOTAL`).
- **New figure/summary script**: `scripts/analysis/injection_pressure_plot.R`
  / `build_injection_pressure_plot(con)` -- a historic-peak/current/
  newly-authorized grouped bar chart for the most recent document on
  file (`output/figures/injection_operations/injection_pressure_by_well.png`)
  plus tidy wide-format summary CSVs
  (`data/derived/injection_operations/injection_pressure_summary.csv`,
  `injection_rate_summary.csv`).
- **Wired into `run_pipeline.R`** as `RUN_INGEST$injection_operating_history`
  (`TRUE` in profiles 1/2, `FALSE` in 3), calling both the ingest and
  the plot/summary builder in one step. **Two real CRLF-editing
  corruptions hit and fixed while wiring this in** (same recurring
  class of issue flagged in many prior sessions for this file, but
  unusually bad this time -- two separate `edit` calls each silently
  spliced into the wrong/overlapping text): one merged the DEMO-reset
  block's `17_formation_unit_schema.R`/`18_logger_uncertainty_schema.R`
  source lines into a malformed `}ource(...)` token; the other left a
  duplicated, malformed `})source("scripts/ingest/ingest_ndom_wells.R")`
  tail after the new `injection_operating_history` run_step block.
  Both fixed via a direct `readLines()`/`writeLines(sep="\n")`
  round-trip rather than further `edit` attempts, then verified with
  `parse()` and a `grep -U $'\r\r'` check (0 matches).
- **Applied and verified against the real `geochem_operational.sqlite`**
  (no backup needed -- pure additive insert into a brand-new table, no
  existing data touched): 71 new rows inserted, idempotent re-run
  confirmed (0 new rows), figure and summary CSVs generated and
  visually confirmed correct.
- **The user's broader research question is documented, not
  implemented.** Added as a new item 8 in
  `docs/action_items_for_user.md`, quoting the full proposed
  methodology (master monthly timeline; pressure-driven vs.
  fluid-migration hypotheses distinguished via conservative Cl/B,
  Na/Cl, Li/Cl, SiO2/Cl ratios; cross-correlation/lag analysis; PCA on
  chemistry; a null-model check against pre-eruption periods with no
  eruption) -- flagged as a substantial, multi-session analysis
  project in its own right, not built this session. This table is
  explicitly a **one-permit snapshot today**; it becomes a real
  multi-document time series only once more NDEP permits/annual
  reports are transcribed into the same CSV.
- **Not done this session**: no master timeline, cross-correlation,
  tracer-ratio-stability, PCA, or null-model analysis was built --
  only the concrete, bounded deliverable (store + visualize this one
  document's pressure/rate table) was completed, per this project's
  scope-discipline convention for a documentation-adjacent request.
  `data/raw/ndep/injection_pressure_rate_history.csv` is untracked
  (gitignored `data/raw/`) and will need the usual `git add -f`
  treatment alongside the other new/modified files from this session.

## Session 43 continued (2026-10-04): corrections, Lindsey (2026) timeline, tracer ratios, master-timeline design

Follow-up to the same session's `Injection_Operating_History` work,
executed via an approved Plan-mode plan
(`.posit/assistant/plans/2026-10-04-0210-plan.md`), per direct user
corrections and three follow-on requests.

- **Two real data corrections, user-caught**: `14A-22` was previously
  (incorrectly) assumed to be an OCR/transcription typo for `14A-33`
  (Session 43's first pass) -- the user confirmed it's a real, distinct
  well, and both `14A-22` and `14A-33` are currently production wells,
  not injection. Fixed: `14A-22` registered as its own provisional
  `Wells` row (`well_id=271`, `well_role='production'`), the "typo"
  notes removed from both CSV rows and replaced with the user's
  correction. `23-33`'s current pressure (135 psig) already exceeding
  its own newly-authorized limit (120 psig) is now a dedicated,
  explicitly flagged `status = "exceeds_new_authorized_limit"` row
  (previously only in free-text notes) -- visible in the CSV, the
  pivoted summary table (as its own split row, same pattern as the
  pre-existing `43-33`/`not_provided` split), and the figure's caption
  (`build_injection_pressure_plot()` now dynamically lists any
  exceeding well). Every row with a real reported numeric value
  (previously `status = NA`) now reads `status = "injection_well"`,
  consistent with the user's request to label active injection wells
  explicitly rather than leaving the column blank. The entire
  document's 71 rows were deleted and re-ingested from the corrected
  CSV (not just appended) since well identities/statuses changed, not
  just new rows.
- **Real eruption timeline extracted from Lindsey et al. (2026)**,
  read directly via `pdftotext` (not reconstructed from memory or the
  existing website Timeline page without re-verifying):
  `data/raw/historical/lindsey2026_eruption_timeline.csv` -- 2022
  renewed-activity onset (steaming ground, water reappearing along
  fractures), 2023 diffuse-steaming expansion across the lower sinter
  terrace, 2024 shift to discrete seeps/vents (first shallow boiling),
  early-2025 vents becoming more energetic, the 2025-06-03 geyser-like
  eruption (per the abstract; body text says "mid-June 2025" and
  confirms the pipe was capped shortly after with discharge shifting
  laterally rather than ceasing -- consistent with, not contradicting,
  Session 13's earlier reading of this same point), the June 2025 NBMG
  monitoring-program start, and the two calibrated nighttime
  thermal-drone surveys (2025-07-07/08, 2025-10-01). Stored with a
  `date_precision` column (`year`/`approximate`/`month`/`day`/
  `day_range`) since several of these are deliberately not
  day-precision in the source text -- not fabricated to look more
  precise than the paper states.
- **Conservative tracer ratios (Cl/B, Na/Cl, Li/Cl, SiO2/Cl) built**:
  `scripts/analysis/conservative_tracer_ratios.R` /
  `compute_tracer_ratios(con)`. Per the plan's user-approved default,
  includes both the curated thermal end-member set (Sorey & Colvard
  1992 + FIELD, excluding Cox/SBRR/SBBV -- the same scoping already
  established in notebook 07's Cl/B t-test) and background/domestic
  samples, labeled via `sample_group` rather than excluding either.
  Output: `data/derived/tracer_ratios/tracer_ratios_by_site.csv` (1455
  sample rows, 16 thermal end-member) and a log-scale, faceted figure
  (`output/figures/tracer_ratios/tracer_ratios_by_site.png`).
  **Real bug hit and fixed while building this**: a first-draft
  Excel-serial-day date-parsing fallback produced nonsense dates (e.g.
  year 1539981) for several `collection_time` values that are actually
  stored as Unix-epoch *seconds*, not days -- the same class of
  dual-epoch issue already flagged project-wide for
  `Sampling_Events.date`/`.collection_time` in earlier sessions. Fixed
  by reusing notebook 07's own already-proven `.parse_any_date()`
  logic verbatim (tries Unix-epoch-seconds via `as.POSIXct`, then
  `MM/DD/YYYY H:MM`, then ISO) rather than inventing a new parser.
  **Real, if small-n, observation**: the 16 thermal end-member points'
  Cl/B (~13-17) and Na/Cl (~0.7-0.8) ratios sit in a visually tight
  band across the full 1950-2026 span on file, while the much larger
  background/other population is far noisier -- consistent with (not
  proof of) a largely stable thermal source composition. Framed
  explicitly as a stability check, not a conclusion about the eruption.
- **Master-monthly-timeline project scoped as a design document**
  (per the plan's Phase 4, design-only), added to
  `docs/action_items_for_user.md` item 8: a table mapping each proposed
  indicator (injection pressure/rate, production, water levels,
  chemistry/tracer-ratios, conductivity, surface-observation/eruption-
  precursor dates) to its real source table and current data-coverage
  status, a proposed `build_monthly_indicator_timeline(con, start,
  end)` function signature for a future session to implement directly,
  and an explicit, honestly-stated gap: the window with genuinely dense
  multi-indicator coverage on file today is *after* the 2025-06-03
  eruption (conductivity loggers from 2026-07-15, the U230
  field-parameter rounds, this one injection permit), not the
  2022-2025 pre-eruption buildup Lindsey et al. (2026) describes --
  almost no subsurface monitoring data (injection history, water
  levels, chemistry) exists for that earlier window yet. Stated
  up front so a future cross-correlation/lag-analysis attempt doesn't
  get built against data that can't actually answer the "what led up
  to it" question yet.
- **Workflow for adding more NDEP permits documented** (no new code):
  a 3-step note in `docs/action_items_for_user.md` (transcribe into the
  same CSV -> re-run `ingest_injection_operating_history(con)` ->
  re-run `build_injection_pressure_plot(con)`), plus a flagged concrete
  follow-up (extend the bar-chart figure to a line-over-time view per
  well once a second real `document_date` exists to compare against).
- **Applied to the real `geochem_operational.sqlite`** (no backup
  needed -- pure correction/re-ingest of the brand-new,
  no-other-dependents `Injection_Operating_History` table from Session
  43's first pass): 71 old rows deleted, 71 corrected rows re-inserted,
  new `Wells` row for `14A-22`, figure and summary CSVs regenerated and
  visually confirmed.
- **CRLF/exact-match editing note**: `scripts/analysis/
  injection_pressure_plot.R` and `scripts/analysis/
  conservative_tracer_ratios.R` are both brand-new, LF-only files
  (confirmed via `cat -A`) that nonetheless repeatedly rejected
  multi-line `edit` tool calls with an exact, byte-verified
  old_string match -- a new instance of the same class of mystery
  exact-match failure documented for CRLF files in many prior
  sessions, this time on files with no CRLF at all. Worked around each
  time with a small standalone R script
  (`readLines()`/`grep()`-anchored splice/`writeLines(sep="\n")`) run
  via `Rscript`, then deleted -- worth trying this approach
  immediately (rather than retrying `edit`) the next time a edit call
  mysteriously fails against a verified-correct string, regardless of
  the file's line-ending status.
- **Not done this session**: no master timeline actually computed, no
  cross-correlation/lag analysis, PCA, or null-model testing (Phase 4
  was design-only, per the plan); no additional NDEP permits
  transcribed (none supplied this session); `data/raw/ndep/
  injection_pressure_rate_history.csv`,
  `data/raw/historical/lindsey2026_eruption_timeline.csv` are
  untracked (gitignored `data/raw/`) and need the usual `git add -f`
  treatment.

## Session 43 continued (2026-10-04, part 3): Well_Production_History, thermal-drift flagging, build_monthly_indicator_timeline()

Follow-up to the corrections/Lindsey-timeline/tracer-ratio work above,
via an approved Plan-mode plan
(`.posit/assistant/plans/2026-10-04-0210-plan.md`), building the three
items flagged as "not yet built" in that same turn.

- **`Well_Production_History` built** -- new
  `database/schema/21_well_production_history_schema.R` (long format,
  mirrors `Injection_Operating_History`'s shape: `well_id`, `well_name`,
  `well_type`, `status`, `parameter` IN
  `('flow','enthalpy_temperature_f','wellhead_temperature_f',
  'wellhead_pressure_psig')`, `value`, `unit`, `comment`,
  `document_name`, `document_date`) + new
  `scripts/ingest/extract_well_production_history.R` /
  `extract_well_production_history(con)`. **Confirmed this is a
  structured distillation of already-transcribed data, not a new
  document read**: 13 `Wells` rows (`45-28`, `35-28`, `46-28`, `24-5`,
  `IW-6`, `IW-2`, `IW-3`, `23-33RD`, `43-33`, `42A-32`, `21-32`,
  `64A-32`, `Cox I-1`) already carry one bracketed
  `[<document>, Table 2: Well Summary During Tracer Flow Testing,
  tracer test date <date>.] Well '<name>' (<type>): status <status>,
  flow <value> <unit>, enthalpy temperature <NA|value> F, wellhead
  temperature <value> F, wellhead pressure <value> psig -- '<comment>'.`
  entry per TFT report document (2025-07-09, 2026-04-07) in their
  `notes`, per Session 42's own addenda. A single regex
  (`gregexpr`/`regexec`) extracts every match per row; `well_id` is
  taken directly from the `Wells` row being scanned rather than
  re-resolved by name, which sidesteps the `23-33` (bracket text) vs.
  `23-33RD` (canonical `well_name`) naming mismatch entirely. Any
  `Wells.notes` value that mentions "Table 2: Well Summary During
  Tracer Flow Testing" but fails to fully match the regex triggers a
  warning rather than silently vanishing. Idempotent on `(well_id,
  parameter, document_date, document_name)`. Wired into
  `run_pipeline.R` as `RUN_ANALYSIS$well_production_history` (default
  `FALSE`, consistent with every other flag in that list). **Real
  result**: exactly 104 rows (13 wells x 2 documents x 4 parameters,
  including real `NA` enthalpy-temperature values for every injection
  well except none -- those are genuinely not reported for injection
  wells in this source). Flow units correctly kept as-reported, not
  normalized (`gpm` for injection wells, `kph` for the one production
  well, `24-5`).
- **Thermal-drift flagging added to
  `scripts/analysis/conservative_tracer_ratios.R`**
  (`flag_thermal_drift()`, no new file): for every
  `background_or_other` feature/ratio with >= 3 finite observations
  spanning >= 180 days, fits `lm(log10(value) ~ date)`, and flags
  `drifting_toward_thermal` when the fitted distance to the thermal-
  endmember median (on a log scale, since these ratios span orders of
  magnitude) decreases from the earliest to latest observed date AND
  the slope's p-value < 0.1 -- a deliberately loose threshold, stated
  explicitly as a screening step for human review, not a confirmatory
  test. Writes `data/derived/tracer_ratios/thermal_drift_flags.csv`
  every run (even when 0 rows are flagged, so a null result is visible,
  not silent). **Real result**: 94 feature/ratio combinations
  screened, 16 flagged -- several are geochemically sensible rather
  than noise, e.g. "Brown's School Geothermal Well" (Cl/B, n=112,
  p=2.3e-9) and "Curti Barn Well (geothermal)" (Cl/B, n=36, p=6.2e-6)
  are themselves geothermal-influenced wells (per their own names),
  just outside the curated `thermal_endmember` scoping used for the
  Sorey & Colvard/FIELD comparison -- a real, plausible signal, not an
  artifact. "Steamboat Creek @ Rhodes Road" (Cl_B and Na_Cl, n=24/62,
  p<1.2e-5) also flags, consistent with it being SBRR, a known
  thermally-influenced creek station. Figure extended with black-
  outlined/yellow-filled points, connecting lines, and `ggrepel`
  labels for the top 8 flagged feature/ratio pairs by significance
  (labeling all 16 made the figure unreadable -- full list stays in
  the CSV). New package used: `ggrepel` (already installed).
- **`build_monthly_indicator_timeline()` built**
  (`scripts/analysis/monthly_indicator_timeline.R`, new file) --
  default `start = "2025-01-01"`, `end = Sys.Date()`, per the explicit
  "start with whatever indicators have real post-eruption coverage"
  instruction (not the full 2020-present range the original design
  sketch described, since that would be mostly empty per the
  already-documented gap). Six indicator helpers
  (`.monthly_injection_pressure`, `.monthly_well_production`,
  `.monthly_conductivity`, `.monthly_field_chemistry`,
  `.monthly_tracer_ratios`, `.monthly_water_levels`), each querying
  its own real source table/view and aggregating to
  `(month, indicator, metric, site, value, n)`, `dplyr::bind_rows()`'d
  into one long table. **Real bug hit and fixed**: a first attempt at
  parsing `Field_Measurements`-joined `collection_time` with a plain
  `as.Date(x, format=...)` + `coalesce()` fallback errored outright on
  the same mixed-format (`MM/DD/YYYY H:MM` vs. Unix-epoch-seconds)
  issue already fixed earlier this session in
  `conservative_tracer_ratios.R` -- fixed by reusing
  `.parse_any_date_ratios()` directly instead of writing a second,
  slightly-different parser. **Real, second bug/design issue hit and
  fixed**: the first build's `field_chemistry` panel legend had ~150+
  entries, dominated by single-visit `SBO_000xx` steaming-ground
  photo-survey points (session 13's field-observation pipeline, one or
  two temperature readings each, not repeat monitoring) -- these are a
  structurally different kind of data from the real named monitoring
  wells/outlets and made the figure illegible. Fixed by excluding
  `l.name GLOB 'SBO_*'` from that query (GLOB used instead of
  LIKE+ESCAPE specifically because SQLite's LIKE treats `_` as a
  single-character wildcard, which would have matched far more than
  intended -- GLOB treats `_` as a literal character), leaving 29 real
  named sites in that panel's legend -- still sizeable but legitimate,
  not a bug. **Real coverage confirmed across all 6 indicators** for
  2025-01-01 through today: injection_pressure (1 month, the one
  permit on file), well_production (2 months, the two TFT report
  dates), conductivity (2 months, 2026-07/08), field_chemistry (8
  months, 2025-07 through 2026-05, the real U230 monitoring rounds),
  tracer_ratios (4 months), water_level (12 months, 2025-01 through
  2025-12 -- Herz Dom/Deep, NDOT, STMGID MW3/MW10). Figure: faceted by
  indicator, 2025-06-03 eruption marked with a dashed reference line on
  every panel (sourced from this session's own
  `lindsey2026_eruption_timeline.csv`), colored by `site`. **Explicitly
  does NOT include any cross-correlation, lag analysis, PCA, or
  null-model testing** -- assembly and visualization only, exactly the
  first phase of the original design sketch; the function's own header
  comment states this as the next, separate, not-yet-built step. Not
  wired into `run_pipeline.R` (standalone/manually-invoked for now,
  since its indicator scope may still change based on review).
- **`docs/action_items_for_user.md` item 8 updated**: a new "all three
  follow-ons built" subsection records what shipped (with real numbers
  -- 104 rows, 16 flagged, 6-indicator coverage), and the original
  design-sketch table is kept, explicitly marked "superseded by the
  build above, kept for reference" rather than deleted.
- **CRLF/exact-match editing note (same pattern as earlier this
  session)**: every new/modified file this turn (`run_pipeline.R`'s
  two schema-source-line insertions, `conservative_tracer_ratios.R`'s
  `geom_line()`/caption/top-8-cap edits, `monthly_indicator_timeline.R`'s
  date-parser and SQL-filter fixes) hit the same mystery `edit`-tool
  exact-match failures documented earlier this session, worked around
  every time with a small standalone `Rscript`-run splice script
  (`readLines()`/`grep()`-anchored/`writeLines(sep="\n")`), deleted
  after use. Also hit one R-string-escaping-inside-SQL-string trap
  while writing the `GLOB` fix (an `AND l.name NOT LIKE "SBO\_%" ESCAPE
  "\\"` attempt failed to parse -- `\_` is not a valid R string escape
  -- before landing on the simpler, escape-free `GLOB 'SBO_*'`
  alternative).
- **Applied and verified against the real `geochem_operational.sqlite`**
  (no backup needed for `Well_Production_History` -- purely additive,
  derived from existing `Wells.notes` text, no existing rows touched):
  104 rows inserted, idempotent re-run confirmed (0 new rows). All
  three figures regenerated and visually confirmed.
- **Not done this turn**: no cross-correlation/lag/PCA/null-model
  analysis (explicitly out of scope, per the plan's own phasing); no
  new NDEP/TFT documents read; `RUN_ANALYSIS$well_production_history`
  left default `FALSE` (consistent with every other flag in that
  list, run manually this session); this session's file changes are
  not yet committed/pushed to git.

## Session 43 continued (2026-10-04, part 4): monthly indicator timeline split into one figure per indicator

Direct user feedback: the single combined faceted
`monthly_indicator_timeline.png` (6 indicators in one 2-column facet
grid, colored by `site`) "doesn't make any sense and has too much
information" -- confirmed by re-inspection: the `field_chemistry`
panel alone had a 29-entry legend bleeding into the other panels'
reading, and very different value scales (psig vs. uS/cm vs. ft vs.
unitless ratios) made shared-figure comparison meaningless anyway. The
separately-reviewed `injection_pressure_by_well.png` (Session 43,
part 1) was confirmed good and left untouched.

- **`build_monthly_indicator_timeline()` rewritten to save one PNG per
  indicator** instead of one combined faceted figure:
  `monthly_indicator_timeline_<indicator>.png` x6
  (`injection_pressure`, `well_production`, `conductivity`,
  `field_chemistry`, `tracer_ratios`, `water_level`) in the same
  `output/figures/monthly_indicator_timeline/` directory. Each
  indicator with more than one `metric` (e.g. `field_chemistry`'s
  pH/temperature/conductivity, `well_production`'s flow/pressure) is
  sub-faceted by metric *within its own figure* (`ncol = 1`) so
  wildly different scales never share one y-axis. Indicators with more
  than 15 distinct `site` values (`field_chemistry`'s 29 real named
  wells/outlets) drop the legend entirely (color still shown, but an
  unreadable 29-entry legend box is suppressed) -- full site detail
  stays in the CSV. `invisible(list(timeline=, coverage=, plots=))` now
  returns a **named list of plots** (one per indicator) instead of a
  single `plot`.
- **Real, independent bug caught while rebuilding `well_production`**:
  its `metric` label read `"wellhead_pressure_psig_psig"` (a
  literal-suffix duplication -- `parameter` was already
  `"wellhead_pressure_psig"`, then `"_", unit` ("psig") was appended
  again). Fixed with `ifelse(endsWith(parameter, paste0("_", unit)),
  parameter, paste0(parameter, "_", unit))` -- first attempt used
  `grepl(unit, parameter, ...)`, which warned/silently used only the
  first element since `grepl()`'s pattern argument isn't vectorized
  over both sides the way `endsWith()` is; fixed before relying on it.
- Verified visually (all 6 regenerated PNGs read directly): each
  figure is now self-contained and readable at a glance --
  `field_chemistry` (3 metrics x real monitoring-well time series,
  July 2025-May 2026, no legend clutter), `water_level` (5 real wells,
  clean 5-entry legend, STMGID MW10/MW3's near-flat continuous records
  clearly distinct from the three U230-round wells' shorter real
  series), `well_production` (2 real TFT-report dates, corrected
  3-metric labels), `tracer_ratios` (the real Cl/B spike and Na/Cl
  dip/recovery pattern both legible), `injection_pressure` and
  `conductivity` (simple single-series/few-series panels, unaffected
  by the split other than now being standalone).
- **Applied directly against the real `geochem_operational.sqlite`**
  (read-only analysis function, no schema/data changes): re-ran
  `build_monthly_indicator_timeline(con)` twice (once to catch the
  `endsWith` fix's own bug, once clean) -- final run produced 0
  warnings.
- Not done this turn: `docs/action_items_for_user.md`'s description of
  this function still describes "a faceted figure" in the singular;
  not updated this turn since the per-indicator split is a
  presentation detail, not a change to what data is covered -- worth a
  quick wording pass next time that file is touched for another reason.

## Session 43 continued (2026-10-04, part 5): readable group names, real captions/legends on every figure, water_level split reviewed and kept

Direct follow-up to the per-indicator figure split, per explicit user
feedback: rename the "background_or_other" group to something that
says what it actually is, give every figure a real legend plus a
short title/caption, review whether `water_level`'s two well
populations belong in separate figures, add a CSV-pointer caption to
`field_chemistry`, and define `field_mean`.

- **`sample_group` renamed for display via a new `sample_group_label`
  column** (`scripts/analysis/conservative_tracer_ratios.R`) --
  `"thermal_endmember"` -> "Thermal end-member (Sorey & Colvard 1992 +
  FIELD)", `"background_or_other"` -> "Background / non-thermal (NDEP,
  domestic wells, creeks)". The short internal code values
  (`sample_group`) are kept unchanged for filtering logic
  (`flag_thermal_drift()`, the thermal-endmember scoping) -- only the
  plot-facing label changed, in both `tracer_ratios_by_site.png`'s own
  legend and the `tracer_ratios` panel of the monthly timeline (which
  now colors by `sample_group_label` via `.monthly_tracer_ratios()`).
- **`field_mean` defined once, referenced everywhere it's used**: a
  new `.FIELD_MEAN_NOTE` constant
  ("'field_mean' = the simple average across every well reporting a
  value for that document date (not flow- or production-weighted)")
  is included in both `injection_pressure`'s and `well_production`'s
  figure captions.
- **Every figure now has a real legend, a wrapped title/subtitle, and
  a short (1-3 sentence) caption** describing what's shown, its real
  data source, and (for `field_chemistry`) a pointer to the full CSV
  since its legend is the one deliberately suppressed (29 real sites
  -- confirmed via testing that even a 3-column legend at that
  cardinality was unreadable, unlike every other indicator). A new
  `.FIGURE_META` list centralizes title+caption text per indicator
  (and per water-level subgroup, see below) instead of scattering
  strings through the plotting code. **Real bug hit and fixed**: long
  captions/subtitles were silently clipped at the figure's right edge
  (ggplot does not auto-wrap `labs()` text) -- fixed with a `strwrap()`
  -based `.wrap_text()` helper applied to every subtitle/caption in
  both `monthly_indicator_timeline.R` and
  `conservative_tracer_ratios.R`, plus `plot.caption =
  element_text(hjust = 0)` so multi-line captions left-align instead
  of centering.
- **`water_level` reviewed and confirmed worth splitting**, per the
  explicit follow-up request: STMGID MW3/MW10 (continuous since
  2023-2024, in the wider South Truckee Meadows basin, not inside the
  Steamboat field) and the three real 2025 U230-round wells (Herz
  Domestic, Herz Deep, NDOT -- short series, genuinely field-local)
  differ enough in both time span and geographic relevance that one
  combined figure buried the field-specific signal under STMGID's much
  longer flat lines. Split into two figures
  (`monthly_indicator_timeline_water_level_stmgid_regional.png`,
  `monthly_indicator_timeline_water_level_u230_field_wells.png`) via a
  new `.WATER_LEVEL_GROUPS` list and a `.build_one_figure()` helper
  called once per subgroup -- the underlying CSV still has one
  `"water_level"` indicator value (no schema/column change, just a
  presentation split). **Real, newly-visible pattern in the split-out
  figure**: all three U230-round wells (Herz Deep, Herz Domestic,
  NDOT) show the same small, real seasonal decline in water level
  (depth-to-water increasing, i.e. the water table dropping) through
  2025 -- invisible in the combined figure, where STMGID's near-flat
  300+ ft lines compressed the 55-62 ft y-axis range into a sliver.
- **Verified against the real `geochem_operational.sqlite`** (no
  database changes -- pure presentation/plotting fix, read-only
  analysis functions): re-ran `build_monthly_indicator_timeline(con)`
  twice (once catching a transient `ggsave`/`agg` write failure caused
  by stale files left over from the prior turn's figure inspection,
  resolved by clearing `output/figures/monthly_indicator_timeline/`
  and `output/figures/tracer_ratios/` before the final clean run) --
  final run produced 8 total figures (7 monthly-indicator + 1 tracer-
  ratio detail figure) with 0 warnings, each visually confirmed
  readable (title, wrapped subtitle/caption, legend with real labels).
- **CRLF/exact-match editing note (same recurring pattern)**: the
  `edit` tool's exact-string matching again failed unpredictably
  against `conservative_tracer_ratios.R` (an LF-only file) for the
  caption/subtitle wrapping change; worked around with the same
  `readLines()`/`grep()`-anchored splice via a standalone `Rscript`,
  deleted after use -- now a well-established fallback for this
  project whenever `edit` mysteriously rejects a byte-verified-correct
  `old_string`.
- **Not done this turn**: no new data, schema, or ingestion changes;
  `docs/action_items_for_user.md`'s item 8 write-up was not updated
  with these presentation-only figure changes (the data/coverage
  description there is unaffected); this session's file changes are
  not yet committed/pushed to git.

## Session 43 continued (2026-10-04, part 6): real SBRR/SBGG conductivity labels, water-level correlation investigation

Two direct user follow-ups: rename the generic conductivity logger
labels, and investigate whether the newly-split field-well water-level
decline (Herz Domestic/Herz Deep/NDOT) correlates with the STMGID
regional trend or is locally distinct.

- **Conductivity logger labels fixed**:
  `.monthly_conductivity()` (`scripts/analysis/monthly_indicator_timeline.R`)
  now maps each logger's real `role` (`upstream_control`/`downstream`,
  from `Conductivity_Loggers`) to its real station name --
  `"SBRR (Rhodes Road, upstream control)"` / `"SBGG (Geiger Grade,
  downstream)"` -- instead of the generic `logger_name` ("Conductivity
  Logger 1"/"2"). Mapped by role rather than hardcoded `logger_id`, so
  it stays correct if loggers are ever swapped/replaced (as already
  happened once in this project's history, per Session on
  2026-09-05's SBRR/SBGG serial-swap correction). Confirmed against
  real serials: `22575724` (role `upstream_control`) = SBRR, `22575725`
  (role `downstream`) = SBGG -- matches the existing project
  convention exactly. Regenerated figure confirmed: SBGG (downstream)
  reads consistently higher EC (~1040-1150 uS/cm) than SBRR (upstream,
  ~330-365 uS/cm), as expected.
- **Real water-level correlation investigation**
  (`scripts/analysis/water_level_correlation_check.R`,
  `check_water_level_correlation(con)`): restricted to the real
  overlapping window (2025-06 through 2025-12, the only months both
  populations have data), computed a linear trend (ft/month) and
  pairwise Pearson correlations between each of the three field wells
  and each of the two STMGID wells. **Real, substantive result**: the
  field wells are NOT simply "locally distinct" from the regional
  signal -- **Herz Domestic Well correlates strongly and
  significantly with STMGID MW3** (r=0.94, p=0.005, n=6) in both
  timing and direction, while showing **no significant relationship
  with STMGID MW10** (r=-0.57, p=0.23, n=6). NDOT shows the same
  pattern more weakly (r=0.75 vs. MW3, p=0.089, marginal; r=-0.21 vs.
  MW10, n.s.). Herz Deep's n=4 points is too short to read with any
  confidence (r~0 vs. MW3, r=0.31 vs. MW10, both n.s.). **Trend
  magnitudes**: Herz Domestic (+0.27 ft/month) and NDOT (+0.24
  ft/month) are declining faster than STMGID MW3's own regional trend
  (+0.16 ft/month) over the same window, while STMGID MW10 shows
  essentially no trend at all (-0.02 ft/month) -- so the real picture
  is a **partial regional connection** (shared timing/direction with
  MW3, consistent with a common seasonal recharge/pumping driver in
  the shallower part of the basin) **plus an additional, faster local
  component** at the field wells, not a purely local or purely
  regional signal. Consistent with, and not contradicting, the
  already-documented physical distinction between MW3 (100 ft
  screened interval, 186-286 ft) and MW10 (480 ft screened interval,
  220-700 ft) from the barometric-efficiency work -- MW3's shallower
  completion is the more plausible candidate to share a signal with
  the shallow field wells, MW10's long, deep interval is not.
  **Verified visually, not just numerically**: a z-score-standardized
  comparison figure
  (`output/figures/monthly_indicator_timeline/water_level_field_vs_stmgid_standardized.png`)
  shows Herz Domestic Well and STMGID MW3 tracking the same
  rise-fall-rise shape across the full window, while STMGID MW10
  visibly diverges (especially in the first half of the window).
  Underlying tables written to
  `data/derived/monthly_indicator_timeline/water_level_overlap_window.csv`
  and `water_level_field_vs_stmgid_correlation.csv`. **Explicitly
  caveated**: this is a small-n (4-7 months per well) screening
  analysis on real but sparse data, not a definitive causal test --
  stated in the figure's own caption and the console output, not just
  here.
- Not wired into `run_pipeline.R` (standalone, manually-invoked
  analysis script, consistent with how the other recent analysis
  scripts in this thread started).
- Not done this turn: no update to
  `docs/action_items_for_user.md`/notebooks beyond this AGENTS.md
  entry; this session's file changes are not yet committed/pushed to
  git.

## Session 43 continued (2026-10-04, part 7): precipitation checked as a driver of MW3's seasonal signal -- real gap, real negative result

Direct follow-up to part 6's water-level correlation finding: checked
whether real NOAA precipitation data explains STMGID MW3's seasonal
decline (the one that correlates with the Steamboat-field wells).

- **Real, upfront data gap confirmed before running any statistics**:
  `Weather_Observations` has zero `PRCP` rows before 2025-10-17 -- the
  2025-06 to 2025-10-16 portion of the water-level correlation window
  (most of it) **cannot be tested against precipitation at all**, not
  because of a missed data source, but because none exists on file for
  that period. Stated plainly in the new script's own first log
  message, not glossed over.
- **New script**: `scripts/analysis/water_level_precipitation_check.R`
  / `check_water_level_precipitation(con)` -- for the real overlapping
  window that does have PRCP (2025-10-17 to 2025-12-31), merges daily
  PRCP with daily STMGID MW3/MW10 depth-to-water, computes same-day
  precip-vs-next-day-depth-change correlations, and specifically
  isolates the one real, identifiable storm in the record (2025-12-21
  to 12-26, ~4.5 in total) as a natural experiment.
- **Real result, and it's a negative one for MW3**: the Dec storm
  produced a clear, visible ~0.26 ft drop in depth-to-water (water
  table rising) at **STMGID MW10**, consistent with and independently
  reproducing Session 32's already-documented finding for this same
  event -- but produced **no comparable response at STMGID MW3**
  (effectively 0 ft change), confirmed both numerically
  (`data/derived/monthly_indicator_timeline/water_level_december_storm_response.csv`)
  and visually (new figure
  `output/figures/monthly_indicator_timeline/water_level_vs_precipitation.png`,
  MW3's line stays essentially flat across the entire Oct-Dec window
  regardless of precipitation, while MW10 visibly dips at the storm).
  Same-day correlation confirms this: MW10 r=-0.24 (p=0.025, a real,
  if modest, same-day response), MW3 r=0.14 (p=0.175, not significant,
  wrong sign for a recharge response anyway).
- **Answer to the actual question asked**: precipitation does **not**
  appear to explain MW3's seasonal pattern -- not within the one real
  storm available to test it, and the earlier, larger portion of the
  decline (June-October) has no precipitation data on file to test at
  all. This points away from precipitation/recharge as the shared
  driver behind the MW3-field-well correlation found in part 6, and
  leaves the mechanism (plausibly a shared seasonal pumping/extraction
  cycle in the shallower part of the basin, per part 6's own framing)
  unconfirmed -- a real open question, not resolved by this check.
- Not wired into `run_pipeline.R` (standalone script, same pattern as
  the other recent analysis scripts in this thread).
- Applied read-only against the real `geochem_operational.sqlite` (no
  database writes).

## Key Figures

- `isotope_mixing_plot.png` — isotope mixing diagram
- `Figures/d18O_dD.jpeg` — δ18O vs δD plot (likely the isotope figure for poster improvement)
- `thermal_upflow_outflow_grc.png` — thermal upflow/outflow diagram (GRC)
- `steamboat_database_architecture_diagram.png` / `steamboat_poster_database_diagram.png` — database architecture diagrams

## Scientific Context

- **Study area:** Steamboat Hills geothermal system, south of Reno, NV
- **Operator:** Ormat Technologies (geothermal power production)
- **Key reference:** Michael Sorey's chloride discharge studies
- **Analytical focus:** Cl discharge as a tracer for geothermal outflow; conductivity as a real-time proxy for Cl
- **Poster in progress** — isotope figure improvement is an immediate priority

## Technical Notes

- R-based pipeline (tidyverse, RSQLite, sf for spatial)
- GeoPackage export for ArcGIS integration
- PHREEQC for geochemical modelling
- RMarkdown documentation website
- Use base R pipe `|>`

## Session 44 (2026-10-04): thesis-proposal GSA citations, accessibility pass,
## docx output, detailed PHREEQC methods subsection, full-year sampling plan

Large documentation-only session on `manuscript/00_thesis_proposal.qmd` and
its companion chapter files, per a user plan covering citation style,
accessibility, output formats, a new PHREEQC methods subsection, timeline
restructuring, and a citation-completeness audit.

- **New detailed PHREEQC methods subsection** ("PHREEQC workflow: sample
  eligibility, databases, and interpretation") added to both
  `manuscript/00_thesis_proposal.qmd` (Methods chapter) and
  `manuscript/03_methods.qmd` -- covers sample eligibility criteria (minimum
  pH/temperature/Cl/Na/K/Ca/Mg/alkalinity set, field-over-lab preference),
  real data provenance/unit handling (the CaCO3-to-HCO3 alkalinity
  conversion and the charge-balance bug it fixed, per Session 15-16),
  end-member grouping, the four-ratio conservative-tracer check, and an
  honest statement of the mixing/inverse-modeling workflow's real current
  limits (one representative, not time-paired, end-member pair; the known
  inverse-model parser gap). Written to cross-reference rather than repeat
  the equations/database table already given in the Background chapter.
- **Citations switched project-wide to GSA ("References Cited") style**:
  new `manuscript/gsa.csl` (the standard Geological Society of America CSL
  from the public Zotero/CSL style repository), wired in via
  `manuscript/_quarto.yml`'s `csl:` key -- matches UNR's own Geology
  graduate-handbook guidance ("follow the guidelines of a refereed journal
  in your field for ... citations ... and references cited") and both
  attached example UNR Geology thesis proposals (McConville 2017, Craig
  2017), which use exactly this convention. **Real bug found and fixed**:
  pandoc's BibTeX reader auto-converts Title Case article titles to
  sentence case, which was silently lowercasing every proper noun in
  `references.bib`'s title fields ("steamboat hills", "washoe county",
  etc.) since they weren't protected with `{braces}` -- fixed across all
  ~37 entries.
- **Accessibility pass on `00_thesis_proposal.qmd`** (per
  unr.edu/accessibility's WCAG 2.1 AA-aligned guidance): added `lang: en`
  metadata; rewrote the `show_fig()` helper so every figure carries a
  short, distinct screen-reader description (via Quarto's `fig-alt`)
  separate from its longer visible caption, instead of one long string
  doing double duty as both. Verified in rendered output, not just
  planned: the HTML exposes the short description via `aria-label` on the
  `<img>`, and the `.docx` exposes it via Word's own Alt Text
  "Description" field (confirmed by unzipping the `.docx` and inspecting
  `word/document.xml`). **Documented, not solved, limitation**: LaTeX-
  produced PDFs aren't reliably tagged for screen readers, so per UNR's
  own stated workflow, the real submission-accessible PDF should ultimately
  come from exporting the `.docx` in Word with "Document structure tags
  for accessibility" checked, not from this pipeline's direct LaTeX build
  -- noted in `manuscript/README.md`, not something this environment can
  do itself. One minor known cosmetic artifact left as-is: each image's
  Word "Title" field (distinct from the real "Description" alt text)
  shows the local absolute render-time file path -- harmless, worth a
  manual clear in Word before final submission if wanted.
- **Word (`.docx`) output added** alongside the existing html/pdf formats
  for `00_thesis_proposal.qmd`.
- **Sampling plan moved earlier and extended to a full year**, per direct
  user request ("do the calibration earlier and sample monthly longer to
  see how the system behaves almost on a full year timelapse"): the
  intensive daily-to-sub-daily Cl-conductance calibration window -- which
  the Background/Methods chapters had planned for "the coming field
  season" (effectively spring/summer 2027) -- is now planned to start as
  soon as possible (fall/winter 2026), since the conductivity loggers have
  already been running since mid-2025 and there's no real reason to wait.
  Monthly chloride sampling then continues for a full annual cycle (not
  just "the remainder of the year") so the eventual calibration can
  actually be tested against winter baseflow, spring runoff, summer, and
  fall conditions before being treated as final -- directly extending
  RQ1's seasonal-stability question from a stated hypothesis into
  something testable with real data. Updated consistently across
  `00_thesis_proposal.qmd` (Methods narrative + a new detailed,
  month-by-month "Preliminary schedule" table replacing the old coarse
  semester table, running Oct 2026 through the newly-explicit December
  2027 completion target), `03_methods.qmd`'s condensed sampling-plan
  paragraph, and `06_calibration_sampling_proposal.qmd`'s tiered
  recommendation (20/40/60+ analyses) and its own explicit
  "Updated direction" callout.
- **GRC 2026 poster cited as prior work with full context**: confirmed via
  web search that the 2026 Geothermal Rising Conference was held
  September 20-23, 2026 at the Marriott Marquis in Houston, Texas; added
  `address = {Houston, Texas}` to the `irvinlindsey2026` bib entry and
  added an explicit "presented as a poster at the 2026 Geothermal Rising
  Conference in Houston, Texas" sentence to both `00_thesis_proposal.qmd`'s
  Previous Work section and `01_introduction.qmd`'s existing poster
  mention (previously only cited inline without conference context in
  either place).
- **Citation-completeness audit**: cross-checked
  `docs/literature/annotated_bibliography.qmd`'s ~30+ read/annotated
  sources against `references.bib` and the proposal's actual in-text
  citations. Found and fixed one real, concrete gap: `nehring1979`,
  `cohenloeltz1964`, and `akerley2021` were already real citations used in
  `02_geochemical_background.qmd`'s "Related literature" subsection but
  had never been pulled into `00_thesis_proposal.qmd`'s own Previous Work
  section (the actual deliverable) -- added there now. Two new real
  sources added project-wide (bib entry + an actual supporting sentence,
  not just padding): **Vaughan et al. (2005)** (airborne thermal-infrared
  surface-mineral mapping at Steamboat Springs, distinguishing active
  opaline sinter from older chalcedony sinter and mapping the acid-sulfate
  alteration halo around the fumaroles -- directly relevant to this
  thesis's own spring-remapping fieldwork, cited in Previous Work) and
  **Shevenell and De Rocher (2005)** (a Nevada-wide geothermometer
  evaluation supporting the Na/K-vs-silica divergence-as-evidence
  argument, cited in both `00` and `02`'s Geothermometry sections).
  Deliberately NOT added (read/annotated but no specific claim in the
  proposal text they'd support without padding): Janik & Mariner (1994),
  Mariner & Janik (1996), Romeis et al. (1999/2002), Skalbeck et al.
  (2002), other Shevenell-coauthored papers, Huebner et al., and Nehring
  (1980) (a second, distinct Nehring paper from the already-cited
  `nehring1979`) -- flagged as real, legitimate candidates for a future
  pass if a specific claim comes to need one of them, not silently
  dropped.
- **CRLF/exact-match editing note (same recurring pattern as many prior
  sessions)**: the `edit` tool's exact-string matching failed
  unpredictably against `references.bib`, `02_geochemical_background.qmd`,
  `03_methods.qmd`, and even the LF-only `06_calibration_sampling_
  proposal.qmd` for several of this session's edits, despite
  byte-verified-correct `old_string` values each time; every failure was
  worked around with the established `readLines()`/`writeLines()`
  (default `"\n"` separator) splice fallback via `executeCode`, run,
  then verified with a `grep -c $'\r\r'` check afterward (0 matches every
  time) -- this continues to be the reliable fallback regardless of a
  file's actual line-ending format, not just CRLF files as earlier
  sessions assumed.
- **Also fixed this session, unrelated to the plan but found while
  re-rendering**: the PDF output's move-to-`output/reports/manuscript/`
  step failed twice with a Windows `PermissionDenied` error because the
  previously-rendered PDF was open in a viewer on the user's machine --
  not a pipeline bug, just a reminder that `quarto::quarto_render()`'s
  final file-move step needs the destination file closed first on
  Windows. Resolved once the user closed the file.
- Verified end-to-end: all three formats (html/pdf/docx) render cleanly
  with 0 citeproc warnings and 0 undefined-citation markers after every
  change in this session, including the two new bib entries.
- **Not done this session**: no database/pipeline/schema changes (pure
  documentation/writing); the broader style-matching recommendations
  (adding a real study-area map figure, explicit in-text "Figure N"
  references, itemized sample counts under each Methods subsection) were
  presented to the user as recommendations, not auto-applied, pending
  their choice; this session's changes are committed and pushed to git
  (see commit history) immediately following this entry.

## Session 45 (2026-10-04, continued): declarative tone pass, real crossref figure numbering, explicit method counts

Follow-up to Session 44, per direct request: switch to a more declarative
tone, add explicit counts under Methods subsections, and reference figures
by number in the prose -- all three implemented directly in
`manuscript/00_thesis_proposal.qmd` (the actual deliverable), verified in
rendered output, not just planned.

- **Real figure numbering and in-text cross-references, not just
  captions.** The six `show_fig()`-embedded figures were previously plain
  markdown images with a caption -- visually fine, but with no "Figure N"
  numbering and no way to write "shown in Figure 3" in prose. Fixed by
  giving `show_fig()` a new `id` parameter that sets a Quarto crossref id
  directly on the image (`![caption](path){#fig-id fig-alt="..."}`), then
  citing each one from the relevant sentence via `@fig-id`. **Verified,
  not assumed**: confirmed in rendered HTML that `@fig-timeline` through
  `@fig-mc` resolve to real, hyperlinked "Figure 1" through "Figure 6" in
  document order (`class="quarto-xref"` anchors), and confirmed the same
  numbering (plain "Figure 1"-"Figure 6") appears in the rendered PDF via
  `pdftotext`. This works because Quarto's crossref filter recognizes the
  `{#fig-...}` attribute on a markdown image regardless of whether the
  image came from a real code-chunk plot or, as here, from a chunk that
  emits raw markdown via `knitr::asis_output()` -- the crossref filter
  only looks at the final pandoc document, not how a chunk produced its
  output.
- **Explicit real counts added to Methods subsections**, pulled live from
  `geochem_operational.sqlite` rather than estimated: the monitoring-
  network paragraph now states 1,600 samples across 269 wells; spring/
  well remapping now states 51 real, GPS-tagged Lower Sinter Terrace
  survey points (28 seeps, 13 steaming-ground observations, 7 springs, 3
  creek points, from the `SBO_*`-prefixed photo-survey locations);
  chemistry/isotope sampling now states 71 real water samples collected
  by this project's own field campaign (`Samples.data_source = 'FIELD'`);
  the temperature-logger-network subsection now states 11 real logger
  sites (`Temperature_Loggers` row count); hydrochemical endmember
  characterization now states 157 samples (the real, persisted latest
  `Facies_Cluster_Assignments` run). **Real, stale-number bug caught and
  fixed in the same pass**: the PHREEQC workflow section's "233 real
  samples" figure was stale -- a live count of distinct `sample_id`s in
  `PHREEQC_Results` now returns 312, reflecting samples added by later
  sessions (the NDEP PRR outlet/WETLAB promotions) after that number was
  first written; corrected to 312.
- **Declarative tone pass**: removed or rewrote roughly a dozen hedging/
  meta-commentary constructions project-wide in this one file --
  "is worth distinguishing," "is treated as [X] rather than Y," "one
  concrete example worth noting here," "In the interest of being upfront
  about where this actually stands," "That's named here rather than
  papered over," "cannot be produced honestly from" -- replaced with
  direct declarative statements that keep the same honest content (real
  limitations are still stated plainly, just without the hedge framing
  around them).
- **Verified end-to-end**: re-rendered all three formats (html/pdf/docx)
  after every change; 0 citeproc warnings, 0 undefined-citation markers,
  figure numbering/crossrefs confirmed in both HTML and PDF as described
  above, no stray duplicate output files left in `manuscript/`.
- Committed and pushed to `origin/main` in the same batch as this
  session's changes (see commit history).

## Session 46 (2026-10-04, continued): PDF title page/TOC pagination fixed at the root

Direct follow-up to the user noticing the rendered PDF had a messy page
1-4 sequence (an auto-generated title+TOC-start page, a TOC continuation
page, the real hand-built title page, then a *fourth*, duplicate
plain-text title page) -- fixed the actual cause rather than reshuffling
page breaks.

- **Root cause, confirmed by inspecting the generated `.tex`** (temporarily
  set `keep-tex: true` to look): Quarto calls `\maketitle`
  unconditionally right after `\begin{document}` for this PDF template
  (`documentclass: scrartcl`), **regardless of `title-block-style:
  none`** -- that setting does not suppress `\maketitle` here, only
  Quarto's own fancier title-block decorations. Since `toc: true` was
  also set, Quarto's auto-inserted `\tableofcontents` immediately
  followed `\maketitle`, both *before* our own hand-written
  `\begin{titlepage}...\end{titlepage}` block (which is just body
  content, so it rendered third). A separate plain-markdown title
  heading further down (kept for HTML/docx, which don't get the LaTeX
  titlepage) was not format-gated, so it rendered a fourth time for PDF
  too.
- **Fix**: for the `pdf` format only, set `toc: false` (so Quarto no
  longer auto-inserts a TOC) and add an `include-in-header` block that
  redefines `\renewcommand{\maketitle}{}` (blanking Quarto's forced
  call). The TOC is now hand-inserted exactly where wanted: right after
  `\end{titlepage}`, wrapped in `\newpage ... \tableofcontents ...
  \newpage` inside the same `{.content-visible when-format="pdf"}` div
  as the title page, so it's a clean standalone page. The plain-markdown
  title block (used by HTML/docx) is now wrapped in
  `{.content-visible unless-format="pdf"}` so it no longer renders for
  PDF at all -- closing the real gap, not just hiding it with another
  page break.
- **Title page typography reworked** to match the plainer hierarchy used
  by the two attached example UNR Geology proposals (McConville 2017,
  Craig 2017): title in `\LARGE \textbf{}` (bold, clearly the biggest
  element), subtitle in `\large` (smaller, not bold, visually
  subordinate -- previously title+subtitle were both `\Large \textbf{}`
  as one undifferentiated four-line block), and everything below
  (degree line, institution, author, committee, date) in plain
  `\normalsize` text with generous `\vspace` gaps between groups,
  instead of wrapping all of it in `\large` as before.
- **Result, verified directly against the rendered PDF**: page 1 is now
  only the title page; page 2 is only the table of contents; page 3
  begins the Introduction immediately (previously page 5) -- net two
  fewer front-matter pages, with all six figure numbers (`Figure
  1`-`Figure 6`) still correct via `pdftotext`. HTML and docx outputs
  were re-rendered and confirmed unaffected (same single title block as
  before; no stray raw-LaTeX text leaked into either, since pandoc
  already drops unmatched backslash commands for non-TeX output
  targets).
- Not done this session: no changes to the HTML/docx title-block
  duplication (`title-block-style: none` also doesn't fully suppress
  Quarto's own auto title block for HTML -- confirmed it still renders
  once above the hand-written markdown title block there too -- but this
  wasn't part of what was asked and was left alone).

## Session 47 (2026-10-04, continued): poster leading question, real inverse-relationship finding, September 2026 field observations, Conclusion section

Read the actual GRC 2026 poster PDF (`docs/literature/GRC_2026_Steamboat.pdf`)
directly rather than relying on paraphrased session notes, to get its exact
leading question and evidence right before writing any of this into the
thesis proposal.

- **Poster's real leading question added verbatim-in-spirit**: "did the
  2025 Lower Sinter Terrace geysering event represent activation of a new
  geothermal source, or redistribution of fluids within an existing
  hydrothermal conduit network?" -- framed in the "Chloride discharge as
  a tracer" section as the direct ancestor of this proposal's own central
  question.
- **The real "inverse relationship" finding**: confirmed from the poster
  text itself -- paired temperature loggers at the terrace show r = -0.68
  (one warms as the other cools), read as evidence of discharge
  redistributing within a single connected, shallow, fracture-controlled
  flow system rather than a new, chemically distinct source. Added
  alongside the poster's major-ion/isotope match and its ~27 L/s
  chloride-flux estimate (vs. the 2008-2016 60 L/s average).
- **New September 27, 2026 field observations** added as a new
  preliminary-results item and folded into the chronology table: a new
  seep-fed hot spring (independently confirmed by a nearby resident), a
  visibly grown and texturally fresh sulfur deposit (same
  corroboration), and a seep discharging from alluvium directly onto
  hard sinter bedrock outcrop -- read as further, independent support for
  the poster's own redistribution conclusion and as direct, concrete
  motivation for why the remapping/monitoring work needs to happen now.
  **The three source photographs could not be embedded as real figures
  this session** -- they exist only as chat attachments, not as files on
  disk in the project; a new bullet in "Planned figures, not yet
  produced" states this plainly and names the concrete next step (drop
  the files into the existing raw-photo intake location so they can go
  through the real GPS/photo-location ingestion pipeline and be added as
  numbered figures 7-9, continuing the existing sequence), rather than
  fabricating a placeholder or guessing coordinates.

### Addendum (same day): the three field photos are now real, embedded figures

The user attached the actual three photo files in a later message the
same day, resolving the gap flagged immediately above.

- Mapped each attachment to its already-written caption by content, not
  filename, since the user described them out of upload order: `IMG_5924`
  (rocks/seep near the creek) = the new hot spring = `@fig-hotspring`;
  `IMG_5932` (yellow mineral deposit on the bank) = the sulfur deposit =
  `@fig-sulfur`; `IMG_5916` (the dry alluvial flat with a pale crust at
  the frame edge) = the alluvium-to-sinter seep = `@fig-seep`. Confirmed
  this mapping visually against the already-rendered PDF afterward, not
  just asserted.
- **Real file-size problem found and fixed**: the original camera JPEGs
  are 5712x4284 (~9-10 MB each) -- embedding them at full resolution
  would have bloated the PDF/HTML/docx for no visual benefit at print
  size. New `prepare_field_photo_figures()` in
  `scripts/analysis/manuscript_figures.R` (uses the `magick` package,
  already installed) resizes to 1600 px wide and re-compresses at
  quality 85, cutting each to under 1 MB with no visible quality loss;
  wired into `build_manuscript_figures()` so this step is scripted and
  reproducible, not a one-off manual edit.
- **Followed this project's own established raw-vs-derived convention**
  rather than leaving the full-resolution originals sitting loose in
  `manuscript/`: moved them to `data/raw/images/image_drop/` (the
  existing gitignored raw-photo intake location this project's real
  photo-location ingestion pipeline, `ingest_image_locations.R`, already
  scans), exactly the "concrete next step" named above -- these three
  photos are now positioned to become real `Locations` rows (with real
  EXIF GPS/timestamps) the next time that pipeline runs, though that
  promotion step itself was not run this session (the manuscript figures
  don't depend on it; `show_fig()` reads the resized copies directly).
  The resized, figure-ready copies live in `output/figures/manuscript/`
  (gitignored, regenerated by the new function), matching every other
  manuscript figure's convention.
- **Verified end-to-end**: re-rendered all three formats; `pdftotext`
  confirms real, numbered Figure 7/8/9 with the correct caption text;
  converted PDF pages 24-26 to PNG and visually confirmed each photo
  matches its caption (new hot spring among boulders; yellow sulfur on
  the creek bank; the dry alluvial flat with its pale sinter-crust
  edge) -- not just assumed from the file paths resolving without error.
- **New `# Conclusion` section** added (after Expected Products), per the
  user's own PhD-proposal-framework reference image's fifth box
  ("contribution / why it matters / so what") -- the prior document had
  no explicit closing synthesis section.
- **New risk/contingency sentences** added to the Preliminary Schedule's
  intro paragraph (weather/access risk to the fall/winter calibration
  window, and the risk that the real Cl-conductance relationship proves
  too site-specific for one global model), per the same reference image's
  fourth box ("risks and what you'd do").
- Verified: all three formats (html/pdf/docx) render cleanly with 0
  citeproc warnings; figure numbering (Figure 1-6) unaffected by this
  session's prose-only changes.

## Session 48 (2026-10-04/05): Figure 1 timeline rebuild + reactivation
hypotheses, SBGG/seep photo corrections, temperature-logger ingest,
SBF_0002 resolved via photo EXIF

Large multi-thread session spanning the thesis proposal's Figure 1,
two field-photo corrections, and a real temperature-logger data
ingest that resolved a long-standing missing-location gap.

- **Figure 1 (`steamboat_timeline.png`) rebuilt as a two-panel,
  "professional" timeline** in `build_steamboat_timeline_figure()`
  (`scripts/analysis/manuscript_figures.R`): Panel A (1950-2007,
  historical/development) shows the 1987-2022 absence of natural
  terrace spring flow as a shaded band rather than a single date;
  Panel B (2022-2026) uses Lindsey et al. (2026)'s own stage-by-stage
  account (2022 onset, 2023 diffuse expansion, 2024 shift to discrete
  seeps/vents, early-2025 intensification) instead of one 2022 dot,
  and flags Ormat's May 30, 2025 NDEP UIC permit (raising the
  field-wide authorized injection limit 49,500 -> 55,000 gpm, ~2 weeks
  before the eruption) with a distinct triangle/amber "Hypothesis"
  marker -- explicitly a candidate, unconfirmed contributing factor,
  not a demonstrated cause. Two real iteration rounds were needed:
  v1's quiescence-band caption text overflowed the panel's clip region
  and the 11-event Panel B cluster badly overlapped with ggrepel's
  default 2-row nudge; fixed by moving the band description to a
  figure caption instead of in-plot text, and switching Panel B to
  free (non-forced) `direction = "y"` repel with a much taller `ylim`.
- **New "Candidate explanations for the reactivation" subsection**
  added to both `00_thesis_proposal.qmd` and `01_introduction.qmd`
  (kept in sync per this project's standing convention): the
  injection-increase hypothesis (honestly caveated -- the permit
  records *authorized* limits, not necessarily actual practice, and
  reported current pressures sit below the prior ceiling at most
  wells), conduit reactivation (this project's own poster, currently
  the strongest-supported explanation), regional groundwater recovery
  (Sorey 2000), local seismicity (a real negative result -- no
  detectable step-change, no earthquake overlapping the logger window),
  and precipitation/recharge (mixed, incomplete). New
  `references.bib` entry `nevadadep2025uic` for the permit document.
  **Real citation bug fixed**: "Sorey [@sorey2000]" after already
  writing "Sorey" in prose rendered as the redundant "Sorey (Sorey,
  2000)" -- fixed to `[-@sorey2000]` in both files (a pre-existing,
  wider pattern of this bug elsewhere in the document, e.g. "Skalbeck
  (Skalbeck, ...)", was left alone as out of scope).
- **Seep-comparison figure corrected per direct user feedback**: the
  prior turn's `build_seep_comparison_figure()` had framed IMG_5275
  and the existing `fig-seep` photo as two separate, parallel seeps --
  the user clarified these are the **same physical seep location**,
  photographed on two different visits (an undated earlier visit, and
  the already-documented Sept 27, 2026 visit). Rewrote the function
  (renamed output to `seep_same_location_through_time.jpg`, panel
  labels now "earlier visit" vs. "Sept 27, 2026", left-to-right
  chronological order per the user's confirmed sequence) and the
  surrounding manuscript prose/caption in `00_thesis_proposal.qmd`
  accordingly.
- **New SBGG install photo** (`field_photo_sbgg_install.jpg`, from
  `IMG_5305.jpeg`) added as `@fig-sbgg-install` right after the
  conductivity-logger-network paragraph in `00_thesis_proposal.qmd`,
  per explicit user request ("yes add the sbgg but just one photo on
  setup" -- i.e. the install-day photo only, not a before/after pair
  with the later `IMG_5485.jpeg`, which was left in
  `data/raw/images/image_drop/` unused for now, same for `IMG_5318`/
  SBRR). Figure numbering now runs 1-11 in document order, confirmed
  via a direct PDF cross-reference check after each change.
  `prepare_field_photo_figures()` extended with both new source-file
  mappings.
- **Real temperature-logger data ingested** (`data/raw/loggers/
  observations/`, 9 new files dated 2026-09-27): 72,128 new
  observations across 7 loggers (A001-A005, A009, A010), extending
  their records through 2026-09-27. Verified on a scratch DB copy
  first, then applied to the real `geochem_operational.sqlite`
  (backed up first to `database/archive/
  geochem_operational_pre_temp_logger_ingest_<timestamp>.sqlite`),
  idempotent re-run confirmed. Views/QC rebuilt, website re-exported
  and rebuilt (homepage "Temperature readings" stat card and
  `results.html`'s chart both confirmed showing the real new total).
- **Two real data-provenance findings surfaced and confirmed with the
  user, not guessed**: (1) **A010 (CMN232100066)**'s real data starts
  2025-10-01, ~7 months before its documented 5/1/2026
  `deployment_start` -- confirmed by Tyler: this is the same physical
  logger previously used in Cary Lindsey's own pre-project monitoring
  effort, with onboard memory recovered; real data, not an artifact,
  though the pre-5/1/2026 readings describe that earlier deployment,
  not necessarily `SBS_0006` specifically. (2) **A013
  (EMO259100043)** is marked `destroyed` (7/14/2026) in the deployment
  CSV with no station code, yet a real file for that exact serial
  dated 2026-09-27 exists -- confirmed by Tyler: a real redeployment
  after the original unit was destroyed. Still unresolved: the
  redeployment's actual station/start date, without which the row and
  file continue to be correctly skipped rather than guessed at.
- **Real, previously-undetected Windows-level file lock hit while
  trying to apply the A010/A013 notes to their source-of-truth CSV**:
  `data/raw/loggers/temperature_logger_deployments.csv` failed to
  write via R (`write_csv`), bash (`mv`/`rm`/heredoc), and PowerShell
  (`Set-Content`) alike, all with a sharing-violation/"device or
  resource busy" error specific to this one file (every other file in
  the same directory wrote fine) -- most likely something (e.g. Excel)
  has it open. Worked around by applying both notes directly to
  `Temperature_Loggers.notes` in the database instead; flagged clearly
  in `docs/action_items_for_user.md` that the CSV itself still needs
  the same edit once unlocked, since `ingest_temperature_loggers()`'s
  upsert treats the CSV as the source of truth and will blank these
  notes out on its next run otherwise.
- **SBF_0002 resolved via real photo EXIF, closing the single biggest
  standing temperature-logger gap.** A second install photo
  (`IMG_5509.jpeg`, placed directly in `output/figures/manuscript/`
  rather than sent through chat) retained its full camera EXIF --
  unlike every other recent chat-shared field photo this project has
  received, which all lost their EXIF in transit. Real GPS (39.382253,
  -119.740486, iPhone-reported horizontal accuracy 8.7 m, captured
  2026-08-22 16:12:14 -07:00) registered as a new `Locations` row
  (location_id 253, `site_type='fumarole'`,
  `coordinate_source='photo_exif'`) -- sanity-checked at ~53 m from
  the already-known `SBF_0001` (39.38241, -119.7399), a plausible
  distinct-but-nearby fumarole, not a duplicate or an implausible
  point. Raw photo moved to `data/raw/images/image_drop/
  IMG_5509_SBF_0002.jpeg` per this project's established raw-media
  convention. **Immediately unblocked A008 (EMO259100052)'s entire
  backlog** -- all three of its previously-unprocessable files (May,
  August, September 2026) ingested in one pass (27,909 new rows:
  6,366 + 11,242 + 10,301). `Temperature_Observations` now totals
  304,659 rows database-wide. Views/QC rebuilt again, website
  re-exported/rebuilt a second time to reflect the new total.
- **Not done this session**: A013's real station/start date remains
  unresolved (needs the user); the locked deployment CSV still needs
  the A010/A013 notes applied once unlocked; `IMG_5318`/`IMG_5485`
  (SBRR, SBGG-one-month-later) remain unused raw photos in
  `image_drop/`, not added to any figure; GeoPackage was not
  re-exported this session (gitignored output, not required for the
  website/manuscript updates requested). This session's file changes
  are committed and pushed to `origin/main` immediately following this
  entry (see commit history for the exact hash).

## Session 49 (2026-10-16): first real fissure gas data ingested (Fischer/Ruprecht, UCSB), air correction + geothermometry, Ruprecht outreach doc

Executed via an approved Plan-mode plan
(`.posit/assistant/plans/2026-10-16-1818-plan.md`), following three
uploaded "copilot" consultant documents proposing a broader structural/
reactive-transport thesis framing. Per explicit user decision, the
thesis proposal got **targeted additions only** (a compact fissure-gas
thread), not the larger 6-chapter restructuring those documents
sketched (most of that data -- fault traces, pressure transducers --
doesn't exist yet).

- **First real gas-chemistry table**: new `database/schema/
  22_gas_analyses_schema.R` (`Gas_Analyses`, wide/one-row-per-sample,
  distinct from the pre-existing PHREEQC-*modeled* gas-phase tables) +
  `scripts/ingest/ingest_fischer_gas_data.R`, ingesting the 3 real free-
  gas samples (NV26-1/2/3, collected 2026-04-29/04-30 by T. Fischer and
  K. Mtili with P. Ruprecht, UCSB) from `data/raw/gas(new)/
  Steamboat_NV gases 2026_Fisher...xlsx` -- hand-transcribed into a
  clean `data/raw/gas(new)/fischer_gas_2026_clean.csv` first, since the
  source spreadsheet is a multi-block, non-tabular sheet. Wired into
  `run_pipeline.R` as `RUN_INGEST$fischer_gas` (`TRUE` in profiles 1/2,
  matching the other small literature/one-off ingests).
- **Location handling (per explicit user decision)**: NV26-1's own GPS
  fix is ~64 m from the already-ingested `SBF_0001` Location (which has
  a real water/isotope sample, sample_id 816, 2026-05-01, Cl=815 mg/L,
  d18O=-12.26, dD=-113.7) -- linked via a new `Location_Aliases` row
  (`alias='NV26-1'`, `alias_type='other'`) rather than merged, with the
  ~64 m gap recorded in the alias's own notes. NV26-2 (flagged: a
  possible Giggenbach-bottle leak, and per the user also the point
  sampled through fresh asphalt the gas was breaking through) and
  NV26-3 (a second real degassing point across the road) registered as
  new, distinct Locations (`site_type='fumarole'`).
- **New air-correction capability**: `scripts/analysis/
  gas_air_correction.R` (`correct_gas_for_air()`) -- the project's
  first purpose-built atmospheric-contamination correction (closest
  prior thing, `14_gas_mixing.R`, is a generic mixing-fraction solver,
  not an air correction). Standard Giggenbach-style method: measured O2
  assumed entirely atmospheric, air-derived N2 (dry-air N2/O2=3.773)
  subtracted, remaining species renormalized; an `air_fraction_o2`
  diagnostic is reported per sample. Real result: all three samples
  show substantial atmospheric entrainment (53%/100%/64%
  O2-explicable), expected for shallow surface-vent sampling (unlike
  deep wellhead Giggenbach sampling) -- NV26-2 is the most extreme
  (100%), consistent with its flagged leak/asphalt-breakthrough
  concern, but not uniquely contaminated in kind, only in degree.
- **Real D'Amore-Panichi geothermometry on real data for the first
  time** (`analyze_fischer_gas_samples()`, calling the existing,
  previously-synthetic-only `scripts/phreeqc/13_gas_geothermometry.R`):
  air-corrected estimates of 228C (NV26-1) and 181C (NV26-3) bracket
  Mariner & Janik (1995)'s own well-23-5 T-DP range (173-200C) from
  three decades earlier -- both well above the samples' own measured
  vent temperatures (96-99.5C), reproducing the same cooling/diluting-
  flow-path pattern already documented for the water geothermometers.
- **Historical comparison**: new `data/raw/historical/
  mariner_janik_1995_gas_table2.csv` (real, transcribed Table 2 values,
  well 23-5, 4 dates 1991-1994) + `scripts/analysis/
  gas_historical_comparison.R` (`build_gas_historical_comparison()`,
  `build_gas_water_fissure_comparison()`) -- a log-scale ratio
  comparison figure (CO2/N2, H2S/CO2, N2/Ar, CH4/CO2) and a direct
  NV26-1-vs-SBF_0001 gas/water side-by-side table. **The new He-isotope
  ratios (R/Ra ~5.6-6.0) appear to be the first quantitative helium-
  isotope measurements ever reported for Steamboat** -- no historical
  R/Ra baseline exists anywhere in this project's literature to compare
  against, stated as a novel finding rather than a "stable through
  time" claim that can't be supported.
- **Two real bugs found and fixed while building/testing this**: (1) a
  classic R NA-indexing trap (`water$value[water$analyte == "Cl"][1]`
  silently picked an unrelated `NA` row instead of the real Cl value,
  since a LEFT JOIN's `NA` comparison returns `NA`, not `FALSE`) --
  fixed with `which(...)` indexing; (2) `readr::read_csv()` auto-parsed
  the historical CSV's `date` column to a `Date` object while the live
  `Gas_Analyses` query returned a character column, breaking
  `dplyr::bind_rows()` -- fixed with an explicit `col_types` override,
  the same class of dual-type-column bug flagged repeatedly elsewhere
  in this project.
- **New manuscript figures**: `build_gas_composition_comparison_figure()`
  and `build_gas_geothermometry_figure()` added to `scripts/analysis/
  manuscript_figures.R` and `build_manuscript_figures()`.
- **Thesis proposal: targeted additions only**, per user decision --
  new `## Fissure gas geochemistry` methods subsection, a new
  "A first, independent gas-chemistry check" results item (two new
  figures, `@fig-gascomp`/`@fig-gastherm`, correctly numbered Figure 5/6
  in sequence), and a short discussion paragraph (the NV26-2
  leak/asphalt lesson for future sampling, and the PHREEQC gas-phase/
  mixing tie-in) added to `manuscript/00_thesis_proposal.qmd`, with
  lighter mirrored versions added to the standalone `03_methods.qmd`,
  `04_results.qmd`, and `05_discussion_and_future_work.qmd` chapter
  files. All four re-rendered (html/pdf for the main document, html for
  the three chapters) with 0 citation errors; PDF figure numbering
  confirmed sequential (Figure 1-13) via `pdftotext`. Docx re-render
  failed only on the final file-move step (destination file open in a
  viewer on the user's machine, a known, previously-documented
  environment quirk) -- the docx itself rendered successfully in
  `manuscript/`, just wasn't moved to `output/reports/manuscript/`.
- **New outreach document**: `docs/outreach/ruprecht_gas_data_usage.qmd`
  (+ rendered PDF) -- follows the existing data-request house style but
  as a thank-you/data-usage-plan doc (Ruprecht is a data provider/
  co-sampler, not someone being asked for data): sampling-geometry
  context (including the NV26-2 leak/asphalt flag, explicitly asked to
  be confirmed or corrected), and a 4-row table of planned uses (air
  correction/geothermometry, historical-ratio comparison, PHREEQC gas-
  phase/mixing modeling, the direct NV26-1/SBF_0001 gas-vs-water
  pairing).
- **Applied to the real `geochem_operational.sqlite`** (backed up first
  to `database/archive/geochem_operational_pre_fischer_gas_<timestamp>.sqlite`;
  verified on a scratch copy first): 3 `Gas_Analyses` rows, 2 new
  Locations, 1 new `Location_Aliases` row. Idempotent re-run confirmed
  on the scratch copy before applying to the real database.
- **Not done this session**: no attempt to digitize fault traces or
  build a pressure-transducer hydraulic-connectivity chapter (per the
  user's "targeted additions only" scope decision, these remain
  out of scope); DEMO database not rebuilt with this session's new
  schema/ingest stage; `data/raw/gas(new)/` and
  `data/raw/historical/mariner_janik_1995_gas_table2.csv` are
  untracked/gitignored like other `data/raw/` sources and will need the
  usual `git add -f` treatment; this session's file changes are not yet
  committed/pushed to git.

### Addendum (same day): Ruprecht outreach doc reworked, Nehring (1980)
### added as a real quantitative comparison, a real He-isotope citation
### error caught and fixed

Follow-up requests on the Ruprecht outreach document.

- **Reworked `docs/outreach/ruprecht_gas_data_usage.qmd`** per direct
  feedback: replaced the gas-vs-water composition bar chart (judged not
  informative) with an N2-He-Ar ternary diagram (Giggenbach-style, the
  same framework Mariner & Janik use in their own Figure 9) built with
  `.ternary_xy()`/`build_gas_ternary_diagram()` (new, in
  `scripts/analysis/gas_historical_comparison.R`) -- real dry air
  plotted for reference alongside NV26-1/2/3, Mariner & Janik's well
  23-5, and two newly-transcribed Nehring (1980) rows. Real result: all
  three NV26 points and both Nehring springs cluster tightly next to
  the air reference point, while well 23-5 sits well away toward more
  N2 -- a visually clean illustration of surface-vent/spring sampling
  being more air-dominated than wellhead sampling, consistent with the
  O2-based air-fraction diagnostic already in the document. Also
  restructured the document into background -> 2025 eruption/fissure
  context -> sampling -> exploratory results -> "how this fits into the
  rest of the thesis" (moved to the end, replacing a mid-document
  bullet table) -> "questions for you" (replacing a "what we can offer"
  section, now explicitly asking how to cite/interpret/use the
  Fischer/Mtili-analyzed data) -> contact, written in a deliberately
  more informal, first-person voice per explicit instruction.
- **Nehring (1980) Table 6 added as a second real historical
  comparison source** (`data/raw/historical/nehring1980_gas_table6.csv`)
  -- only 2 of ~15 rows (Spring 26, Spring 6), since the rest of that
  scanned table has shifted/missing columns and was deliberately not
  guessed at (documented in the CSV's own notes). Folded into
  `build_gas_historical_comparison()`'s existing ratio-comparison
  figure/CSV alongside Mariner & Janik.
- **Real citation error caught by the user and fixed**: this project
  had been claiming (in `manuscript/00_thesis_proposal.qmd`,
  `scripts/analysis/gas_historical_comparison.R`'s header, and the first
  draft of the Ruprecht doc) that the new NV26 helium-isotope
  measurements (R/Ra ~5.6-6.0) were the first ever reported for
  Steamboat. The user pushed back ("there are reported he values
  somewhere in those documents"), and a project-wide literature grep
  (careful this time to avoid "He"/"the" false-positive matches)
  confirmed a real one exists: **Dhakal et al. (2025) cite Kennedy and
  Van Soest (2007) for a Steamboat He-isotope ratio exceeding 6 times
  atmospheric**, attributed to mantle fluid flow through the ductile
  lower crust -- found via `docs/literature/Dhakal.pdf`'s own reference
  list (`Kennedy, B. M., & Van Soest, M. C. (2007). Flow of mantle
  fluids through the ductile lower crust: helium isotope trends.
  Science, 318(5855), 1433-1436`), not independently read in the
  primary source. All three locations were corrected to say the new
  values (5.6-6.0) sit just under that reported threshold -- consistent
  with, not a novel instance of, the mantle-influenced helium
  signature -- rather than claiming a "first ever" measurement.
  Confirmed Arehart et al. (2003) still has no numeric gas-composition
  or He-isotope table of its own (only a qualitative mantle-He
  statement citing a different, earlier "Kennedy et al., 2002" source)
  -- it remains interpretive context, not a quantitative comparison
  point, correctly distinguished from the real Dhakal/Kennedy & Van
  Soest (2007) number.
- **Real bug caught while re-rendering**: the first version of the new
  `fig-ternary` chunk lacked `message: false`/`warning: false` chunk
  options, so `build_gas_ternary_diagram()`'s own console `message()`
  call (a plain file-path confirmation) leaked as literal text into the
  rendered PDF page -- caught by visually inspecting the rendered PDF
  page-by-page (via `pdftools::pdf_convert()`), not just checking that
  rendering succeeded without error. Fixed; confirmed gone via
  `pdftotext` on the re-rendered PDF.
- All changes re-rendered and re-verified against the real
  `geochem_operational.sqlite` (both the outreach PDF and
  `manuscript/00_thesis_proposal.qmd`'s html/pdf, 0 citation errors).
  This session's file changes are not yet committed/pushed to git.

### Addendum: Kennedy & van Soest (2007) read directly, citation upgraded from secondhand

User supplied the actual Kennedy & van Soest (2007, *Science* 318:1433-
1436, "Flow of Mantle Fluids Through the Ductile Lower Crust: Helium
Isotope Trends") PDF after the prior addendum had only cited it
secondhand via Dhakal et al. (2025)'s reference list.

- **Read directly, not guessed**: the paper explicitly names Steamboat
  (and a second nearby site, Bridgeport) as one of a handful of Basin
  and Range sites with 3He/4He ratios exceeding 3 times atmospheric,
  attributed to amagmatic mantle-fluid flow through the ductile lower
  crust (not active volcanism, for most B&R sites east of the Walker
  Lane) -- and plots a real Steamboat data point on the paper's own
  Figure 2 regional-trend plot, visually sitting in roughly the 5-6
  Rc/Ra range. The paper's precise underlying number lives in its
  Table S1 (Supporting Online Material), which was not supplied and is
  not claimed to have been read.
- **New real bib entry**: `kennedyvansoest2007` added to
  `manuscript/references.bib` (previously this paper had no entry of
  its own in this project, only an indirect mention via Dhakal's
  reference list).
- **Three locations corrected** from "cited via Dhakal, not
  independently read" to a direct citation with the real ~5-6 Rc/Ra
  figure: `manuscript/00_thesis_proposal.qmd`'s fissure-gas results
  paragraph (now cites `[-@kennedyvansoest2007]` directly, with Dhakal
  kept as a secondary note on where the citation was first found),
  `scripts/analysis/gas_historical_comparison.R`'s header comment, and
  `docs/outreach/ruprecht_gas_data_usage.qmd`'s helium-isotope
  paragraph. All three re-rendered (html for the thesis proposal and
  the outreach doc, since the outreach PDF was locked by an open
  viewer on the user's machine at the time -- the html confirms the
  same corrected text) with 0 citation errors.
- Also noted, not chased further: Arehart et al. (2003) cites a
  different, earlier "Kennedy et al., 2002" source for its own
  qualitative mantle-He statement -- not this 2007 paper, and not
  independently verified.
- Not yet committed to git, per the same batching instruction as the
  rest of this session's gas-data addenda.

### Addendum: water-vs-gas geothermometer comparison, and the first real PHREEQC gas-phase run

- **New `scripts/analysis/geothermometer_water_gas_comparison.R`**:
  joins this project's existing per-sample water geothermometers
  (`docs/data/geothermometer_by_site.csv` -- Na/K-Giggenbach,
  Na/K-Fournier, quartz, chalcedony) with the gas D'Amore-Panichi
  estimate for the first time. `build_geothermometer_fissure_point_table()`
  (the headline comparison, just the one real co-located point,
  NV26-1 gas / SBF_0001 water) and `build_geothermometer_water_gas_figure()`
  (all 148 real water method/sample estimates across 67 thermal
  samples, plus the 3 gas points, measured-vs-estimated-temperature
  scatter with a 1:1 line). **Real result**: NV26-1's gas estimate
  (228C) lands closest to the water's Na/K estimates (153-173C), not
  quartz/chalcedony (92-118C) -- a real, if single-point, cross-phase
  consistency check.
- **First real (non-synthetic) PHREEQC `GAS_PHASE` run**:
  `scripts/phreeqc/12_run_phreeqc_gas_phase.R` extended with
  `initial_moles` support (previously every gas component always
  started at 0 moles) and a new
  `run_phreeqc_gas_phase_fischer_pairing()` wrapper + `summarize_gas_phase_fischer_pairing()`
  parser. Equilibrates SBF_0001's real water chemistry against a
  `GAS_PHASE` seeded with NV26-1's real, air-corrected CO2:H2S
  proportions (96.5:3.5%) at 1 atm, modeled as an open system (10 mol
  total, an effectively-infinite external buffer representing
  continuous fissure resupply -- an explicit modeling choice, not a
  measured gas-phase volume). **Real, substantive result**: pH drops
  from the water's measured 8.3 to a modeled 6.31, and calcite/
  aragonite/dolomite all flip from supersaturated (SI +0.71 to +2.20)
  to undersaturated (SI -0.78 to -1.24) -- read as evidence the water
  and gas, as sampled two days apart, are not simply in equilibrium
  with each other, not as a null/failed result. New
  `build_gas_phase_pairing_figure()` (in `gas_historical_comparison.R`)
  plots the real before/after comparison.
- **Applied to the real `geochem_operational.sqlite`** (backed up
  first to `database/archive/geochem_operational_pre_gas_phase_pairing_<timestamp>.sqlite`):
  1 new `PHREEQC_Gas_Phase_Runs` row, 2 new `PHREEQC_Gas_Phase_Results`
  rows (CO2(g)/H2S(g)). Raw PHREEQC input/output kept at
  `phreeqc/runs/gas_phase/run_1/`.
- **Both new figures + the fissure-point table added to the thesis
  proposal and its mirrored chapters** (`00_thesis_proposal.qmd`,
  `04_results.qmd`, `05_discussion_and_future_work.qmd` -- the
  discussion chapter's previous "waiting on a real dissolved-gas
  sample... not attempted here" sentence was corrected, since a real
  run now exists). Figure numbering reflows correctly (new figures
  land as Figure 7/8 of 15 total). Also added to the Ruprecht outreach
  doc, with a new question asking whether the 1 atm/open-system
  assumption is reasonable and whether the disequilibrium result is
  actually surprising given the 2-day gap between the water and gas
  sample dates.
- Not yet committed to git.


## Session 50 (2026-10-24): Lower Sinter Terrace scope shift -- White/Geyser
Society GIS ingest, in-depth White (1964/1968) literature review,
gas-informed parent-fluid reconstruction + full flowpath trace, database-
sensitivity root cause resolved, hydraulic-conductivity/AQTESOLV/MODFLOW
advisory section

Large multi-part session executing a user-approved plan
(`.posit/assistant/plans/2026-10-24-1632-plan.md`) to shift thesis scope
toward the Lower Sinter Terrace (LST), motivated by Lindsey et al.
(2026)'s thermal-anomaly-driven surface mapping and new calibrated
thermal-infrared imagery the user shared directly in chat (not yet
files on disk).

### Phase 1: data foundations
- **New White/Geyser Society/Mariner & Janik GIS feature sheet
  ingested** (`scripts/ingest/ingest_white_geyser_features.R`,
  `RUN_INGEST$white_geyser_features`): source
  `data/raw/arcgis/excel ingest/White&Geyser_Society_Mariner&Janik_GIS_located_wells_springs_features.xlsx`
  cleaned into `white_geyser_features_clean.csv` (41 features, mostly
  real LST springs/fissures/sinter features/auger holes). Coordinates
  filled on 6 previously bare `Locations` rows (GS-1, Herz 1/2, Peigh,
  Stmgid 4, Stuart); 32 new Locations created; 3 coordinate
  discrepancies (Curti ~1.5 km, Brown School ~206 m, Cox I-1 ~577 m)
  logged to `data/derived/white_geyser_coordinate_discrepancies.csv`,
  not auto-resolved; real chemistry for GS-1 and two auger holes
  promoted into Sampling_Events/Samples/Lab_Analyses/Field_Measurements.
- New dedicated `gas_analyses` GeoPackage layer added to
  `export_geopackage.R` (joins `Gas_Analyses` to `Locations`).
- **Busick/resort-well research**: `SBW_0001`/`SBW_0002` promoted to
  real (minimal, `well_role='unknown'`) `Wells` rows. NBMG proximity
  check: `SBW_0001` (the eruption well) has no tight match (nearest
  131-280 m); `SBW_0002` (resort tank) sits within 10-24 m of three
  Steamboat Resort-operated NBMG wells ("Carver Geothermal Well,"
  "Steamboat No. 4," "Steamboat No. 2") -- real depths 8.6/68.58/36.576 m,
  flagged as leads only.
- **NBMG eruption-timeline PDF transcribed**: real day-by-day June
  2025 account (including a previously-unrepresented SECOND eruption
  pulse, June 5-6, distinct from June 1-2) into
  `data/raw/historical/nbmg_timeline_2022_2025.csv`; `build_steamboat_
  timeline_figure()` corrected to show both pulses. Raw PDF not yet
  on file -- only its extracted text; asked user to drop the real file
  into `docs/literature/`.
- Thermal-imagery rasters (TIR ortho, July/Oct 2025 comparison) are
  still chat attachments only, not on disk -- `docs/action_items_for_user.md`
  item 12 asks the user to drop the GeoTIFF/raster files in.

### Phase 2: in-depth White (1964, 1968) review
Read both papers in full via `pdftotext -layout`, focused on the
"Low Terrace" (White's own term for the LST). Real findings written
into `notebooks/07_historical_context_sorey1992.qmd` section 4.7:
- **South Steamboat well**: real historical precedent for a two-layer
  shallow-saline (0-160 ft)/deep-meteoric (<188 ft, 6-8 ppm Cl)
  mixing structure, hydraulically connected to erupting Steamboat
  well 2; deep meteoric component attributed by White's own isotope
  data to Carson/Virginia Range mountain-front recharge, not
  Steamboat Creek directly.
- **GS-1**: andesitic tuff-breccia dike (150-210 ft) is the Low
  Terrace's chief hot-water aquifer, 158 deg C at 193 ft (the
  terrace's hottest point) -- corrected a deg-F/deg-C transcription
  error in the newly-ingested sheet's own notes (flagged in
  `Locations.notes`, not silently fixed).
- **Steamboat well 4**: a 1947-48 uncapped Low Terrace well that
  erupted continuously once drilling hit its aquifer (deepened
  142->225 ft) -- a direct historical analog to the 2025 Busick-pipe
  eruption, with chemistry (Cl ~960 ppm, SC ~3645 umhos) strikingly
  similar in magnitude to the 2026 SBW_0002 sample; its 225 ft final
  depth matches NBMG's "Steamboat No. 4" (68.58 m) lead for SBW_0002
  almost exactly -- a well-supported hypothesis, not confirmed.
- White (1968) Plate 2's real, scaled west-east cross-sections
  (Low Terrace/GS-1; South Steamboat well) rendered and saved as a
  future Leapfrog-section/georeferencing candidate.
- **Fixed a real citation-key swap** in `references.bib`: `white1968`
  was actually the 1964 paper (PP 458-B); renamed to `white1964b`,
  and three chronology-table citations that had the two papers
  backwards were corrected.

### Phase 3: gas-informed parent-fluid reconstruction and flowpath trace
- **New `scripts/phreeqc/15_gas_informed_parent_fluid.R`**: steam-loss
  correction (Giggenbach Na/K reservoir temperature -- not quartz,
  which sits below measured temperature here per Session 16's
  established finding -- plus a saturated-steam-table enthalpy
  balance) and gas add-back (`GAS_PHASE` at reservoir saturation
  pressure, seeded with NV26-1's air-corrected CO2:H2S ratio).
  Reconstructed both the fissure (816/SBF_0001) and resort-tank
  (815/SBW_0002) parent fluids using the same NV26-1 gas (no gas
  sample exists at the tank). Real result: the two reconstructed
  parents converge to within 2.1% on chloride (781 vs. 797 mg/L),
  tighter than their raw measured values (815 vs. 849 mg/L) --
  consistent with (not proof of) a shared deep source.
- **New `scripts/analysis/fluid_evolution_flowpath.R`**: full real
  flowpath (parent fluids -> measured fissure/resort discharge ->
  nearby well SBW_0001 -> Steamboat Creek SBRR -> downstream SBBV)
  tracking Cl/Na/SO4/SiO2/B/pH/SI/geothermometry/d18O/d2H -- all real
  data. Cl/Na/SiO2/B decline monotonically along the flowpath;
  calcite scaling risk increases downstream; quartz geothermometer
  declines smoothly (99-118 -> 53-62 deg C); Na/K gives implausible
  195-255 deg C at the two dilute creek stations (a known,
  already-documented artifact, shown for transparency not as a real
  estimate); the three real thermal points' Na/K reservoir
  temperatures span only 7.1 deg C (CV 2.1%); d18O/d2H show both
  creek stations isotopically depleted and close together, consistent
  with the real thermal inflow being too small a fraction of
  streamflow to shift the creek's bulk isotope signature even while
  shifting its chloride.
- **New conceptual flowpath figure** (`build_lst_conceptual_
  flowpath_figure()`): schematic parent fluid -> degassing -> three
  real discharge points -> shallow mixing -> SBRR -> White's own
  documented ~100 gpm "unseen" LST inflow -> SBBV -> downstream
  logger/gauge. Degassing-vs-seepage framing (discrete point sources
  on the western terrace margin vs. diffuse creek-channel seepage) is
  an explicitly qualitative read of the shared TIR imagery, not a
  digitized layer.
- **Real PHREEQC inverse modeling with the parent fluid as an
  end-member**: 0 feasible models found for both real targets
  (SBW_0001, SBW_0002) -- traced to the same tiny (~1e-9) numerical-
  residual PHREEQC quirk on an unused trace redox couple already
  documented in this project's Session 14 synthetic self-test, not a
  geochemical rejection.

### Database-sensitivity investigation and root cause
- Swept all 6 registered PHREEQC databases (phreeqc, llnl, wateq4f,
  pitzer, sit, minteq) against both parent-fluid reconstructions
  (`data/derived/phreeqc/parent_fluid_database_sensitivity.csv` + new
  figure `parent_fluid_database_sensitivity.png`). `phreeqc.dat`/
  `wateq4f.dat` converge where LLNL fails for the resort tank, but
  land on a dramatically more acidic pH (~2.0-2.1) than the fissure's
  own result (~5.5-5.7, where all three agree) -- initially reported
  as an open, unresolved database-sensitivity finding.
- **Root-caused via controlled PHREEQC experiments, not guessed**
  (`data/derived/phreeqc/parent_fluid_pH_sensitivity_root_cause.csv`):
  ruled out boron first (swapping it in/out of the fissure's solution
  changes final pH by <0.01 units; boron is excluded from the resort-
  tank solution only because including it prevents even the *initial*
  solution from converging, a separate, already-known issue). Isolated
  the real cause: the two samples' different **measured field pH**
  (9.0 for the resort tank vs. 8.3 for the fissure). Re-running the
  resort tank's exact real chemistry with only its starting pH changed
  to 8.3 converges cleanly on all three databases and lands within 0.1
  pH units of the fissure's result (5.53-5.64). Mechanistically: a
  solution starting at pH 9 has already converted most alkalinity to
  carbonate rather than bicarbonate, leaving far less buffering
  capacity before the same imposed gas load drives it acidic.
- **Follow-up test, requested by the user**: scaled the imposed
  `GAS_PHASE` moles to each sample's own alkalinity instead of a fixed
  10 mol for every sample (calibrated so sample 816 still gets ~10
  mol; `total_gas_moles = NULL` now triggers this by default, pass a
  number to override). Since 815's alkalinity is only ~6% higher than
  816's, this barely changes the imposed load (10.56 vs. 10.00 mol)
  and the result is essentially unchanged (LLNL still fails; phreeqc/
  wateq4f still ~pH 2) -- a real, useful negative confirmation that
  gas-load sizing is not a contributing factor, leaving starting pH as
  the sole identified driver
  (`data/derived/phreeqc/parent_fluid_gas_load_scaling_test.csv`).

### Hydraulic conductivity, AQTESOLV, and MODFLOW advisory section
Written into both `manuscript/00_thesis_proposal.qmd` and
`03_methods.qmd` as a staged, honest plan: near-term, well logs/
lithology inform *which samples are plausible end-members* (a
compartment-grouping role), not a K field; reference-only T/S values
from Sorey & Colvard (1992, ~1,250-9,500 ft2/day) and Collar & Huntley
(1990, spring 42w, ~3,000 ft2/day); future work (explicitly out of
scope) is a real AQTESOLV analysis once real pump-test data exists
(a concrete opportunity given the user's own groundwater hydrology
coursework), then a MODFLOW grid/zonation build using the existing
Leapfrog exports, with MODFLOW and PHREEQC framed as complementary
(flow/transport vs. reaction chemistry along a flow path), not a
single coupled model.

### Thermal-imagery sourcing
Checked the Lindsey et al. (2026) paper on file (no data-availability
statement) and searched online for a public NBMG/Stanford repository
hosting the drone TIR survey rasters -- found none. Confirmed this is
unpublished, internal NBMG monitoring data; the only path forward is
asking the NBMG team (Cary Lindsey et al.) directly for the GeoTIFF
files.

### Manuscript verification
All edits re-rendered after every change: `00_thesis_proposal.qmd`
(html + pdf, 20 sequential figures, 0 citation errors),
`01_introduction.qmd`, `03_methods.qmd`, `04_results.qmd`,
`05_discussion_and_future_work.qmd` all render cleanly. Two real
`show_fig()`-chunk-closure bugs (a `)`/closing-fence pair accidentally
left out of two insertions) were introduced and caught/fixed via a
render-then-inspect cycle before being left in a broken state.

### Not done this session
No fault-trace digitization (still blocked on the user's own ArcGIS
work); no real AQTESOLV/MODFLOW build (no pump-test data exists);
DEMO database untouched; the resort-tank parent fluid's gas-
equilibration step still does not converge with LLNL (worked around
by reporting the limitation, not forcing a fix); thermal-imagery
raster files still not on disk. This session's file changes are
committed and pushed to git immediately following this entry (see
commit history for the exact hash) -- includes `git add -f` for the
new gitignored `data/raw/arcgis/excel ingest/white_geyser_features_
clean.csv`, the source `.xlsx`, and `data/raw/historical/
nbmg_timeline_2022_2025.csv`, per this project's standing convention
for hand-maintained files under the blanket-ignored `data/raw/`.

## Session 54 (2026-10-25, continued): manuscript/notebook correction
pass for the Session 30 false "inverse model succeeded" claim; bounded
phase/uncertainty exploration for the SBW_0001 inverse model

Two follow-ups per explicit user request, now that Session 53 confirmed
the original Session 30 "real inverse model found a feasible solution"
claim was a false positive caused by a real parser bug.

- **Corrected every real instance of the false claim found by a
  project-wide grep**: `manuscript/00_thesis_proposal.qmd` (the
  "Mixing and inverse modeling" Methods paragraph -- now states both
  real inverse runs report zero feasible models and explains the
  parser-bug correction), `manuscript/03_methods.qmd` (two parallel
  spots, same correction), `manuscript/02_geochemical_background.qmd`
  (the "methodological note" on the inverse-modeling parser gap --
  corrected from "found a feasible solution [just unparsed]" to "found
  0 feasible models [confirmed by rechecking PHREEQC's own summary
  line]"), `notebooks/06_phreeqc_geochemical_modeling.qmd` (the
  "real, documented gap" paragraph describing the Session 30 Soccer
  Field run -- rewritten as an explicit correction, with a forward
  note that the newer SBW_0001/SBS_0001 attempts aren't yet
  incorporated into this notebook's own text), and `ROADMAP.md` (the
  roadblocks table row and the "near-term directions" bullet, both
  updated from "needs a parser fix" to "needs a real feasible solution
  to exist before there's anything to parse").
  **Deliberately left alone**: `notebooks/07`'s "PHREEQC: next steps"
  table (a forward-looking item written before Session 30's run was
  ever attempted, doesn't itself make the false claim) and
  `notebooks/08`'s "genuinely blocked on more data" framing (already
  accurate, doesn't claim success); the website (`website/results.Rmd`)
  is pre-existing stale text describing the mixing/inverse workflow as
  entirely synthetic-only, which is a separate, larger staleness issue
  than this specific correction and was not touched.
- **Verified end-to-end**: `02_geochemical_background.qmd`,
  `03_methods.qmd`, and the full `00_thesis_proposal.qmd` all re-render
  cleanly to HTML after the corrections (0 citeproc warnings); a
  `grep -c $'\r\r'` check on all five edited files confirmed no CRLF
  corruption was introduced via the usual readLines/writeLines
  round-trip used on these CRLF files.
- **Bounded phase/uncertainty exploration for the SBW_0001 inverse
  model** (per explicit request, to see if a 4th/5th candidate phase
  resolves the remaining Ca residual at 10% uncertainty): tested
  Calcite+Dolomite+Quartz (silica, since SBW_0001's real Si=70 mg/L is
  notably lower than the fissure's 106.5 mg/L, a plausible real silica
  sink) with Ca added to the explicit `-balances` list, and with Mg
  dropped from it (reasoning: Dolomite's own stoichiometry should
  already tie Mg to the mass balance, so explicitly re-balancing it
  might be redundant/over-constraining). **Result: identical residual
  every time** (Ca eps+ = 1.664735e-04, to the exact same precision,
  regardless of which phases or balance elements were varied) -- this
  confirms the blocking constraint is a genuine Ca-specific
  infeasibility at this uncertainty level, not a missing-phase or
  missing-balance-element gap. A true PHREEQC ion-exchange term is not
  applicable here: `INVERSE_MODELING`'s mass-balance framework works
  through mineral/gas phases, not `EXCHANGE` blocks (that's a forward-
  model-only PHREEQC concept), so this candidate from the original
  request was ruled out as not implementable within this framework,
  not simply untried.
- **A real, concrete near-feasibility point found via a fine-grained
  uncertainty scan** (11%, 12%, 13%, in addition to the already-tried
  5/10/15%): at **11%**, the residual shrinks further to a single,
  very small Mg eps+ of 5.05e-05 (smaller than the 10% run's Ca
  residual) -- genuinely on the edge of feasibility. At 12% and above,
  the solver becomes numerically unstable again (residuals jump back
  up across Cl, Mg, Alkalinity, C(4), Ca, K, Na, and pH simultaneously,
  plus a new "Dissolution/precipitation constraint not satisfied"
  error) -- the same non-monotonic fragility already documented at 15%
  in Session 53, now confirmed to set in specifically between 11% and
  12%, not gradually. **Explicitly not chased further**: continuing to
  search for a single "just right" uncertainty value that happens to
  clear a residual already at the 1e-5 noise floor would be tuning
  toward a predetermined answer, not a defensible modeling choice --
  reported as a real, bounded finding (SBW_0001 sits right at the edge
  of two-end-member-plus-carbonate feasibility, closest around 10-11%
  uncertainty) rather than declared solved.
- Exploratory runs were done directly against a scratch database copy
  via `format_phreeqc_inverse_input()`/`run_phreeqc()` called manually
  (bypassing `run_phreeqc_inverse()`'s database-writing wrapper, since
  no run found a real feasible solution to store) -- raw `.pqi`/`.pqo`
  files left in `phreeqc/runs/inverse/explore/` (gitignored, consistent
  with how every other PHREEQC run's I/O is handled in this project).
  **No changes made to the real database this session** -- purely a
  documentation correction plus a read-only modeling exploration.
- **Not done**: `run_phreeqc_inverse()`'s production wrapper still
  doesn't expose `balance_elements`/custom per-element uncertainty as
  parameters (only `format_phreeqc_inverse_input()` does) -- adding
  that would make this kind of exploration easier to do through the
  normal config-file path next time, flagged as a small future
  convenience improvement, not attempted here.

## Session 53 (2026-10-25, continued): SBRR as the real dilution
reference, a real PHREEQC inverse-model false-positive bug found and
fixed, and an honest null inverse-modeling result

Direct follow-up per explicit user correction: use SBRR's own real
water chemistry as the mixing/dilution reference instead of "a random
spring we don't know" (Jumbo Grade Spring, flagged last session as
having no coordinate on file), and run a real forward model AND a real
inverse model with this corrected end-member.

- **SBRR (sample 819, Steamboat Creek @ Rhodes Road) confirmed real,
  complete, and PHREEQC-eligible**: Cl=17.1 mg/L, Ca=17.95, Mg=6.5,
  Na=17.0, SO4=4.0, Alkalinity=112.14 mg/L, pH=7.9, field
  temperature=59.4 C. Explicitly **not** a pure meteoric water -- its
  own elevated temperature and Cl confirm it already carries a real
  thermal signature from sitting close to the field -- documented as a
  conservative (not theoretically pure) dilution reference everywhere
  it's used (`mixing_config.csv`, `inverse_config.csv`, both figure
  captions and node labels).
- **New real mixing run**: `lst_fissure_sbrr_2026` added to
  `data/raw/phreeqc/mixing_config.csv` (thermal=816 fissure,
  meteoric=819 SBRR); the superseded `lst_fissure_jumbograde_2026` row
  disabled (`enabled=FALSE`) rather than deleted, preserving the
  record. Verified on a scratch copy first, then applied to the real,
  backed-up `geochem_operational.sqlite` (backup:
  `database/archive/geochem_operational_pre_sbrr_mixing_<timestamp>.sqlite`)
  -- new `mixing_run_id`, 8,229 `PHREEQC_Mixing_Results` rows.
- **Real, previously-undiscovered PHREEQC inverse-modeling parser bug
  found and fixed.** Adding two new real inverse-model config rows
  (`lst_sbw0001_sbrr_2026` target=SBW_0001, `lst_sbs0001_sbrr_2026`
  target=SBS_0001; end-members 816+819; phases Calcite+Dolomite) and
  running them surfaced that `run_phreeqc_inverse()`
  (`scripts/phreeqc/11_run_phreeqc_inverse.R`) was reporting "1
  candidate solution(s)" for SBW_0001 purely because
  `parse_phreeqc_inverse_output()`'s heuristic regex parser still
  extracts rows (the echoed-back initial-solution compositions) even
  when PHREEQC's own raw `.pqo` summary explicitly says **"Number of
  models found: 0."** Confirmed by reading the raw `.pqo` file
  directly, which also showed real post-mortem residuals (Alkalinity,
  C(4), Ca, K all exceeding the 5% uncertainty bound) -- a genuine
  infeasibility, not the already-documented ~1e-9 trace-redox-couple
  numerical quirk from Session 14. The production `run_phreeqc_inverse()`
  function had never actually used the "Number of models found" check
  that `demo_inverse_model()`'s own self-test already did correctly --
  fixed to check it the same way, and to only write `PHREEQC_Inverse_Results`
  rows when a real model was found, with an honest "0 feasible models
  found... this is a real null result, not a parser gap" message
  otherwise. **This means the original Session 30 "1 real inverse
  model found" claim (model_id=1, Soccer Field target, Boyd end-members)
  is now suspect too** -- re-running that same config row with the
  fixed parser also reports 0 feasible models. The old stored
  `PHREEQC_Inverse_Results` rows for model_id=1 were left in place
  (historical record, not deleted), but this claim should no longer be
  treated as a confirmed real inverse-model success anywhere it's
  cited -- flagged here for a future correction pass through the
  manuscript text.
- **Real inverse-model attempts, all honest nulls**: SBW_0001 (fissure
  + SBRR, Calcite+Dolomite, 5% uncertainty) -- 0 feasible models
  (Alkalinity/C(4)/Ca/K residuals exceed bounds). Tried loosening to
  10% as one bounded follow-up check: residuals shrink to a single
  small Ca excess (1.66e-4), very close but still technically
  infeasible; 15% destabilizes the solver entirely (residuals jump to
  ~1e4, a real numerical instability, not a path toward convergence) --
  stopped tuning there rather than continuing to search for a "yes."
  SBS_0001 (same end-members/phases) hard-fails outright ("Not possible
  to balance solution 3 with input uncertainties"). Both are real,
  reported null results, not hidden or glossed over.
- **Forward model (MIX-block/mixing-fraction curve) succeeded cleanly**
  with the new SBRR end-member -- rebuilt
  `forward_mixing_model_validation.png` and `lst_flow_network_graph.png`
  with SBRR replacing Jumbo Grade Spring throughout (function default
  args, node labels, captions, doc comments). Real result pattern
  unchanged from the Jumbo-Grade-based version: SBW_0001 remains the
  clear outlier (well above the curve on Calcite/Dolomite SI), while
  the three real LST springs sit much closer to it.
- **Fissure's dual deep-source/lateral-outflow character noted directly
  in the network figure**, per user clarification: the fissure is a
  shallow vent but may tap a deeper source than even the springs see
  via mixed fluids, and separately shows a real lateral-outflow
  component (2025 thermal-infrared imagery, elevated temperatures
  along the fissure trace near the eruption) -- added to the fissure
  node's own label rather than only stated in prose.
- **New standing action item**: "down the road," build updated plots of
  the full monitoring network's real Cl and water-level data from NDEP
  PRR and other literature sources -- explicitly deferred (not built
  this session, flagged as future work only).
- **Real CRLF-splice mistake caught and fixed mid-session**: two text-
  replacement edits to figure captions/subtitles silently dropped a
  backslash from several `\n` escape sequences (producing literal
  stray "n" characters mid-sentence in the rendered figures, e.g.
  "sample 819).nPoints" and "earlier Boydn"), caught by visually
  inspecting the rendered PNG (not just confirming the script ran
  without error) and fixed by rewriting the affected lines directly
  rather than patching further with more substitutions.
- **Verified end-to-end**: all three figures regenerated cleanly
  against the real, updated database; visually re-inspected after the
  text-corruption fix to confirm clean rendering.
- **Not done this session**: no retroactive audit/correction of
  Session 30's original "1 real inverse model found" claim anywhere it
  propagated into manuscript text (flagged above, not yet chased down);
  no attempt at a 3rd uncertainty value between 10-15% for SBW_0001
  (judged not worth further tuning); the "down the road" monitoring-
  network Cl/water-level plotting task not started.

## Session 52 (2026-10-25, continued): PHREEQC illustration figures,
Main Terrace exclusion, meteoric end-member corrected to Jumbo Grade
Spring, LST flowpath restructured to upgradient->downgradient

Follow-up to Session 51, covering three new publication-oriented
PHREEQC figures and then two rounds of real, user-driven corrections
to the underlying conceptual model.

- **Three new figures built** (`scripts/analysis/
  lst_phreeqc_illustration_figures.R`, wired into
  `build_manuscript_figures()`): a forward-mixing-model validation
  figure (real target chemistry vs. the real PHREEQC MIX-block
  conservative-mixing curve), a `ggraph`/`tidygraph` network diagram of
  the LST flow/mixing system, and a literature-sourced (White 1964,
  1968) aquifer depth-profile figure. Also caught and fixed a real,
  pre-existing dead-code bug in `build_manuscript_figures()`: a call to
  `build_conductivity_timeseries_figure()` had landed after the
  function's own `invisible(TRUE)` return, making it unreachable.
- **Real, substantive finding from the first version of the forward-
  mixing figure**: SBW_0001 sits well above the pure-mixing curve for
  Calcite/Dolomite SI (using Boyd Domestic Well as the meteoric
  end-member), while SBW_0002 sits on-curve for carbonates but off-
  curve for pH -- independently corroborating the already-documented
  pH-9 sensitivity finding from a completely different angle.
- **Investigated the SBW_0001 deviation directly** (per user request):
  compared Boyd Domestic Well against three other real candidate
  meteoric end-members on Ca/Mg/alkalinity residual fit. Boyd's own
  Ca (4.1 mg/L) and Mg (0.5 mg/L) are far too low for a plausible
  regional meteoric water -- a 2-end-member mix using Boyd under-
  predicts SBW_0001's real Ca by 21.5 mg/L and Mg by 4.4 mg/L (7-8x
  too low). **Jumbo Grade Spring** (sample 920, Mariner & Janik 1995,
  real measured pH=8/T=15C, Ca=95/Mg=18 mg/L) gives by far the best
  fit (alkalinity residual +7.9 mg/L vs. Boyd's +53.8; Ca/Mg flip to a
  modest *over*-prediction, consistent with the water having
  subsequently precipitated a small amount of calcite+dolomite along
  the flow path -- matching its own measured supersaturation).
- **Also discovered**: Boyd Domestic Well sits essentially due north of
  the fissure at the *identical* longitude (-119.7399) -- not
  southwest/west of Steamboat as a true upgradient meteoric recharge
  source should be, per White's own documented Carson/Virginia Range
  mountain-front recharge direction. **Checked for a better-positioned
  candidate and found none**: Jumbo Grade Spring (and the other
  regional springs checked) have NO coordinates on file in this
  database at all -- this project currently has zero geolocated
  southwest/west groundwater samples. Jumbo Grade Spring is used as the
  best available REAL CHEMISTRY match, with its assumed upgradient
  position flagged explicitly as unconfirmed everywhere it's used
  (`mixing_config.csv`, both figure captions, node labels).
- **"Hot spring 6" and GS-5 confirmed NOT Low Terrace features, per
  direct user question.** This project's own `Locations` row already
  labels the former `"Hot spring 6, main terrace ACEC"` -- literal
  Main Terrace. Re-read White (1964)'s actual text for GS-5 (not
  relying on memory): it explicitly groups "GS-3, GS-4, and GS-5 drill
  holes on the Main Terrace" and separately places GS-5 "east of the
  crest of the Main Terrace." GS-1 (already established as the one
  real Low Terrace GS-well) is a different hole entirely -- the GS
  series spanned multiple sub-areas of the broader thermal field, not
  one terrace. Both were therefore **excluded** as downgradient
  targets.
- **Real Low Terrace springs identified as the correct targets
  instead**: SBS_0001, SBS_0002, SBS_0003, all with real coordinates
  sitting inside the same cluster as SBF_0001/SBW_0001/SBW_0002
  (39.38-39.39 N), unlike GS-5's seep (39.389, ~1 km further north).
  Elevation data independently confirms a real, monotonic downgradient
  sequence matching the user's own geographic read: SBW_0002 (1408.8 m)
  and SBF_0001 (1407.8 m, both upper LST, west side) > SBS_0002
  (1400.1 m) > SBW_0001 (1397.4 m, east bank/ag. field) ~ SBS_0001
  (1396.6 m) > SBS_0003 (1388.9 m, lowest).
- **Real PHREEQC mixing run executed** (not just a figure change):
  added `lst_fissure_jumbograde_2026` to
  `data/raw/phreeqc/mixing_config.csv` (thermal=816 SBF_0001,
  meteoric=920 Jumbo Grade Spring) and ran
  `run_phreeqc_mixing_from_config(con)` for real -- verified on a
  scratch copy first, then applied to the real, backed-up
  `geochem_operational.sqlite` (backup:
  `database/archive/geochem_operational_pre_jumbograde_mixing_<timestamp>.sqlite`).
  New `mixing_run_id` with 11,297 `PHREEQC_Mixing_Results` rows across
  the full ~754-sample Cl-fraction continuum. Real computed mixing
  fractions for the 4 targets against the new end-members: SBW_0001
  f=0.577, SBS_0002 f=0.777, SBS_0003 f=0.854, SBS_0001 f=0.887.
  **Known, pre-existing, not-yet-fixed limitation surfaced while
  running this**: the MIX-block code path
  (`format_phreeqc_mix_input()`/`format_solution_block()` as called
  from `10_run_phreeqc_mixing.R`) throws `"WARNING: Could not find
  element in database, SO4"` / `"SiO2"` on every single run (both the
  old Boyd-based run and the new one) -- these get silently zeroed
  rather than correctly mapped to `S(6)`/`SiO2`, the same class of bug
  already fixed for the main speciation path in Session 14/19. Since
  `SI_Calcite`/`SI_Dolomite`/pH (this figure's actual outputs) don't
  depend directly on SO4/SiO2, this wasn't blocking, but it is a real
  latent accuracy gap in the MIX-block path specifically, not yet
  fixed -- flagged for a future session.
- **Figure 1 (forward-mixing-validation) rebuilt**: now looks up its
  `mixing_run_id` dynamically by thermal/meteoric sample_id (not
  hardcoded), plots all 4 real downgradient targets (SBW_0001,
  SBS_0001, SBS_0002, SBS_0003) against the new Jumbo-Grade-based
  curve instead of the old 2-target Boyd-based one. **Sharper real
  finding than before**: SBW_0001 is now clearly the outlier (well off
  the curve on Calcite/Dolomite SI and pH), while the three real LST
  springs cluster much closer to the curve -- supporting the
  hypothesis that SBW_0001 taps a geochemically distinct aquifer
  (consistent with its real, physically-separated across-the-creek
  position) rather than sharing the same shallow mixing system as the
  LST springs.
- **Figure 2 (flow network) restructured**: flow direction now runs
  upgradient (fissure + resort well, upper LST, west side) through a
  new explicit "shallow LST mixing/degassing zone" node to the 4 real
  downgradient targets, replacing the old single `nearby_well->sbrr`
  edge (which wrongly implied SBW_0001 discharges directly into SBRR).
  The whole LST mixing zone now feeds Steamboat Creek collectively via
  the real "~100 gpm unseen LST inflow (White 1968)" estimate. Creek
  chain corrected to the real geographic order SBRR -> SBGG -> SBBV
  (SBGG, Geiger Grade, sits well upstream of SBBV -- the prior version
  had this backwards). Meteoric end-member node updated to Jumbo Grade
  Spring with its unconfirmed-position caveat in the node label itself.
- **Figure 3 (aquifer depth profile) reordered and extended**: columns
  now run South Steamboat Well -> GS-1 -> Steamboat well 4/SBW_0002,
  matching the real south-to-north latitude order the user identified
  (GS-1's own latitude, 39.3789, sits almost exactly between South
  Steamboat Well's 39.3779 and SBW_0002's 39.3797). Added a 5th column
  for the fissure (SBF_0001) with its own "no structured depth data on
  file" dashed box, positioned last (northernmost, per its real
  39.3824 latitude) and labeled "west side" to distinguish it from
  SBW_0001's east-bank position -- both now visually flagged as the
  real, concrete well-log data gaps on this flowpath.
- **Verified end-to-end**: all three figures regenerated cleanly via
  `build_lst_phreeqc_illustration_figures(con)` against the real,
  updated `geochem_operational.sqlite`; visually spot-checked each PNG
  directly (not just confirmed it rendered without error).
- **Not done this session**: no fix yet for the MIX-block SO4/SiO2
  element-mapping bug (flagged above); no attempt to geolocate Jumbo
  Grade Spring or any other southwest/west regional groundwater sample
  (would need a real field trip/GPS fix, not a database fix); no
  inverse-modeling or reaction-path (e.g. explicit calcite+dolomite
  mass-transfer) run yet against the new end-member pair -- a natural
  next step given SBW_0001's now-sharper deviation from pure mixing;
  the Monte-Carlo-excluding-ambient-air-records request from earlier in
  this session's conversation was not completed (superseded by this
  investigative thread) -- still open for a future session.

## Session 51 (2026-10-25): new conductivity shuttle readout ingested,
general retrieval-artifact QC detector built, Curti Barn coordinate
bug fixed, more White (1964/1968) background pulled into the thesis,
gas/parent-fluid narrative reorganized for readability

Continuation of the Lower Sinter Terrace / gas-informed parent-fluid
thread (Sessions 49-50), executed via an approved Plan-mode plan
(`.posit/assistant/plans/2026-10-25-1950-plan.md`).

- **New conductivity shuttle readout ingested**
  (`data/raw/conductivity/raw/ShuttleReadout10_12_26_10_11_18_AM_GMT-07_00/`,
  both loggers). `ingest_conductivity()`'s raw-directory glob is
  non-recursive and its file-level dedup is keyed on basename only, so
  the two shuttle CSVs (which reuse the existing top-level files'
  exact basenames) were copied into `data/raw/conductivity/raw/` with
  date-suffixed names (`Conductivity_Logger_1_20261012.csv`,
  `Conductivity_logger_2_20261012.csv`) rather than overwritten or
  silently skipped. Since the shuttle export re-exports the loggers'
  *entire* history (not just new readings), the ~14,100 rows/logger
  parsed from each file were mostly already-ingested duplicates --
  safe, since row-level dedup is independently keyed on
  `(logger_id, timestamp)`, not file identity. Verified on a scratch
  copy first (28,218 new rows, record extended from 2026-08-22 through
  2026-10-10), then applied to the real, backed-up
  `geochem_operational.sqlite` (backup:
  `database/archive/geochem_operational_pre_conductivity_oct2026_<timestamp>.sqlite`)
  with an identical result.
- **New general "end-of-record/start-of-record ambient-air-exposure"
  QC detector built** in `scripts/qc/qc_conductivity_checks.R`
  (Section 7), closing a gap flagged in the prior session's README
  writeup after the first manually-caught instance of this artifact
  (2026-08-22). Confirmed from the raw files that both loggers show
  the same physical phenomenon at **every** deployment boundary: a
  brief in-air reading right after a "Logged" relaunch marker, and an
  erratic decline-then-crash in the readings right before a
  retrieval/relaunch event (the 2026-10-10 download shows this as a
  ~7-reading ramp from 776.7 down to 75.9 uS/cm at SBGG, not just a
  single-point crash). The new detector: for every segment boundary
  (a `logger_event='Logged'` marker, or a gap exceeding
  `gap_multiplier x expected_interval_min`), scans a trailing/leading
  window for the first reading that drops below
  `ambient_drop_fraction` (default 0.85) of a baseline computed from
  the adjacent stable window, then flags that reading **and everything
  after/before it through the segment's own end/start** (an air-
  exposed sensor stays erratic until it's back in the water, not just
  at its single lowest point) -- requires the baseline itself to
  exceed `ambient_min_baseline_us_cm` (default 15) before trusting a
  relative-fraction comparison. **Validated by exact reproduction**:
  run against the real, newly-extended dataset, this detector
  reproduces all 5 of the already-manually-flagged 2026-08-22 rows
  *exactly* (same rows, same boundaries) with zero tuning toward that
  known answer, and additionally catches 2 new 2026-08-22 relaunch-air
  rows (previously unflagged) and the full 7+5-row 2026-10-10 tail
  excursion at both loggers (17 total flags, up from 5). Verified on a
  scratch copy first, then applied to the real database. The summary
  message and header doc-comment were both updated to describe the new
  check.
- **Swept `data/raw/` broadly for other un-ingested files**
  (temperature loggers, field/lab/isotope chemistry, NDEP/NDWR,
  airpressure/NOAA, photos) using `find -newermt` against each
  pipeline stage's own already-processed-file tracking -- confirmed
  nothing else was newer than what's already reflected in the
  database; conductivity was the only genuinely new data this round.
  (`data/raw/historical/torgersen_jenkins_1982_he_isotopes.csv`,
  initially flagged as a candidate during the sweep, turned out to
  already be wired into `scripts/analysis/gas_historical_comparison.R`
  and the thesis proposal from Session 49 -- a reference-only
  historical-comparison CSV, not a database-ingest target, consistent
  with the Nehring/Mariner & Janik gas-table pattern already
  established.)
- **Real bug found and fixed while reviewing the three White/Geyser
  Society coordinate discrepancies**: "Curti Barn Well (geothermal)"
  (`Locations.location_id=160`) had been silently given a **duplicate
  copy of the separate "Curti Domestic Well" (159) coordinate**
  (39.39436, -119.7396) rather than its own real point, when it was
  first registered from an NDWR owner-name match in an earlier session
  -- so the discrepancy CSV's comparison against location 159 was
  comparing the sheet's real "Curti Barn" digitization against the
  *wrong well's* coordinate entirely, not against its own. Fixed by
  giving location 160 the real NBMG Geothermal_Wells exact-name match
  for "Curti Barn Geothermal Well" (39.40524, -119.74316, Sec 21 T18N
  R20E) -- which sits only ~154 m from the sheet's own independent
  Mariner & Janik (1995) digitization, good agreement for a hand-
  digitized figure, confirming this is the right fix rather than a
  different wrong answer. Brown School (206 m) and Cox I-1 (577 m)
  were both left at their existing coordinates (exact NBMG name
  matches, Cox I-1 additionally corroborated by a footage/legal
  description) -- the sheet's points are hand-digitizations from
  Mariner & Janik's own figure and are within plausible digitizing
  error of both; logged as secondary references in each Location's
  `notes` rather than discarded.
  `data/derived/white_geyser_coordinate_discrepancies.csv` rewritten
  to record the resolution and reasoning for all three. Verified on a
  scratch copy first, then applied to the real database.
- **More White (1964, 1968) background material pulled into the
  thesis**, re-reading both papers via `pdftotext -layout` beyond the
  already-done Low-Terrace-specific review (notebook 07 section 4.7):
  regional basement geology (Mesozoic metamorphic basement intruded by
  Cretaceous granitics, >100 cubic miles of Cenozoic andesitic
  volcanism) and White's own topographic explanation for why the
  Steamboat Springs fault zone specifically localizes the thermal area
  (the lowest-elevation available fault, not a special structural
  property); a documented history of natural geysering at Steamboat
  back to **1860-1862** (De Quille 1876, "the first published record of
  geyser observations in the United States") through Laur (1863),
  LeConte (1883), Becker (1888-89), Lindgren (1903-05), Jones
  (1912-14), and Gianella's 1939 account of wells erupting stibnite
  from depth -- real historical precedent that the 2025 Lower Sinter
  Terrace eruption is the latest instance of a pattern documented
  continuously for over 160 years, not an unprecedented event; and
  White's own 1968 pre-boiling parent-fluid chemistry (175 C, Cl
  800-820 ppm, used as a conservative tracer for total system heat
  flow via the same stream-monitoring logic Sorey's chloride mass-
  balance method would use more than two decades later) -- a striking,
  explicitly-noted match to this project's own 2026 gas-informed
  parent-fluid chloride reconstruction (781-797 mg/L). White's own
  heat-source interpretation (a large, ~50 km^3, slowly-cooling magma
  chamber providing conductive heat for >=100,000 years, "no new magma
  directly involved") is also now cited alongside Arehart et al.
  (2003)'s later, partly-differing magmatic-heat-source evidence,
  without adjudicating between them -- both views agree the heat
  source itself is a long-lived, persistent feature, which is the
  point actually relevant to this proposal's redistribution-vs-new-
  source question. Added to `manuscript/02_geochemical_background.qmd`
  (new "Regional setting, exploration history, and heat source"
  section) and `manuscript/00_thesis_proposal.qmd`'s Previous Work
  section, plus a new 1860-1862 chronology-table row in both
  `00_thesis_proposal.qmd` and `01_introduction.qmd`.
- **A planned thermal-infrared/mapped-feature overlay paragraph
  added** to `00_thesis_proposal.qmd`'s "Planned figures, not yet
  produced" section (confirmed again, directly, that no raster files
  exist anywhere under `data/raw/` as of this session) -- describes
  what the overlay would show (TIR surface thermal anomalies vs. the
  32 new White/Geyser Society points vs. the 51 real `SBO_*` field-
  survey points vs. other dated field observations) and what question
  it answers (reactivation along known pathways vs. migration to new
  ground), without attempting to build it.
- **The gas-informed parent-fluid/database-sensitivity/flowpath thread
  reorganized for readability** in `00_thesis_proposal.qmd`: the whole
  ~530-line "Preliminary results" section had no `##` subheaders at
  all (only bold lead-in sentences) -- added five new section headers
  throughout, plus an explicit "What this section covers, in sequence"
  callout (`::: {.callout-note}`) right at the start of the gas thread,
  recapping all six real steps (reconstruction -> convergence
  comparison -> 6-database sweep -> pH-9 root-cause -> inverse
  modeling -> flowpath trace) in one place so a reader (e.g. an
  advisor) doesn't have to reconstruct the story from six sessions'
  worth of incremental additions. Also fixed a stale Methods-section
  claim ("only one real mixing run and one real inverse-modeling run
  exist") that predated this session's second, gas-informed inverse
  run -- now correctly states one real mixing run and two real
  inverse-modeling runs, with a one-sentence description of how the
  second one differs and cross-references the Results section for
  detail.
- **New interpretive paragraphs added to
  `05_discussion_and_future_work.qmd`**: (1) the pH-9 database-
  sensitivity finding is generalized into a standing project-wide
  caveat -- any future PHREEQC pH/SI output for a high-pH (>=9) sample
  should be cross-checked across more than one thermodynamic database
  before being trusted, not just this one resort-tank case; (2) the
  null inverse-modeling result is explicitly reframed as "not yet
  tested successfully" (a known PHREEQC numerical-plumbing gap) rather
  than "tested and rejected" (a geochemical finding), with a concrete
  suggested fix (excluding the specific unused redox couple).
- **New figure**: `build_conductivity_timeseries_figure()` added to
  `scripts/analysis/manuscript_figures.R` and wired into
  `build_manuscript_figures()` -- full SBRR/SBGG record faceted by
  site, with `qc_flag='field_visit_disturbance'` rows highlighted in
  orange. Added to `00_thesis_proposal.qmd` (Figure 17 of 20) and a
  matching prose subsection in `04_results.qmd`. A combined "state of
  the LST conceptual model" summary figure (item (a) in the session's
  own task list) was considered and judged redundant with the three
  figures that already cover this ground
  (`lst_conceptual_flowpath.png`, `fluid_evolution_flowpath.png`,
  `parent_fluid_database_sensitivity.png`) -- not built, to avoid
  adding a fourth figure that would mostly repeat the other three. A
  map overlaying White/Geyser points, `SBO_*` points, and TIR imagery
  (item (b)) was described only, not built, per the still-missing
  raster files (see above).
- **Road-ahead section added** to `05_discussion_and_future_work.qmd`
  ("Immediate next steps, given this session's new data"): start the
  calibration sampling campaign now rather than waiting (confirmed,
  directly against the database, that zero real chloride samples
  overlap the logger deployment window even after this session's
  three-month extension); keep both conductivity loggers on the same
  download cadence as the temperature-logger network; restate the
  Collar & Huntley fault-digitization and NDEP/NBMG data-request items
  as still the two biggest blockers, unchanged by this session; revisit
  the inverse-modeling numerical quirk as a small, bounded next fix.
  Roadblock bullet 1 (chloride-conductance calibration) updated with
  this same concrete, dated confirmation.
- **Verified end-to-end**: all three manuscript formats (html/pdf/docx)
  for `00_thesis_proposal.qmd` re-rendered cleanly (0 citeproc
  warnings, 0 undefined citations) after every change; standalone
  renders of `01_introduction.qmd`, `02_geochemical_background.qmd`,
  `04_results.qmd`, and `05_discussion_and_future_work.qmd` all
  confirmed clean too. New PDF figures visually spot-checked via
  `pdftools::pdf_convert()` (the recap callout and the new conductivity
  figure both render correctly, as Figure numbers 7 and 17
  respectively in final document order).
- **Per explicit user instruction, `data/raw/conductivity/README.md`'s
  recently-added verbose, session-log-style "Known limitations"
  bullets were removed** and replaced with concise, durable, reference-
  style statements (the retrieval-artifact phenomenon is real/
  recurring/now auto-detected; the current record's real end date;
  the calibration gap's current status) -- no longer narrates when or
  how each fact was discovered.
- **Not done this session**: no GeoPackage re-export (the Curti Barn
  coordinate fix and the new conductivity data would both be reflected
  in a re-export, worth doing on the next full pipeline run); no DEMO
  database rebuild; no attempt to fix the inverse-modeling numerical
  quirk itself (flagged as a next step, not attempted); this session's
  file changes are committed and pushed to git immediately following
  this entry (see commit history) -- includes `git add -f` for the two
  new, gitignored, date-suffixed conductivity CSVs under
  `data/raw/conductivity/raw/`, per this project's standing convention
  for hand-maintained/raw files under the blanket-ignored `data/raw/`.

## Session 55 (2026-10-25, continued): forward PHREEQC REACTION-path
titration built, run for real against SBW_0001

Direct follow-up to the prior session's roadmap scoping: built the
forward reaction-path titration recommended as the next step once every
real inverse-modeling attempt against SBW_0001 found zero feasible
solutions. Executed via an approved Plan-mode plan
(`.posit/assistant/plans/2026-10-25-2233-plan.md`).

- **New schema**: `database/schema/23_reaction_path_schema.R` --
  `PHREEQC_Reaction_Path_Runs`/`PHREEQC_Reaction_Path_Steps`, long-format,
  mirroring `PHREEQC_Mixing_Runs`/`PHREEQC_Mixing_Results`. New
  `scripts/phreeqc/16_reaction_path_titration.R`
  (`format_phreeqc_reaction_path_input()`, `run_reaction_path_titration()`,
  `summarize_reaction_path_fit()`, `demo_reaction_path_titration()`).
  Method: `SOLUTION 1`/`SOLUTION 2` (thermal/meteoric) + `MIX 1` at the
  real, already-stored conservative mixing fraction + `SAVE SOLUTION 3`,
  then `USE SOLUTION 3` + a `REACTION 1` block titrating the named
  phases (default Calcite + Dolomite) across a range of cumulative
  reaction-progress values (mol; negative = net precipitation, positive
  = net dissolution).
- **Real PHREEQC `REACTION`-block syntax confirmed empirically before
  writing any production code** (interactive `executeCode` testing
  against the real installed PHREEQC 3 executable, not guessed from
  memory): the step-amounts line must be a bare, space-separated list
  of numbers with NO `-steps` keyword -- using `-steps` with more than
  one value, even identical repeated values, fails outright
  ("To define equal increments, only one reaction increment should be
  defined"). The bare list IS the cumulative reaction progress at each
  step directly, not a per-step increment. Each phase listed is
  titrated by the SAME reaction-progress amount independently (so
  `Calcite 1`/`Dolomite 1` at progress x consumes/produces x mol of
  EACH phase, 2x mol Ca total for that pair). `SELECTED_OUTPUT`'s
  `state` column is right-padded with whitespace in the real tab-
  delimited output (`"       react"`, not `"react"`) -- a real,
  previously-undocumented quirk that silently produced zero parsed rows
  until `trimws()` was added; caught immediately by testing against a
  real PHREEQC run rather than assumed to work from the input syntax
  alone.
- **A real, self-corrected bounds-estimation bug found via the first
  real run against SBW_0001**: a first version of
  `.estimate_reaction_bounds_mol()` used a symmetric default range
  (safety-scaled from the mixed fluid's own Ca/Mg/Alkalinity pool, which
  IS a real physical limit on the negative/precipitation side -- removing
  more than the available pool hard-stops PHREEQC outright, confirmed
  directly). The real best fit for SBW_0001 landed exactly at the
  positive edge of that symmetric range -- an artifact of the bound, not
  a real optimum, confirmed by manually widening the positive side alone
  and finding a genuine interior RMSE minimum at roughly 2.5x the
  symmetric magnitude. Fixed by making the default range intentionally
  ASYMMETRIC (`POS_MULTIPLIER = 6`, since dissolution faces no equivalent
  pool-exhaustion limit from the solution's own current contents) and
  adding an explicit edge-of-range warning to `summarize_reaction_path_fit()`
  so this can't recur silently for a different sample. Re-verified: the
  new default finds the same real interior minimum (step 21 of 41,
  RMSE=22.9%) with no edge warning.
- **Config-driven pipeline wiring**, mirroring the existing mixing/
  inverse pattern exactly: `run_phreeqc_reaction_path_from_config()`
  added to `scripts/phreeqc/run_phreeqc_analysis.R`, reading
  `data/raw/phreeqc/reaction_path_config.csv` (new, one real enabled
  row: target=821/SBW_0001, thermal=816/SBF_0001, meteoric=819/SBRR,
  phases=Calcite;Dolomite). New `RUN_ANALYSIS$phreeqc_reaction_path`
  flag (default `FALSE`, consistent with every other optional analysis
  flag), wired into `run_pipeline.R` right after the existing inverse-
  modeling step, with its own `print_pipeline_help()` entry.
- **New figure**: `build_reaction_path_titration_figure()` added to
  `scripts/analysis/lst_phreeqc_illustration_figures.R` (4th figure in
  that file's sequence) -- 5-panel faceted plot (Ca, Mg, Alkalinity,
  Calcite SI, Dolomite SI) vs. net reaction progress, with SBW_0001's
  real observed Ca/Mg/Alkalinity as dashed reference lines and the
  best-fit reaction progress as a dotted vertical line.
- **Real result, verified on a scratch copy first, then applied to the
  real `geochem_operational.sqlite`** (no backup needed -- purely
  additive new tables, no existing data touched): the best-fit net
  reaction progress is a modest net DISSOLUTION of calcite+dolomite
  (~1.17e-4 mol combined), reducing the combined Ca/Mg/Alkalinity RMSE
  from ~45-48% at pure conservative mixing (reaction progress ~0) to
  ~23% at the best fit -- a real, substantial improvement over mixing
  alone, but alkalinity never fully closes even across the wide explored
  range. Chloride stays exactly conservative across every step (0.0000%
  variation), confirming the titration only moves carbonate species, as
  intended. Read together with the already-documented inverse-model null
  result: both agree that simple two-end-member-plus-carbonate mixing
  cannot fully explain SBW_0001, but real net carbonate dissolution
  along this flowpath is a genuine part of the answer, not a dead end.
- **Manuscript updated**: a new subsection in
  `manuscript/00_thesis_proposal.qmd`'s Methods/Results narrative (fixing,
  in the same edit, a pre-existing stray `)`/code-fence artifact found
  immediately adjacent to the insertion point -- a real, previously-
  unnoticed markdown bug, not introduced this session, now fixed), a
  lighter mirrored paragraph + figure in `04_results.qmd` (using this
  chapter's own established "figure below" convention rather than a
  `@fig-` crossref, since no figure in this standalone chapter uses one),
  and a new discussion paragraph + roadmap list item in
  `05_discussion_and_future_work.qmd`. All three re-rendered (html for
  the two chapters; html/pdf/docx for the master document) -- 0 citeproc
  warnings, 0 undefined citations, new figure confirmed as Figure 10 of
  21 in final PDF document order via `pdftotext`, caption text verified
  correct and complete.
- **`ROADMAP.md` updated**: new confirmed-finding bullet in Section 1,
  the Section 2 inverse-modeling roadblock row's "what unblocks it"
  column extended to note the forward alternative, and the Section 3
  near-term-directions bullet that originally proposed this work marked
  `~~struck through~~` as **Done 2026-10-25** with a concrete follow-on
  (run the same method against the three real LST springs, which sit
  much closer to the pure-mixing curve than SBW_0001).
- **Not done this session**: no re-run of the inverse model itself (a
  separate, already-documented limitation); no new field data, fault
  digitization, or well-log acquisition; no DEMO database rebuild; no
  GeoPackage re-export (this result isn't spatial); the forward method
  was not yet run against the three real LST springs (flagged as the
  concrete next step in both the manuscript and ROADMAP.md, not
  attempted here). This session's file changes are not yet
  committed/pushed to git.

## Session 55 continued (2026-10-25): forward titration run for real
against the three LST springs -- SBS_0001 shows a genuine, specific
tension no saturation-index-only view had surfaced

Direct follow-on, per explicit user instruction, to the SBW_0001 forward
reaction-path titration built earlier this session.

- **Three new real config rows** added to
  `data/raw/phreeqc/reaction_path_config.csv` (same fissure=816/
  SBRR=819 end-members, Calcite;Dolomite phases, auto-estimated
  bounds), targeting the three real Lower Sinter Terrace springs:
  SBS_0001 (825, stored mixing fraction 0.8860), SBS_0002 (820, 0.7744),
  SBS_0003 (822, 0.8521) -- all three fractions already existed from the
  earlier `lst_fissure_sbrr_2026` mixing run, not recomputed. Ran via
  `run_phreeqc_reaction_path_from_config(con)` against the real,
  already-backed-up `geochem_operational.sqlite` (no new backup needed
  -- purely additive new run_ids 3/4/5 in the same tables created
  earlier this session).
- **Real, genuinely mixed result -- does not simply confirm the earlier
  saturation-index-only read** (`forward_mixing_model_validation.png`,
  which only plots SI_Calcite/SI_Dolomite/pH and showed all three
  springs sitting much closer to the mixing curve than SBW_0001): using
  the full Ca/Mg/Alkalinity mass balance instead, SBS_0002 needs almost
  no reaction correction (pure-mixing RMSE 40.3% -> best-fit 39.4%,
  essentially flat, reaction progress only 1.02e-5 mol); SBS_0003 needs
  a small correction and fits well (27.7% -> 19.7%, the best of all
  four real targets, reaction progress 1.60e-5 mol); but **SBS_0001
  shows the WORST fit of all four even after titration** (60.3% ->
  44.5%, reaction progress 5.37e-5 mol) -- worse than SBW_0001's
  post-titration 22.9%, despite SBW_0001 needing more than double the
  reaction progress. Inspecting SBS_0001's own trajectory figure
  directly explains why: its real observed Ca sits well above the
  entire explored titration curve (never reached even at the range's
  positive/dissolution edge), while its real observed Alkalinity sits
  BELOW the curve at every explored point, including the most negative
  (net-precipitation) step the real Ca/Mg/C pool can physically support
  -- two demands pulling in opposite directions that a simple two-phase
  calcite/dolomite titration genuinely cannot reconcile, not an artifact
  of too narrow an explored range (confirmed no edge-of-range warning
  fired for any of the four runs; all four best-fits are real interior
  minima). Chloride stayed exactly conservative (0.0000% variation) for
  every one of the four targets, confirming this isn't a conservative-
  tracer-assumption artifact either.
- **Code changes**: `build_reaction_path_titration_figure()` (`scripts/
  analysis/lst_phreeqc_illustration_figures.R`) generalized from a
  SBW_0001-only hardcoded label to a real lookup covering all four
  targets (821/825/820/822), so it can be reused directly for any of
  them via an explicit `out_png` per call. New
  `build_reaction_path_fit_comparison_figure()` -- a dumbbell plot
  (pure-mixing RMSE vs. best-fit RMSE per target, all four real targets
  on one real, data-driven ranking) that is this follow-on's headline
  figure, plus a `reaction_path_fit_comparison.csv` summary table.
  `build_lst_phreeqc_illustration_figures(con)` now builds all four
  per-target trajectory figures (SBW_0001's original plus three new
  `reaction_path_titration_sbs000{1,2,3}.png` files) and the new
  comparison figure in one call.
- **Incidental, non-blocking note**: confirmed (via `cat -A`) that the
  multi-line `paste0()` calls inserted into
  `build_reaction_path_titration_figure()`'s `subtitle`/`caption`
  earlier this session ended up with literal embedded newline
  characters in the source file rather than `\n` escape sequences --
  the same CRLF-splice class of issue flagged repeatedly elsewhere in
  this project, this time self-inflicted via a `readLines(textConnection(...))`
  round-trip. Confirmed functionally harmless (a literal newline inside
  an R string literal is equivalent to `\n` at runtime; the file parses
  cleanly and the already-reviewed figure output wraps its caption text
  correctly) -- left as-is rather than respliced, since fixing it purely
  cosmetically carried real risk of reintroducing a genuine break for no
  functional benefit.
- **Manuscript updated**: a new subsection + `@fig-reactionpath-comparison`
  figure added to `manuscript/00_thesis_proposal.qmd` right after the
  existing SBW_0001 reaction-path subsection, a lighter mirrored
  paragraph + figure in `04_results.qmd` (this chapter's established
  "figure below" convention, no crossref), and
  `05_discussion_and_future_work.qmd`'s list item 6 (the item that
  originally proposed this exact follow-on) marked `~~done~~` with the
  real result, plus a new list item 7 proposing the concrete next step
  (work out what is specifically different about SBS_0001 -- a candidate
  phase beyond carbonate, a different meteoric end-member, or real
  additional chemistry there). All three re-rendered (html for the two
  chapters; html/pdf/docx for the master document) -- 0 citeproc
  warnings, 0 undefined citations/markers, new figure confirmed as
  Figure 11 of 22 in final PDF document order via `pdftotext`, with
  every subsequent figure number shifted by exactly one and no gaps.
- **`ROADMAP.md` updated**: new confirmed-finding bullet in Section 1
  (the SBS_0001 tension, written up in full), and the Section 3
  near-term-directions bullet (which had proposed exactly this follow-
  on) extended with its own `~~done~~` marker and the real result plus
  a pointer to the new SBS_0001-specific follow-up.
- **Not done this session**: no attempt yet to resolve SBS_0001's
  specific calcium/alkalinity tension (flagged as a concrete next step
  in both the manuscript and ROADMAP.md, not attempted here -- would
  need a third candidate phase, a different meteoric end-member, or new
  field chemistry at/near this spring); no DEMO database rebuild; no
  GeoPackage re-export (not spatial). This session's file changes are
  not yet committed/pushed to git.

## Session 55 continued (2026-10-25, part 3): SBS_0001 sensitivity tests
(Anhydrite/Gypsum/Fluorite phases, alternate meteoric end-members),
SBW_0002 as a titration target, proximity map, Piper diagram,
assumptions/limitations added to the proposal

Direct follow-up per explicit user request, executing all five items
from the prior turn's advisory answer plus the requested assumptions/
limitations writeup.

- **Generalized the reaction-path code for arbitrary phases/elements**
  (`scripts/phreeqc/16_reaction_path_titration.R`): new
  `.REACTION_PATH_MW`/`.REACTION_PATH_STEP_PARAM_KEY`/
  `.REACTION_PATH_PHASE_STOICHIOMETRY` shared constants (real
  stoichiometry for Calcite/Dolomite/Anhydrite/Gypsum/Fluorite, not just
  the original Calcite/Dolomite special case); `.estimate_reaction_bounds_mol()`,
  `summarize_reaction_path_fit()`, and `build_reaction_path_titration_figure()`
  (in `scripts/analysis/lst_phreeqc_illustration_figures.R`) all
  generalized to use them -- the trajectory figure now builds its panel
  set dynamically from whichever elements/phases a given run actually
  used, instead of a hardcoded Ca/Mg/Alkalinity/SI_Calcite/SI_Dolomite
  list. Added a clamp (with an explicit warning) for mixing fractions
  outside [0,1] -- PHREEQC's MIX block cannot represent a negative
  fraction and hard-stops outright; needed for SBW_0002 (fraction 1.043).
- **Real, previously-undetected bug found while running the first
  Anhydrite/Gypsum tests, not a bug in any file on disk**: a stale,
  pre-fix `lab_analyte_map` object (`phreeqc_name = "SO4"`) was cached
  in the long-running R session's global environment from earlier work;
  `.phreeqc_analyte_map()`'s `if (!exists(...))` guard saw it and never
  re-sourced the real, already-corrected file (`phreeqc_name = "S(6)"`
  on disk since Session 19). Silently zeroed SO4/SiO2 in every SOLUTION
  block that session -- harmless for Calcite/Dolomite-only runs (which
  never touch SO4), but broke the new Anhydrite/Gypsum runs outright
  (negative-concentration errors, since the mixed solution had
  essentially zero real sulfate to react against). Fixed by removing the
  stale object and re-sourcing; all affected runs (6-11) deleted and
  cleanly re-run as 16-19 once fixed.
- **Real, second bug found and fixed via the Anhydrite+Fluorite trajectory
  figure**: `format_phreeqc_reaction_path_input()`'s `SELECTED_OUTPUT`
  `-totals` list never included F, so Fluorite's own effect on real
  fluoride was silently never checked by the fit -- found because the
  auto-detected panel set (from the generalization above) surfaced it
  immediately. Fixed by adding F to `-totals`; the two Fluorite-involving
  runs (Anhydrite+Fluorite, the combined test) were re-run afterward,
  which materially changed their real standing in the sensitivity
  ranking (see below) -- a genuine example of this project's own
  stated principle that results are conditional on what is actually
  checked, not just what phases are supplied.
- **Real SBS_0001 sensitivity-test results** (fixed Ca/Mg/Alkalinity
  basis, apples-to-apples across all seven variants): baseline 44.5%,
  +Anhydrite 40.3%, +Gypsum 40.3%, +Anhydrite+Fluorite 36.6%, alt-
  meteoric Jumbo Grade Spring 39.0%, alt-meteoric Tick Spring (919, a new
  real candidate identified this session -- SO4=143/Ca=100 mg/L, higher
  than Jumbo Grade Spring, same Mariner & Janik 1995 provenance, no
  coordinate on file) 33.4% (best on this fixed metric), combined
  (Anhydrite+Fluorite+Tick Spring) 35.7% pre-F-fix. After the F-bug fix
  above, honestly scoring the two Fluorite-containing variants on their
  own full chemistry (Ca/Mg/Alkalinity/SO4/F) flips part of the picture:
  Anhydrite+Fluorite/SBRR gets markedly WORSE (50.8%, fluorite does not
  actually explain real fluoride well), while the combined variant
  becomes the single best result of ANY tested (30.6%). None fully
  resolves the tension. New `build_sbs0001_sensitivity_figure()` (bar
  chart, all seven variants) and 7 new config rows in
  `data/raw/phreeqc/reaction_path_config.csv`.
- **SBW_0002 run as a reaction-path target for the first time**:
  clamped mixing fraction (1.043 -> 1.0, pure fissure end-member) gives a
  real combined Ca/Mg/Alkalinity error of only 4.6% at a tiny net
  precipitation -- by far the best fit of any real target tested on this
  flowpath, consistent with the fissure and resort tank already being
  documented as the two most chemically similar real points here
  (Session 2026-10-24's parent-fluid reconstruction, Cl agreeing within
  ~2%). `reaction_path_fit_comparison.csv`/figure extended to 5 targets.
- **New `scripts/analysis/lst_map_and_piper_figures.R`**: a real lat/lon
  proximity map (`build_lst_proximity_map_figure()`) confirming SBS_0001
  and SBW_0001 sit only 109 m apart (real haversine distance) yet show
  two of the most different fit behaviors on this flowpath -- a
  concrete, mapped instance of this project's own stated proximity-does-
  not-imply-chemistry principle. Required a real layout fix: the
  genuine lat/lon bounding box here is narrow and tall (lon span ~421 m,
  lat span ~1456 m), so a naive `coord_fixed()` inside a square panel
  left most of the canvas blank and clipped the title -- fixed by sizing
  the saved panel to the data's own real aspect ratio instead. A hand-
  rolled (no new package -- `ggtern` is unmaintained/often broken
  against current ggplot2) Piper trilinear diagram
  (`build_lst_piper_diagram()`), built directly from `PHREEQC_Solutions`'
  real mg/L values and each ion's real valence/molar mass, gives a real,
  honest NEGATIVE result for the sulfate hypothesis: SBS_0001 does not
  visibly separate toward the anion triangle's SO4 corner, since
  chloride dominates the anion budget too heavily for its real but
  modest sulfate excess (187 vs. 63-167 mg/L at the other targets) to
  show up in charge-equivalent percentage terms. The diagram still does
  real, useful work: SBRR correctly separates from the thermal cluster,
  and the thermal samples group together on both triangles, consistent
  with the facies clustering already established statistically.
- **Self-caught mistake, fixed before it reached a figure**: an early
  `grep()` returning two matches for the same search pattern, then
  assigning a single replacement string to `txt[idx]` with `idx` of
  length 2, silently overwrote `build_forward_mixing_validation_figure()`'s
  own `target_sample_ids` default (a different function) along with the
  intended `build_reaction_path_fit_comparison_figure()` edit. Caught
  immediately via a `Query requires 5 params; 6 supplied` error on the
  very next run (not a silent wrong-but-plausible result) and fixed by
  restoring the original 4-element default -- a reminder to index into a
  multi-match `grep()` result explicitly, not assume a pattern is unique.
- **Manuscript updated**: new "Forward reaction-path titration" and
  "Assumptions and limitations of the forward titration method"
  subsections added to both `manuscript/00_thesis_proposal.qmd` and
  `manuscript/03_methods.qmd` (four stated limitations: identical
  reaction-progress-per-phase titration, a fixed not jointly-fit mixing
  fraction, no lab-analytical-uncertainty propagation, and results being
  conditional on which candidate phases are supplied -- demonstrated
  concretely by the sensitivity test's own 44.5% to 30.6% range, not
  just asserted). New Results content (SBW_0002, the sensitivity test,
  the map, the Piper diagram, 4 new figures total) added to
  `00_thesis_proposal.qmd` and mirrored lighter in `04_results.qmd`;
  `05_discussion_and_future_work.qmd`'s list item 7 marked partially
  done with the real outcome, new item 8 added (the map/Piper pair's own
  implication: prioritize a real synoptic SBS_0001/SBW_0001 sample pair).
  All three formats (html/pdf/docx) re-rendered for the master document,
  html for both chapter files -- 0 citeproc warnings, 0 undefined
  citations/markers, new figures confirmed as Figures 11-14 of 25 in
  final PDF document order via `pdftotext`, all subsequent figures
  correctly renumbered with no gaps.
- **`ROADMAP.md` updated**: two new confirmed-finding bullets (SBW_0002,
  the stale-session bug), the SBS_0001 near-term bullet extended with
  the full real sensitivity-test outcome and marked partially done.
- **Applied to the real `geochem_operational.sqlite`** (no backup needed
  -- purely additive new `PHREEQC_Reaction_Path_Runs`/`Steps` rows, no
  existing data touched): 12 new runs total this continuation (run_ids
  16-27, after deleting and cleanly re-running the 6 runs affected by
  the stale-session bug).
- **Not done this session**: no attempt to collect real additional
  chemistry at or near SBS_0001 (would need a real field visit, not a
  database fix); no DEMO database rebuild; no GeoPackage re-export (none
  of this session's new tables/figures are spatial in the GIS-export
  sense). This session's file changes are not yet committed/pushed to
  git.

## Session 55 continued (2026-10-25, part 4): Piper diagram and proximity
map rebuilt for real publication quality, ported from the IGNIS project

Direct follow-up per explicit user request to improve plot quality,
specifically citing "ggtern and other code from ignis project ternary
diagrams." Checked the real IGNIS codebase first
(`C:/Projects/IGNIS/IGNIS_Geochem_Database_Directory/R/utils_plotting.R`,
a related prior project by the same author) rather than guessing: IGNIS
does **not** use ggtern anywhere (confirmed by grepping its full
codebase, zero hits) -- it hand-builds its own Piper-diagram and
Giggenbach-ternary geometry directly in ggplot2, because ggtern is
poorly maintained and frequently breaks against current ggplot2
releases. That hand-built approach, not ggtern, is what was ported.

- **`build_lst_piper_diagram()` rewritten wholesale**, porting IGNIS's
  own `piper_coordinates()`/`plot_piper()` geometry (real grid lines
  every 20%, rotated percent-tick labels on the outer triangle edges,
  a real shaded-and-labeled central water-type diamond with the four
  Piper/Hem classification quadrants -- Ca-Mg/HCO3, Ca-Mg/SO4-Cl,
  Na-K/HCO3, Na-K/SO4-Cl -- bold plotmath vertex labels for every ion,
  and a dedicated `.theme_piper()` ternary theme) in place of the
  prior turn's much plainer hand-rolled version (bare triangle outlines,
  no grid, no percent labels, no water-type diamond). Same real
  `PHREEQC_Solutions` mg/L chemistry and equivalent-weight factors as
  before (confirmed matching IGNIS's own `MEQ_FACTORS` table almost
  exactly), now colored by sample name via `fill` (filled `shape=21`
  points with a grey border, matching IGNIS's own point style) since
  this project has no prospect/feature_type concept to map onto IGNIS's
  dual fill+shape system.
- **`build_lst_proximity_map_figure()` reworked to fix the real layout
  bug** flagged by the user after the first version (title clipped
  against the panel edge, most of the canvas empty): both the panel's
  aspect ratio and the title/subtitle/caption wrap width are now
  derived directly from the real geographic extent (longitude/latitude
  span in meters) instead of a fixed guess, and the inline distance
  annotation box (which collided with point labels) was dropped in
  favor of a dashed connector line with the real distance stated in the
  caption only. Confirmed by inspecting the saved PNG directly, not
  just the console preview (see note below).
- **Real, documented caveat (not a new bug, a tooling limitation)**:
  this sandboxed R session's console/Plots-pane device always uses a
  small, roughly square fixed viewport regardless of the dimensions
  passed to a later `ggsave()` call, so `print()`-ing these
  intentionally wide (Piper) or narrow-and-tall (map) figures in this
  environment's console view still looks cramped/clipped even after
  the real fix -- confirmed by reading the actual saved PNG files
  directly (`output/figures/manuscript/lst_piper_diagram.png`,
  `lst_proximity_map.png`), which render correctly at their real,
  intended proportions. This is specific to how this tool displays a
  live plot device, not a defect in the figures themselves.
- **Real result, now clearly visible in the rebuilt Piper diagram**: all
  seven real flowpath samples fall in the Na-K/HCO3 quadrant of the
  water-type diamond except SBRR (visibly separate, lower on the
  diamond, consistent with its own real, more Ca-Mg/HCO3-leaning
  chemistry) -- the already-reported finding that SBS_0001 does not
  visibly separate toward the anion triangle's SO4 corner is unchanged
  by this visual upgrade; the real geometry just makes that comparison
  much easier to see and trust at a glance.
- **Other three figures** (`build_sbs0001_sensitivity_figure()`,
  `build_reaction_path_fit_comparison_figure()`,
  `build_reaction_path_titration_figure()` for SBS_0001/SBW_0002)
  regenerated with their existing, already-reasonable code (no
  structural changes needed -- their earlier console-clipping was the
  same device-viewport artifact described above, not a real figure
  defect, confirmed by re-inspecting their saved PNGs).
- **Not done this session**: no further Piper-diagram label-crowding
  polish attempted beyond `ggrepel`'s existing defaults (the diamond's
  Na-K/HCO3 quadrant has six of the seven samples clustered tightly,
  a real feature of the data, not something more repel force would
  meaningfully fix without distorting point positions); no DEMO
  database rebuild; no GeoPackage re-export. This session's file
  changes are not yet committed/pushed to git.

## Session 56 (2026-10-25, continued): REAL, SUBSTANTIAL field-temperature
unit bug found and partially fixed -- SESSION INTERRUPTED MID-FIX,
read this entire entry before doing anything else

Started from a user question ("does SBS_0001's temperature logger show
anything weird?") that led to a real, project-wide discovery: this
project's Fluke field thermometer reports in **Fahrenheit**, correctly
labeled "F"/"deg F" in `Field_Measurements.units` -- but nothing
downstream (`build_phreeqc_solutions()` in
`scripts/phreeqc/08_build_phreeqc_tables.R`, and every other direct
reader of `Field_Measurements.value`) ever checked the units column
before treating the raw number as Celsius. Confirmed, not guessed: SBRR's
own real continuous creek-temperature logger reads 10.8-27.5 C
seasonally; its "F"-labeled field reading of 59.36 converts to 15.2 C
(matches exactly), not 59.36 C (a physically implausible open-creek
temperature, which is what every PHREEQC run and every piece of prose in
this project has been using for SBRR's temperature for months). Five of
the other six real LST flowpath samples cross-check the same way against
their own co-located temperature loggers.

**This affects 86 real `Field_Measurements` temperature rows project-wide**,
confirmed via `SELECT units, COUNT(*) FROM Field_Measurements WHERE
parameter='temperature' GROUP BY units` (68 rows with units='F', 18 rows
with units='deg F' from the later U230-compiled-OCR batch). Includes, at
minimum: the 7 real LST flowpath samples (SBF_0001, SBRR, SBW_0001,
SBW_0002, SBS_0001/2/3) that the last ~6 sessions of PHREEQC reaction-path/
mixing/Piper-diagram work are built on; **SBBV** (the OTHER real
chloride-mass-balance creek station from Session 39's `chloride_mass_balance.R`
Q_TW=58.7 L/s calculation -- check whether this calc or its write-up
references SBBV's field temperature anywhere); SBS_0005, SBS_0006 (a
second fumarole-area location); and ~50 `SBO_000xx` steaming-ground
photo-survey points (Session 13) -- these last ones are probably not
PHREEQC-eligible (no major-ion chemistry), but their recorded
temperatures in any figure/table are still wrong as Celsius.

### What IS fixed and verified (safe, already applied to the real database)

1. **Root-cause fix at the point of entry**: `scripts/ingest/ingest_field.R`'s
   `meas_db` pipeline now converts any `temperature` row with
   units in `("f","deg f","degf","\u00b0f")` (case-insensitive) to Celsius
   before insert, setting `units = "deg C"`. This prevents the bug from
   recurring for any FUTURE field data ingested through this script.
2. **New idempotent retroactive migration**:
   `database/schema/24_fix_field_temperature_units_schema.R` -- converts
   any already-inserted Fahrenheit-labeled temperature row in place
   (`value = (value-32)*5/9`, `units = 'deg C'`). Naturally idempotent
   (a second run finds 0 matching rows). **Verified on a scratch copy
   first**, then applied to the real `geochem_operational.sqlite`
   (backed up first to
   `database/archive/geochem_operational_pre_temp_unit_fix_20261025_112747.sqlite`).
   Confirmed: all 592 `Field_Measurements` temperature rows now read
   `units='deg C'`, 0 rows remain mislabeled.
3. **Wired into `run_pipeline.R`**: `source("database/schema/24_fix_field_temperature_units_schema.R")`
   added right after the `23_reaction_path_schema.R` source line, in BOTH
   the initial-connection block and the DEMO-reset block (lines ~322 and
   ~423). Verified: file parses cleanly, no CRLF corruption introduced
   (`grep -c $'\r\r'` returns 0 for all three touched files).
4. **`PHREEQC_Solutions` rebuilt** (`build_phreeqc_solutions(con)`) against
   the real, now-corrected `geochem_operational.sqlite` -- confirmed the
   7 flowpath samples now show real temperatures: SBF_0001=67.0,
   SBRR=15.2, SBW_0001=70.9, SBW_0002=65.0, SBS_0001=47.78, SBS_0002=72.3,
   SBS_0003=39.6 (all deg C). This rebuild touches ALL 1593 samples
   project-wide (314 complete), not just these 7 -- so any other
   eligible sample whose temperature came from an "F"/"deg F" row is
   also now corrected in `PHREEQC_Solutions` itself (the *speciation
   results*, i.e. `PHREEQC_Results`/SI values, for those OTHER samples
   have NOT been re-run yet -- see below).
5. **Real PHREEQC speciation re-run for the 7 flowpath samples only**:
   `run_phreeqc_pipeline(con, sample_ids = c(816,819,821,815,825,820,822))`
   completed successfully (182 result rows stored, LLNL database,
   auto-recommended). This updates their real `PHREEQC_Results` (SI_Calcite,
   SI_Dolomite, etc.) to reflect the corrected temperatures.
6. **Real Cl-based mixing fraction re-computed and the MIX-block comparison
   re-run**: `run_mixing_fraction_analysis(con, 816, 819, tracer="Cl")` +
   `run_phreeqc_mixing(con, mixing_run_id)` completed as **mixing_run_id=6**
   (1452 fractions, 8229 `PHREEQC_Mixing_Results` rows, confirmed in the
   database). **Important, already-confirmed finding**: the five real
   target mixing fractions are numerically IDENTICAL to before the fix
   (SBW_0001=0.5714, SBS_0001=0.8860, SBS_0002=0.7744, SBS_0003=0.8521,
   SBW_0002=1.0426) -- expected and correct, since mixing fraction is
   computed purely from chloride, which the temperature bug never
   touched. Only the MIX-block's own predicted SI/pH trajectory (which
   DOES depend on temperature) actually changed.

### What is NOT yet done -- START HERE, in this order

1. **Re-run every reaction-path titration config row** via
   `run_phreeqc_reaction_path_from_config(con)` (sources:
   `scripts/phreeqc/16_reaction_path_titration.R`,
   `scripts/phreeqc/run_phreeqc_analysis.R`). This will create NEW
   run_ids (28+) using the now-correct `PHREEQC_Solutions` temperatures,
   superseding the stale run_ids 16-27 (all of which still reflect the
   WRONG pre-fix temperatures -- confirmed by checking
   `PHREEQC_Reaction_Path_Runs` directly: their `mixing_fraction_thermal`
   values match the unaffected-by-the-bug Cl-based fractions, but their
   underlying SOLUTION-block temperatures were wrong, so their SI/best-fit
   RMSE numbers need to be treated as stale until re-run). After
   confirming the new runs converge cleanly, **delete the stale
   run_ids 16-27** from `PHREEQC_Reaction_Path_Runs`/`_Steps` (mirrors
   this exact project's own established cleanup pattern from earlier in
   this same session, when a different stale-environment bug was found
   and the affected runs were deleted and cleanly re-run) -- do this
   `DELETE` step AFTER confirming the new runs look right, not before.
2. **Re-run the gas-informed parent-fluid reconstruction**
   (`scripts/phreeqc/15_gas_informed_parent_fluid.R`,
   `reconstruct_parent_fluid()` / `compare_fissure_and_resort_parents()`).
   This explicitly uses `T_discharge` sourced from
   `docs/data/geothermometer_by_site.csv` (itself built from the now-
   corrected `Field_Measurements`/`PHREEQC_Solutions` temperatures) for
   its steam-loss-fraction calculation -- the entire 2026-10-24
   "parent-fluid Cl agrees within ~2%" finding and the subsequent
   6-database pH-sensitivity investigation were built on the WRONG
   discharge temperature and need to be redone. Regenerate
   `docs/data/geothermometer_by_site.csv` first (check
   `scripts/analysis/manuscript_figures.R` or wherever this CSV is
   built/exported) so the parent-fluid script reads the corrected value.
3. **Check whether SBBV, SBS_0005, or SBS_0006 are PHREEQC-eligible**
   (`get_phreeqc_eligible(con)`) and, if so, whether their speciation
   results need re-running too -- not checked yet this session. Also
   grep the manuscript/notebooks for any place that cites SBBV's field
   temperature directly (the Session 39 chloride-mass-balance Q_TW
   calculation itself is Cl-based and should be unaffected, but any
   accompanying prose describing SBBV's temperature would not be).
4. **Regenerate the affected figures** once the re-runs above are done:
   `build_reaction_path_titration_figure()` (all 5 real targets),
   `build_reaction_path_fit_comparison_figure()`,
   `bu
ild_sbs0001_sensitivity_figure()` (all via
   `scripts/analysis/lst_phreeqc_illustration_figures.R`), and
   `build_lst_proximity_map_figure()` (its point *coordinates* don't
   change, but its color scale is driven by
   `reaction_path_fit_comparison.csv`'s RMSE values, which will). The
   **Piper diagram does NOT need to be rebuilt** -- it's built directly
   from mg/L ion concentrations, not temperature, and is unaffected by
   this bug.
5. **A large, cross-cutting prose-correction pass is now needed**: the
   claim "SBRR carries a modest real thermal signature of its own
   (Cl=17.1 mg/L, field temperature 59.4 C), consistent with sitting
   close to the thermal field itself" (or close paraphrases of it)
   appears in MANY places across this project's history -- at minimum
   `manuscript/00_thesis_proposal.qmd`, `manuscript/03_methods.qmd`,
   figure captions in `scripts/analysis/lst_phreeqc_illustration_figures.R`
   and `scripts/analysis/lst_map_and_piper_figures.R`, `ROADMAP.md`, and
   many `AGENTS.md` session entries. **SBRR's real field temperature is
   15.2 C, not 59.4 C** -- a normal creek temperature with no special
   elevated-temperature signature. The broader conclusion ("SBRR is a
   conservative, not theoretically pure, meteoric end-member") likely
   still holds on Cl alone (17.1 mg/L is still above a true cold
   background), but the specific "T=59.4C" justification is wrong
   everywhere it appears and needs correcting, not just restating with a
   caveat. Do this as its own dedicated pass (grep for "59.4" and "59.36"
   project-wide) after the re-runs above produce final real numbers to
   cite instead.
6. **Update `ROADMAP.md` and add a proper closing `AGENTS.md` session
   entry** once all of the above is done, with the real, final
   (corrected) numbers -- this entry is a mid-task handoff, not a
   finished session summary.
7. **Commit and push.** Nothing from this session is committed yet.
   Currently uncommitted: `scripts/ingest/ingest_field.R` (modified,
   the real fix), `scripts/run_pipeline.R` (modified, wires in the new
   schema file), `database/schema/24_fix_field_temperature_units_schema.R`
   (new file). Also clean up a stray `phreeqc.log` at the repo root
   before committing (same harmless artifact class flagged in several
   past sessions).

### A SEPARATE, unresolved question that needs the USER's direct input
(not a code fix -- do not silently resolve this)

The user stated in chat that all seven real LST flowpath chemistry
samples were collected "the same day... back in May," and that the
database's record of SBS_0001 (sample_id 825) being collected
**2026-04-29** (two days before the other six, which were all collected
**2026-05-01**) "must be a mistake in the database."

**Checked directly against the raw source spreadsheets, not just the
database**: this is NOT a database/ingestion bug. Both
`data/raw/field/field_measurements.xlsx` and `data/raw/field/samples.xlsx`
independently record SBS_0001's chemistry (Cl_field=433 ppm, pH=5.5,
temperature=118 F) under a row explicitly labeled
`SBS_0001-2026-04-29`, tied to a `RECON-2026-...` campaign, not the
`SAMPLE-2026-05-01` campaign the other six samples belong to.
`samples.xlsx` additionally has a SECOND, otherwise-unused SBS_0001 row
dated 2026-04-14 (also under a RECON campaign). The database is
faithfully reflecting what's actually written in the raw Excel files --
if May 1 is the correct date, the correction needs to happen by editing
`data/raw/field/samples.xlsx` (and possibly `field_measurements.xlsx`)
directly and re-ingesting via `ingest_field.R`, not by patching the
database. **Flagged for the user to resolve directly (confirm the real
date and correct the raw spreadsheet, or confirm April 29 is in fact
correct and the "same day" recollection is itself the mistake) --
not guessed or silently changed either way.**

## Session 57 (2026-10-25, continued): field-temperature F/C bug -- full
re-run and manuscript correction completed (closes out Session 56)

Direct continuation of Session 56's mid-task handoff, executed via an
approved Plan-mode plan. All seven "not yet done" items from that
entry's handoff list are now complete.

- **Reaction-path titrations re-run with corrected temperatures.** All
  11 enabled `data/raw/phreeqc/reaction_path_config.csv` rows re-run via
  `run_phreeqc_reaction_path_from_config(con)` (new run_ids 28-38, all
  converged). Compared against the stale pre-fix runs
  (`data/derived/phreeqc/reaction_path_temp_fix_before_after.csv`):
  most best-fit RMSE values barely moved (SBW_0001 22.9%->22.8%,
  SBW_0002 unchanged 4.6%), but SBS_0003 improved materially (27.7%->
  19.7%) and the SBS_0001 "combined" sensitivity variant got slightly
  worse (30.6%->35.7%). Old run_ids 1-27 deleted after confirming the
  new ones converged cleanly -- a real, previously-unnoticed
  `Well_Lithology`-style staleness check also found and fixed in the
  same pass: sample 818 (SBBV) had a second, independently stale
  (2026-09-26, `llnl.dat`) `PHREEQC_Results` entry coexisting with its
  own correctly-rebuilt `PHREEQC_Solutions` row -- not caused by the F/C
  bug itself (SBBV's `Field_Measurements` was never mislabeled), but a
  separate, real `PHREEQC_Results`/`PHREEQC_Solutions` sync gap that
  would have silently corrupted `docs/data/geothermometer_by_site.csv`'s
  thermal-sample filter had it gone unnoticed; fixed by deleting the
  stale entry and re-running speciation for sample 818.
- **`docs/data/geothermometer_by_site.csv` regenerated.** Sample count
  dropped from 67 to 63 (and total method/sample estimate rows from 148
  to 132) once real, corrected temperatures correctly excluded SBRR
  (819, now 15.2°C), SBS_0001 (825, 47.8°C), SBS_0003 (822, 39.6°C), and
  SBBV (818, 23.7°C) from the `measured_temp_c > 50` "genuinely thermal"
  filter -- all four had spuriously passed under the old, wrong
  (Fahrenheit-as-Celsius) values.
- **Gas-informed parent-fluid reconstruction re-run end to end**
  (`run_parent_fluid_analysis(con)` + `run_inverse_with_parent_fluid()`
  for both real targets): fissure steam-loss fraction 4.2%->19.4%,
  parent Cl 781->657 mg/L; resort-tank steam-loss 6.1%->20.8%, parent Cl
  797->672 mg/L -- the two parent fluids still agree to within ~2.3% on
  Cl (unchanged conclusion: one shared deep source), but every specific
  number is materially different from anything computed before this
  fix. All affected derived CSVs regenerated
  (`parent_fluid_reconstruction.csv`, `_mixing_comparison.csv`,
  `_saturation_indices.csv`, `_diagnostics.csv`,
  `_fissure_vs_resort.csv`, `_inverse_modeling_summary.csv`).
- **6-database sensitivity sweep and pH root-cause test re-run.** A
  materially *stronger* finding than before: with the corrected (larger)
  steam-loss fraction and gas load, the resort tank (815) now fails to
  converge on **all six** registered PHREEQC databases at its own real
  pH (9.0), not just three of six as found pre-fix (`phreeqc.dat`/
  `wateq4f.dat` used to converge to a spurious pH ~2). Forcing the
  resort tank's starting pH to 8.3 (matching the fissure) still resolves
  convergence cleanly on all three general-purpose databases tested and
  reproduces the fissure's own corrected results within 0.1 pH units
  (5.44-5.55 vs. 5.48-5.60) -- the "starting field pH, not database
  choice" root cause is confirmed, not weakened, by the correction.
  Gas-load-scaling re-run too (scaling to each sample's own alkalinity):
  same conclusion, now consistently failing on all three tested
  databases rather than two of three.
- **The real SBW_0001+SBRR inverse-modeling attempt (Calcite+Dolomite,
  not the parent-fluid pairing) now finds a genuine feasible solution**
  once uncertainty is loosened to 12% or more -- a materially better
  result than the pre-fix search, which found none up to 15%. At the
  standard 5% uncertainty it's infeasible on multiple elements at once
  (Alkalinity, C(4), Ca, K); at 10% and 11% a single, cleanly shrinking
  Ca residual remains (2.5e-4 -> 1.1e-4 mol); at 12% PHREEQC reports one
  real feasible model (70.6%/29.4% fissure/SBRR mixture, net dissolution
  of 4.0e-4 mol calcite + 1.3e-4 mol dolomite); at 15% a second feasible
  solution (65.8%/34.2% mixture, similar dissolution). This is the first
  time the inverse and forward (REACTION-path titration) methods
  genuinely agree quantitatively, not just qualitatively -- both now
  independently converge on net carbonate *dissolution* on the order of
  a few times 1e-4 mol. The companion SBS_0001+SBRR inverse model still
  hard-fails outright (unchanged from pre-fix).
- **All affected figures regenerated**: `forward_mixing_model_validation.png`,
  `lst_flow_network_graph.png`, `lst_aquifer_depth_profile.png` (unaffected,
  rebuilt for consistency), all 5 `reaction_path_titration*.png` files,
  `reaction_path_fit_comparison.png`, `sbs0001_sensitivity_comparison.png`,
  `lst_proximity_map.png`, `parent_fluid_comparison.png`,
  `gas_phase_fischer_pairing_before_after.png` (its subtitle's "pH drops
  ~2 units" corrected to "~2.5-2.6 units"), `geothermometer_water_gas_comparison.png`,
  `fluid_evolution_flowpath.png`, `lst_conceptual_flowpath.png`. The
  Piper diagram was deliberately **not** rebuilt (built from mg/L ion
  concentrations, not temperature -- genuinely unaffected).
- **Project-wide prose-correction pass completed** across
  `manuscript/00_thesis_proposal.qmd`, `02_geochemical_background.qmd`,
  `04_results.qmd`, and `05_discussion_and_future_work.qmd`: every
  instance of the stale "T=59.4°C"/"152.6°C"/"781-797 mg/L"/"4.2
  percent"/"destabilizes above 12 percent"/"148 real method/sample
  estimates across 67 thermal samples" claims corrected to the real,
  re-verified numbers, with the parent-fluid-vs-White(1968) comparison
  honestly reframed from "a striking match" to "same order of magnitude,
  roughly 18-20 percent lower" now that the corrected parent Cl (657-672
  mg/L) sits further from White's 800-820 ppm than the old, wrong
  reconstruction did. Three stale "T=59.4C" code comments/captions in
  `scripts/analysis/lst_phreeqc_illustration_figures.R` were also fixed,
  each explicitly flagging the correction rather than silently updating
  the number. All four manuscript files (plus the full combined
  `00_thesis_proposal.qmd` in html/pdf) re-rendered cleanly: 0 citeproc
  warnings, 0 undefined citations, figure numbering sequential 1-26 with
  no gaps (confirmed via `pdftotext`), and a direct text-grep of the
  rendered PDF confirms no remaining stale values outside of the two
  places that intentionally quote the old numbers for before/after
  comparison.
- **`ROADMAP.md` updated** with a new, clearly-dated correction entry
  (not a silent rewrite of the pre-fix bullets) summarizing every
  numeric change above.
- **QC re-run clean** on the real, already-backed-up
  `geochem_operational.sqlite` (2 pre-existing, unrelated
  `PHREEQC_Run_Failures` unchanged, 0 logger outliers). A stray
  `phreeqc.log` at the repo root was deleted (same harmless recurring
  artifact flagged in several prior sessions).
- **On the separate, still-open SBS_0001 sample-date question**
  (April 29 vs. May 1, flagged at the end of Session 56): deliberately
  **not** touched this session, exactly as the handoff instructed. Still
  needs the user to confirm the real date and, if it's May 1, correct
  `data/raw/field/samples.xlsx`/`field_measurements.xlsx` directly and
  re-ingest -- this is not a database bug and was not silently resolved.
- **Not done this session**: no DEMO database rebuild; no GeoPackage
  re-export (none of this session's changes are new spatial data); the
  Docx format of `00_thesis_proposal.qmd` was not re-rendered this
  session (html and pdf were both verified; docx has intermittently
  failed to move on Windows when a previous copy is open in a viewer,
  per several prior sessions' notes, and was not attempted here since
  html/pdf verification was already thorough). This session's file
  changes are not yet committed/pushed to git.

## Session 58 (2026-10-25, continued): resort tank (SBW_0002) confirmed
true air-lift pumped -- parent-fluid reconstruction reframed as
diagnostic-only, not relied on

User-requested review of the rewritten inverse-modeling/reaction-path
section surfaced a real methodological gap: the gas-informed
parent-fluid reconstruction (Session 56/57's own work) assumes natural,
single-step adiabatic boiling for both the fissure and the resort tank.
Asked directly whether that assumption holds for the resort tank, the
user confirmed it is a **true air-lift pump** (confirmed by its
intermittent discharge pattern) -- a mechanically forced-aeration
process, not natural flashing.

- **New real field fact recorded in the database**: `Locations.notes`
  for SBW_0002 (location_id 76) appended with the air-lift confirmation
  and its mechanistic implication, cross-referencing the manuscript and
  `ROADMAP.md`.
- **Reframed, not deleted, the resort-tank parent-fluid reconstruction**:
  the exercise is still computed and reported (consistent with this
  project's standing rule to report real results, not hide them), but
  every place it's used is now explicitly caveated that it should not be
  treated as a reliable estimate of a deep fluid. Specifically: (1) the
  ~2.3% Cl agreement between the two independently reconstructed parent
  fluids (fissure vs. resort) is now reported as "could be coincidental
  given the resort side's inapplicable physics," not as evidence for a
  shared deep source; (2) the resort tank's anomalously high measured
  field pH (9.0 vs. the fissure's 8.3) and its gas-equilibration
  convergence failure on all six PHREEQC databases are now attributed,
  as the leading explanation, to forced CO2 stripping by the air-lift
  pump itself -- a more parsimonious, mechanistically grounded
  explanation than treating pH 9 as an unexplained property of the fluid
  (the real database-sensitivity/root-cause work from Session 57 is
  unchanged and still correct -- starting pH is still the proximate
  driver -- this just adds the real-world reason *why* the pH differs);
  (3) the White (1968) parent-fluid chloride comparison in
  `02_geochemical_background.qmd` now explicitly treats only the
  fissure's 657 mg/L as the reliable comparison point, with the resort's
  672 mg/L noted as diagnostic-only.
- **Confirmed and stated explicitly that this does NOT affect most of
  SBW_0002's other uses in the document**: the reaction-path titration
  (SBW_0002 as a target, 4.6% combined Ca/Mg/Alkalinity error, the best
  fit of any real target on the flowpath) and its use as an
  inverse-modeling target both already use its as-measured/as-pumped
  chemistry, not a reconstructed parent -- and calcium, magnesium, and
  alkalinity are not species an air-lift pump would be expected to
  alter, so these results stand independent of the pH/gas issue. Added
  one clarifying sentence to each of these passages making this
  explicit rather than leaving it implicit.
- **Edited files**: `manuscript/00_thesis_proposal.qmd` (Methods
  preamble, the "what this section covers" callout, the main
  reconstruction paragraph, the database-sensitivity paragraph x2, the
  figure caption, the inverse-modeling paragraph, the SBW_0002
  reaction-path paragraph), `02_geochemical_background.qmd` (White
  comparison), `03_methods.qmd` (method description), `04_results.qmd`
  (parallel edits to the above), `05_discussion_and_future_work.qmd`
  (the "what the pH-9 finding implies" paragraph rewritten to lead with
  the air-lift explanation while keeping the still-valid general
  high-pH/cross-database-check caveat). `ROADMAP.md` given a second,
  dated correction block (appended after Session 57's own correction
  block, not merged into it).
- **Verified**: all four standalone chapters plus the full combined
  `00_thesis_proposal.qmd` (html + pdf) re-rendered cleanly -- 0
  citeproc warnings, 0 undefined citations, figure numbering still
  sequential 1-26 with no gaps (`pdftotext` check). QC re-run clean on
  the real database (same 2 pre-existing, unrelated
  `PHREEQC_Run_Failures`, 0 logger outliers) after the `Locations.notes`
  update.
- **Recurring CRLF/exact-match editing note (same pattern as many prior
  sessions)**: the `edit` tool's exact-string matching failed
  unpredictably against all of `00_thesis_proposal.qmd`,
  `02_geochemical_background.qmd`, `03_methods.qmd`, and
  `04_results.qmd` for several of this session's multi-line
  replacements despite byte-verified-correct `old_string` values;
  worked around every time with the established
  `readLines()`/`writeLines(sep="\n")` splice via `executeCode`. Two of
  these splices initially truncated content mid-sentence because the
  replacement vector's length didn't match the indexed range being
  overwritten (`txt[a:b] <- longer_vector` silently drops the excess
  rather than inserting it) -- caught immediately by re-reading the file
  after each splice (not just trusting the "done" message) and fixed by
  switching to an insert-based splice (`c(txt[1:anchor], new_lines,
  txt[(anchor+1):length(txt)])`) instead of a fixed-range assignment.
  Worth remembering: always re-read and visually confirm a splice's
  output before moving on, and prefer insert-based splicing over
  fixed-range replacement when the new content has a different line
  count than the old.
- **Not done this session**: no attempt to independently verify the
  air-lift-pump claim against any other source (taken as given, per
  direct, confirmed user field knowledge); no re-run of any PHREEQC
  computation (this was a reframing/interpretation and documentation
  correction, not a code or data bug); DEMO database untouched;
  GeoPackage not re-exported (the one database change -- a
  `Locations.notes` text append -- is not a GIS-relevant field). This
  session's file changes are not yet committed/pushed to git.

## Session 59 (2026-10-26): baseline flowpath chemical-evolution
characterization -- species gain/loss, mixing fractions, temperature
profile, springs-vs-wells figures; thesis scoping refined

Per explicit user direction, the PHREEQC mixing/reaction-path work on
the Lower Sinter Terrace flowpath is treated as a **one-time, same-era
baseline characterization** -- a demonstration of the modeling
approach's capability, not an iterative refinement project. This
session interprets the already-successful runs on file with four new
figures and no new PHREEQC execution.

- **New script**: `scripts/analysis/flowpath_baseline_characterization_figures.R`
  -- `compute_species_gainloss_table()` generalizes the Ca/Mg/Alkalinity
  conservative-mixing-residual logic already used in the forward
  REACTION-path titration to every major species (Na, K, SO4, Si, B,
  Alkalinity) across all six real targets, using the real, already-
  stored Cl-based mixing fraction (mixing_run_id 6, fissure 816 + SBRR
  819). Four new figures built from this and from the already-computed
  Na/K/quartz geothermometers: `species_gainloss_heatmap.png` (species x
  target tile plot), `mixing_fraction_by_target.png` (sorted bar chart,
  colored by feature type), `temperature_flowpath_profile.png`
  (2-panel: a 3-stage Na/K->quartz->measured cooling profile per
  feature, plus the real SBRR->SBBV creek re-warming), and
  `springs_vs_wells_residuals.png` (focused SO4/Alkalinity-only version
  of the heatmap).
- **Real, new findings from this analysis**: Na is conservative
  everywhere (+/-6%) -- direct justification for treating Cl/Na as
  reliable tracers; K is gained everywhere (13-31%), an open,
  unexplained signal; **sulfate is gained far more at springs/seep
  (44-62%) than at wells (-3 to +20%)**; **alkalinity is gained at both
  wells but lost at two of three springs** -- opposite signs for the
  same species by feature type; the quartz-vs-measured-temperature gap
  is largest at the two coolest real springs (SBS_0001, SBS_0003),
  smaller at the wells -- consistent with springs undergoing more
  near-surface cooling/processing than wells, even though all six real
  thermal features agree closely on Na/K reservoir temperature
  (173-190°C). Read together: these features share one deep source but
  diverge systematically in near-surface process by feature type -- a
  sharper, more defensible answer than a simple "connected or not"
  verdict, and a direct, quantitative extension of the already-
  documented SBS_0001/SBW_0001 proximity-but-different-chemistry
  finding.
- **Thesis scoping refined**: `manuscript/01_introduction.qmd`'s
  Objective 3 rewritten to split the subsurface-plumbing question into
  its hydraulic half (still blocked on water-level data and fault
  digitization) and its chemical half (demonstrated now, via this
  baseline characterization), and to state explicitly that the
  chemical-evolution work is what connects the fissure-specific
  geochemistry to the Cl-conductivity proxy work in Objective 2.
  `manuscript/00_thesis_proposal.qmd` gained a geothermometer
  interpretation paragraph (the three-stage cooling signature, directly
  answering "can this tell us about hot/dissolving zones in the shallow
  subsurface") and a new "A baseline chemical-evolution characterization
  of the flowpath" subsection with all four figures, explicit
  one-time-snapshot framing, and the mixing-fraction link to
  `chloride_mass_balance.R`'s own 58.7 L/s estimate.
- **Verified**: `01_introduction.qmd` and the full `00_thesis_proposal.qmd`
  (html + pdf) re-render cleanly -- 0 citeproc warnings, 0 undefined
  citations, figure numbering sequential 1-30 (up from 26) with no gaps
  (`pdftotext` check). QC re-run clean on the real database (same 2
  pre-existing, unrelated `PHREEQC_Run_Failures`).
- **Not done this session**: per explicit user instruction, no further
  PHREEQC refinement (new end-members, uncertainty estimation, more
  reaction-path phase sets) was attempted -- this was purely an
  interpretation/visualization pass on existing successful runs; the
  parallel mirrored edits to `03_methods.qmd`/`04_results.qmd`/
  `05_discussion_and_future_work.qmd` that usually accompany a
  `00_thesis_proposal.qmd` finding were NOT made this session, since the
  user's request explicitly scoped the edit to `01_introduction.qmd` and
  `00_thesis_proposal.qmd` only -- worth a follow-up pass to keep the
  standalone chapters in sync if they'll be used independently; DEMO
  database untouched; GeoPackage not re-exported (no new spatial data).
  This session's file changes are not yet committed/pushed to git.

## Session 60 (2026-10-26, continued): mirroring, He removal, full NBMG
timeline incorporation, hypotheses added, tone/flow pass

Large follow-up covering six distinct asks in one turn: mirror the
baseline-characterization work into the two standalone chapters, strip
helium-isotope reporting from the proposal, fully incorporate the
user's recently-downloaded NBMG eruption timeline document, add
explicit working hypotheses, strengthen how the PHREEQC work connects
to the Cl-conductivity proxy work and post-eruption LST
characterization (including the new hot spring), and a tone/flow pass.

- **Mirrored into `manuscript/04_results.qmd`**: the geothermometer
  three-stage-cooling paragraph and a new "How does the flowpath's
  chemistry change across feature types? A baseline characterization"
  section with all four figures, adapted to this chapter's
  `knitr::include_graphics()` convention (it doesn't use the
  `show_fig()` helper `00_thesis_proposal.qmd` defines).
- **Mirrored into `manuscript/05_discussion_and_future_work.qmd`**: a
  new discussion paragraph connecting the feature-type characterization
  to both the eruption question and the Cl-conductivity proxy work.
  **Real, pre-existing bug found and fixed while editing this file**: a
  duplicated trailing sentence fragment ("hypothesis-driven reaction
  would predict, rather than widening the solver's own uncertainty
  further.") sat directly after an already-complete sentence ending
  "...as the only lever." -- leftover corruption from an earlier
  session's edit, now removed.
- **Helium-isotope reporting removed from `00_thesis_proposal.qmd`**:
  the He-3/He-4 ratio comparison paragraph (Torgersen & Jenkins 1982
  baseline, Kennedy & van Soest 2007 regional corroboration) and the
  `fig-heisotope` figure (`he_isotope_historical_comparison.png`) were
  both deleted outright, per explicit user instruction. The real,
  useful fact in that paragraph -- that NV26-1 is co-located with
  SBF_0001, a real water sample with complete chemistry -- was kept.
  Confirmed via a full-text search of the rendered PDF: zero remaining
  mentions of helium, Rc/Ra, or either citation. Neither
  `he_isotope_historical_comparison.png` nor the He-isotope content
  had ever been mirrored into `04_results.qmd`/`05_discussion_and_
  future_work.qmd`, so no parallel removal was needed there.
- **The user's recently-downloaded NBMG "Steamboat Springs Approximate
  Timeline of Events" document** (`C:\Users\tyler\Downloads\timeline.pdf`,
  downloaded 2026-10-24) was read directly and cross-checked against
  `data/raw/historical/nbmg_timeline_2022_2025.csv` (ingested Session
  50) -- confirmed the CSV is already a faithful, complete day-by-day
  transcription of this exact document (Busick property acquisition,
  Dave Lostlen, the pre-2024 bubbling/fumarole buildup, the March 2024
  NBMG site visit, and both real June 2025 eruption pulses with real
  named observers and measured temperatures), but **none of this
  detail had ever made it into either chronology table in the
  manuscript** -- both `00_thesis_proposal.qmd` and
  `01_introduction.qmd` still said the eruption happened on a single
  date ("erupts (June 3)"), which is not what the fuller record shows
  (the first pulse began the night of June 1, moderated by June 2, and
  a second, independently surveyed pulse followed June 5-6). Both
  chronology tables rewritten with real day-dated rows for 2022-2025
  pulled directly from the timeline document (property/fissure history,
  the two real eruption pulses with real measured temperatures --
  Driveway Spring 95.1 C, new fumaroles 95.8 C, a previously-unsurveyed
  spring at 40.0 C -- cited inline as "NBMG field timeline, 2024" since
  it has no formal bibliography entry).
- **The August 2026 hot-spring discovery re-attributed accurately**: the
  existing September 2026 field-observations passage had framed the new
  hot spring as something "field photographs...document," crediting
  only an unnamed "nearby resident" for independent confirmation. Per
  the user's correction, this was rewritten to credit the actual
  discovery to the author and Dave in August 2026 (with the September
  27 photos as the later GPS-logging/documentation date, not the
  discovery date itself), in both `00_thesis_proposal.qmd`'s narrative
  paragraph and both chronology tables' 2026 rows.
- **Explicit working hypotheses added**, paired with each proposal's
  existing research-question framework -- a real, pre-existing
  structural difference between the two documents was found in the
  process and is flagged, not silently fixed: `01_introduction.qmd`
  uses a 3-question "Thesis objectives" list while
  `00_thesis_proposal.qmd` (the actual full-proposal deliverable) uses
  a more granular, deliverable-paired "RQ1-RQ4" framework under
  "Purpose of study" -- these are genuinely different structures that
  predate this session, not something introduced here. A hypothesis
  paragraph was added to each document matching its own existing
  framework (3-objective phrasing in `01_introduction.qmd`, RQ1-RQ4
  phrasing in `00_thesis_proposal.qmd`) rather than forcing one
  document's structure onto the other without a larger, deliberate
  restructuring this turn didn't have room for.
- **PHREEQC-connects-to-everything framing strengthened**: the baseline
  chemical-evolution characterization's opening paragraph in
  `00_thesis_proposal.qmd` (and its mirrored versions) now states
  explicitly, in one place, that this work does two things -- links
  the fissure-specific geochemistry to the Cl-conductivity proxy work
  quantitatively (shared conservative-mixing framework), and gives a
  chemical baseline for the Lower Sinter Terrace as it stood this field
  season (after the 2025 eruption, following the documented 2022-2025
  buildup, while the terrace is still visibly changing) that any future
  newly-found feature -- including the August hot spring -- can be
  checked against. The Conclusion was revised to state this same
  connection explicitly rather than leaving the PHREEQC work's role
  implicit.
- **Tone/flow pass, real but explicitly bounded, not exhaustive**: a
  project-wide scan found roughly 237 instances of "real" used as a
  filler intensifier and 204 em-dashes in `00_thesis_proposal.qmd`
  alone (~2390 lines) -- confirmed this is a pervasive, not isolated,
  pattern. Given the scale, a full line-by-line rewrite of the entire
  document was not attempted in this session; instead, every piece of
  **new** prose written this session (hypotheses, the hot-spring
  paragraph, the baseline-characterization framing, the Conclusion) was
  deliberately written and then self-edited in a more direct, plainer
  voice, and the Conclusion's pre-existing text was also tightened.
  **Flagged honestly to the user, not silently left incomplete**: the
  bulk of the document's existing prose (everything not touched this
  session) still carries this same pervasive tone pattern and would
  benefit from a dedicated full-document pass; this is a real, scoped
  follow-up task, not something resolved this session.
- **Verified**: all five manuscript files (`00_thesis_proposal.qmd`
  html+pdf, `01_introduction.qmd`, `04_results.qmd`,
  `05_discussion_and_future_work.qmd` all html) re-render cleanly -- 0
  citeproc warnings, 0 undefined citations/markers, figure numbering
  sequential 1-29 (down from 30, since the He figure was removed) with
  no gaps (`pdftotext` check), zero remaining helium/Rc-Ra mentions
  confirmed by direct text search of the rendered PDF. QC re-run clean
  on the real database (no database changes made this session -- purely
  a documentation/writing session).
- **Not done this session**: the pre-existing RQ-framework-vs-
  objectives-list structural inconsistency between `01_introduction.qmd`
  and `00_thesis_proposal.qmd` was flagged but not reconciled (would
  need a deliberate choice of which framework to standardize on and a
  larger rewrite of one file); a full document-wide tone pass was not
  attempted (see above); `02_geochemical_background.qmd`/
  `03_methods.qmd` were not touched this session (no baseline-
  characterization content lives there to mirror, and neither contains
  He-isotope content); DEMO database untouched; GeoPackage not
  re-exported. This session's file changes are not yet
  committed/pushed to git.

## Session 61 (2026-10-27): proposal revision pass (literature, figures, sampling table)

- `manuscript/00_thesis_proposal.qmd`: "Previous work" rebuilt into themed subsections plus a publication-timeline table; "from the fissure outward" scoping paragraph added to Purpose of study; injection hypothesis now has ONE combined figure (`injection_pressure_and_rate.png`, pressure + rate panels) with facility context limited to what NDOM/TFT data show (28A-32 completed 2026-08-06, i.e. after the eruption, so context only; 8 of 49 NDOM wells Shut-In; no field-wide production-decline claim, only 24-5 883->835 kph across two TFT dates); sampling-plan table (`@tbl-samplingplan`) with SBRR/SBGG named explicitly; model-form text cites Breiman 2001, Wood 2017, Bergmeir & Benitez 2012 (added to references.bib); SBBV (sample 818) added to geothermometer table and mineral-equilibration figure.
- Fixed factual error: conductivity loggers were deployed 2026-07-15 (not "mid-2025"); corrected in 00/01/03 and the timeline figure.
- Conductivity figure no longer implies orange points bound air exposure: field notes say loggers sat in air for at least several days before each pull, which is NOT detectable in EC (checked). Pre-retrieval days are provisional; a conservative exclusion window still needs to be chosen and Monte Carlo/calibration re-run.
- Historical Cl/temperature figures: NDEP PRR wells were missing because `.parse_any_date_hist` didn't parse `MM/DD/YYYY H:MM`; fixed, now 17 sites (Boyd, Eich, Jeppson, Rogers, Soccer Field added; NDOT and Herz Deep have no lab Cl on file).
- Field-chemistry figure colored by 3 site groups with legend; Table 2/publication/sampling tables given proportional widths.
- Mirrored sampling table + statistics citations into 03_methods and 06 (06 now declares bibliography).
- Open: SBRR/SBGG pre-retrieval exclusion window; Figure numbers shifted (old Fig 6/8/14 -> 5/7/13; old Table 2/4 -> 3/5); timeline figure panel C still has some label crowding near June 2025; not committed to git.

## Session 62 (2026-10-29): Collar (1990) M.S. thesis integrated as a historical baseline

- Source: `docs/literature/collar paper and plates/` (thesis PDF + plates 1-4 as non-georeferenced TIFFs; gitignored). NOT the same as `collar1990` in references.bib (that is Collar & Huntley, 12th NZ Geothermal Workshop). New bib keys `collar1990thesis`, `shump1985` (Shump cited second-hand only).
- Read from page images (OCR scrambles tables): Table 3 (p.152) and Table 4 (pp.322-323). Table 4 transcribed to `data/raw/historical/collar1990_table4_stream_chemistry.csv` (86 rows, 63 stations; detection limits kept as qualifiers). NOT ingested into the DB: station coordinates unknown until Plate 4 is georeferenced.
- Key findings: (1) Collar attributes the 1986-89 decline mainly to CPI/OESI production; Sorey & Colvard 1992 give 80-95% to shallow groundwater decline: unresolved, now stated in the proposal. (2) White 1955 1,125 gpm INCLUDES wells; creek-only = 810 gpm; the old discharge figure mixed bases (fixed: `discharge_through_time.png` labels basis, connecting line removed). (3) Collar 1988-89 creek inflow 490-530 / 660 gpm. Our two-station flux difference applied to his 3/4/89 S10 vs S77 gives 32 L/s vs his 42 L/s reach-sum: method likely reads ~23% low. (4) Shump 1985 used specific conductivity; Collar says SC and Cl are not equivalent in the carbonate/bicarbonate nonthermal water (precedent for our proxy test). (5) S10 = Rhodes Road (above Steamboat Ditch inflow S20): Cl 17.2/23.8 mg/L matches NDEP SB5 median 14 and SBRR 17.1. OPEN: USGS gauge Q (11.2 cfs) vs S10 Q (0.11-2.5 cfs): check whether the gauge is below the ditch inflow before treating the SBRR flux as an upstream-control flux. (6) Spa well (pumped weekdays 1989) drew down GS-1, old spa well and spring 50 on the low terrace, not main-terrace springs 6/12.
- New analyses (negative/lead-only results, honest): weekday/weekend + 7-day test on 7 loggers: nothing (all p>0.7). USGS catalog 2021-26 M>=2.5 within 60 km: 4 M3.0-3.5 events within ~6 km of the field Jan-Mar 2024 (during Lindsey's shift to discrete seeps/vents); STMGID MW10/MW3 show no consistent step (z -2.3 to +1.6, 7 tests). Files in `data/derived/historical_comparison/`.
- New code: `scripts/analysis/historical_comparison_collar1990.R`; `notebooks/10_collar1990_historical_baseline.qmd`; injection figures merged earlier into one. Manuscript: Collar paragraphs in Previous work; rewritten seismic/precipitation paragraphs and Collar injection precedent in Candidate explanations; new subsection "Monitoring network: 1986-89 compared with the present" (Table 5, Fig 9); mirrored in 04/05.
- Plate 3 lists ~45 labeled features: `plate_georeferencing_features.csv` (22 control points on file; 24 to locate: strat wells, MacKay, Woods, Tangen, STMGID/Otten, Towne, Byers, Gerold, spa well, springs 50/62/63; 5 to digitize: 4 named faults + ACEC). Bianco's DB coordinate is only a section centroid. User must georeference in ArcGIS (action items in `docs/action_items_for_user.md`).
- Not done: Appendix B well-log extraction, Appendix C hydrographs, longer precipitation record, Table 4 DB ingest.

## Session 62 continued (2026-10-29): Collar (1990) Appendix B well logs ingested

- **Extraction**: Appendix B (thesis pp. 266-299, PDF pages 283-315) holds 28 NDWR driller's reports. Each was read from the page images, split into its own image PDF in `data/raw/ndwr/Collar_1990_AppB_well_logs/` (27 files named by NDWR log number; 26097 already existed in the DB from the NDWR download, so Collar's copy was dropped), and run through the existing pipeline (OCR staging -> `well_log_manual_transcriptions.csv` / `well_log_lithology_manual.csv` -> `well_log_document_map.csv` promotion). `run_pipeline.R` now makes a second `ingest_well_logs()` call for this folder (source_batch "Collar (1990) M.S. thesis, Appendix B ...").
- **Log numbers**: read from handwritten scans, then checked against the NDWR tables by owner/depth/section. Corrections: Cox I-1 = 22781 (not 22782), Strat 13 = 28479 (blank on the scan), Rogers = 20142 (26142 is Sweeney 1986), Jeppson water-level well = 17004, Peigh domestic = 4531, Woods = 9572, STMGID water-level (Otten) = 22455, PTR 1 = 12365, Spa well = 26097. Only the Tangen log (CB_tangen) has no NDWR match. NDWR's stored lat/lon for 19361 (39.2253, -119.4332) is wrong; do not use.
- **Result**: 13 wells linked: strat 5, 6, 7, 8, 13, 14 (depth, construction, lithology; still NO coordinates), Cox I-1, Steinhardt, PTR-2, Herz Domestic, Peigh, Bianco, and the Steamboat Spa production well. 158 lithology intervals staged, 86 linked to wells; water-level observations added for Bianco, Cox I-1, Herz Domestic, Peigh, Steinhardt, strat 13. Strat 2 and 9 are NOT in Appendix B. Staged only (no confirmed Wells row): MacKay x2, Woods, Tangen, STMGID x2, 1055 Lavender, Jeppson x2, Rogers, Boyd (1955, a different well from the 1962 Boyd log 8188), Curti (77 ft, not the 95-ft well on file), Steamboat No. 1 (21769, original 21-5 hole, NOT linked to the 21-5R redrill), Towne (20106).
- **Code changes** (`ingest_well_logs.R`): transcriptions CSV now accepts `completion_date` (read as text; reading it as a date silently stored epoch days); promotion now fills `Wells.total_depth` when NULL and attaches staged lithology (`well_id` NULL) to the promoted well; the transcription SELECT now includes `completion_date_raw` (its absence caused "argument is of length zero").
- **Findings**: (1) The Steamboat Spa production well (log 26097, Dorothy Towne, Sec 33 T18N R20E, 260 ft, 240 F, 30 gpm, 1985) is renamed from the provisional "Unidentified Well (NDWR Log 26097)" (alias kept) and sits ~145 m from the SBW_0002 resort-tank sample: a strong, unconfirmed lead. (2) Bianco's log gives 110 ft total depth versus 400 ft in Sorey & Colvard Table 3. (3) Skalbeck-era meter depths for Herz Domestic (34 m) and Peigh (44 m) were converted to 112 and 145 ft because the logs match them exactly; other Skalbeck-era rows (Curti, Herz Geothermal, Pine Tree Ranch-1, ...) may still be in meters.
- Backup: `database/archive/geochem_operational_pre_collar_appB_20261028_202213.sqlite`. QC re-run clean (same 2 pre-existing PHREEQC failures). Raw PDFs and the CSVs under `data/raw/ndwr/` are gitignored; the three CSVs need `git add -f`.

## Session 63 (2026-10-29): Collar private wells registered, Reno precipitation record, NDEP PRR OCR ingest, historical crosswalk

- **13 Collar (1990) App. B private wells registered** as provisional `Wells` (ids 274-286) at PLSS section centroids (800 m, `coordinate_source='plss_section_centroid'`) via `data/raw/wells/collar_private_wells.csv` and new `scripts/ingest/register_collar_private_wells.R` (wired into `run_pipeline.R` just before `promote_well_log_documents()`; appends to `well_log_document_map.csv`, which then fills depth, perforations, lithology, work event, water level). Section/township/range came from the NDWR WellLogQuery tables by log number. Corrections found: the "Tangen" scan is NDWR log 24926 (owner Robert Ritter on the form); "Lavender" is Siegel log 19361; NDWR's stored lat/lon for Woods (41.7 N, 309 km off) and Siegel (30 km off) are wrong. Not merged with same-surname NDEP/NBMG wells. The three CSV files under `data/raw/` need `git add -f`.
- **Reno Airport precipitation**: GHCN-Daily PRCP 1938-2026 pulled from the NCEI access service (no token) into `data/raw/noaa/reno_airport_USW00023185_PRCP_1938_2026.csv`, ingested (32,237 new rows). `scripts/analysis/precip_cumulative_departure.R` (Collar's method, complete water years, mean 187 mm): 2020-21 dry (100, 77 mm) took the cumulative departure to about -220 mm just before the 2022 onset, wet 2023 (391 mm) brought it to the long-term mean where it stays through 2026; deeper dry spells (2012-15, about -420 mm) are not known to have produced surface activity. Descriptive, offsite station. Added to the thesis proposal (fig-precipdeparture) and discussion chapter.
- **NDEP PRR audit and OCR**: 7 of 10 PDFs are scanned; `UIC Form U230.pdf` duplicates the compiled U230 file. OCR cache for 1,147 pages (`ocr_ndep_prr_scans.R`, 6 workers, about 8 min). New `helpers/parse_sgs_ocr_text.R` parses the typed SGS lab reports from the OCR text (fuzzy parameter names, station-name normalization: names without "Outlet" in 2025 are the in-plant injection points), `ingest_ndep_prr.R` uses it for scanned PDFs with an OCR cache, `hold_ocr_outliers()` holds values more than 4x from the station median (29 held, 25 on watch). `promote_staged_ndep.R` now (a) only needs a station-to-Location link (no lat/lon) for existing Locations, so Herz Deep/NDOT/Herz Dom get chemistry, and (b) attaches lab results to an existing U230 field sample at the same location and date (within 2 h). Result: 1,710 Lab_Analyses rows, 32 samples; monthly Cl for Aug-Dec 2025 at all ports and wells. Water levels exist only handwritten on U230 forms: Aug-Dec 2025 already keyed; Mar/Jun 2025 and Sep/Dec 2024 forms not yet (list in `data/derived/ndep_prr_ocr/u230_pages_not_yet_transcribed.csv`); no 2026 data in the request. Backup: `database/archive/geochem_operational_pre_prr_ocr_<ts>.sqlite`. `docs/action_items_for_user.md` has the audit findings.
- **Crosswalk**: `scripts/analysis/historical_name_crosswalk.R` writes `data/raw/wells/historical_name_crosswalk.csv` and `data/derived/historical_crosswalk_report.csv` (22 rows: 8 high, 7 medium, 7 lead) linking current monitors to Collar, Sorey & Colvard, White, Klein, Skalbeck. High: SBRR = Collar S10, Herz Domestic, 23-5/strat 13, Cox I-1, Steinhardt, Brown School. Different wells: Boyd 1955 (Sec 4) vs the 1962 Boyd well; Curti 1973 (77 ft). Leads only: Herz Deep vs Herz 1/2, STMGID MW3/MW10 vs Collar's Otten well, SBW_0002 vs the spa well. No ids merged.
- Known issues: the RStudio session stopped responding after the background OCR launch (system2 with wait=FALSE), so later steps ran through Rscript; PHREEQC solutions were not rebuilt for the new samples; QC not re-run; nothing committed.

## Session 63 continued (2026-10-29): held OCR values checked, outlet U230 forms keyed, PHREEQC rebuilt, committed

- **Held OCR values read from the scans** (`scripts/ingest/crop_ocr_rows.R` renders the table row behind each staged value): 20 corrected (decimal drops/misreads), 10 confirmed and released, decisions recorded in `data/derived/ndep_prr_ocr/ocr_outlier_review.csv` (scan_value, decision, note). Important lesson: the outlier screen uses the station median, so when OCR drops the decimal in most rounds the *correct* value looks like the outlier -- Herz Dom Mg was printed 4.9/4.9/4.7/4.8/4.6 and read 49/47/48/46 in four rounds; the "held" 4.9 was right. Charge balance of the promoted samples is the second check.
- **Three parser bugs fixed** in `parse_sgs_ocr_text.R`: lab-id header OCR'd with a space ("2503 1228-02") hid 16 lab samples (Sep/Dec 2024, Mar 30 2025); units OCR garble ("mg/t", "mo/L", ...) silently dropped ions from PHREEQC input (normalized to mg/L, 165 existing rows fixed); station names "G2"/"G3" and "Gl Outlet" now normalize. `hold_ocr_outliers()` keeps review columns a person added.
- **U230 forms**: the 2024 Semi-Annual and Jan-Jun 2025 IMR PDFs only contain outlet forms (no well forms, so no 2024/early-2025 well water levels exist in the request). 23 outlet events keyed (69 Field_Measurements, source `NDEP_U230_IMR_Forms`, F converted to C) from `data/derived/u230_ocr_extraction/imr_semiannual_outlet_forms.csv`; SB3 Mar 30 2025 sampling page is a blank scan. Open data questions are listed in `docs/action_items_for_user.md` (Jun 2025 conductivity decimals, Aug 2025 temperatures in C vs. F elsewhere, Herz Deep Dec 2024 Cl "<0.5").
- **PHREEQC**: `PHREEQC_Solutions` rebuilt (394 eligible of 1642), speciation run for 76 new/changed samples (386 samples with results), charge balance of the new samples mean |5.1|% (49 of 74 within 5%); only the 2 known failures (21-5, 83A-6) remain. `PHREEQC_Pipeline_State` recorded. Views rebuilt, QC clean (2 PHREEQC failures, 0 logger outliers).
- Backups: `database/archive/geochem_operational_pre_{ocr_release,ocr_restage,u230_imr_forms,phreeqc_rebuild}_<ts>.sqlite`.

### Session 63 addendum (2026-10-29): outlet field values checked against the forms, two more parser fixes

- **Jun 24 2025 outlet conductivity** (IMR1 pp.22-32 even) has no decimal point on the scans; stored as xxx.x (365.0 etc.) because all other rounds at those ports read 359-396 uS/cm. **Aug 4 2025 outlet temperatures** were deg F on the forms (131-144 F with a degree mark), stored earlier as 13-14 deg C; corrected to 55-62 deg C, and pH/conductivity re-read (Compiled U230 pp.1-12). All corrections are noted in `Field_Measurements.instrument`. Open issue: field SC (about 360) vs lab TDS (about 2200) implies a roughly 10x scale difference.
- **Parser**: OCR spacing in the report title ("An alytical Rep ort") and in lab ids ("25110901 -06", "2510008 1-03") hid 12 more lab samples; fixed in `parse_sgs_ocr_text.R` (+190 lab rows). NDEP lab samples now 140 / 2,733 results; PHREEQC eligible 404, results for 402 samples, only the 2 known failures.
- **Water levels**: monthly levels in IMR2 exist only for Herz Domestic, Herz Deep and NDOT (other wells read N/A on every form); all 16 already in the database.

- **User confirmations (2026-10-29)**: Aug 4 2025 Galena 2 conductivity 389.4 confirmed; Jun 24 2025 Galena 2 "5449" accepted as 544.9; IMR Jan-Jun 2025 p.20 (SB3 Mar 30 2025 sampling page) confirmed blank; Herz Deep 2024-12-13 chloride "<0.5" confirmed as printed (stored with qualifier "<"). Note: SGS non-detects are otherwise stored as value = detection limit with no "<" qualifier.

## Session 64 (2026-10-30 to 2026-11-07): Plate 3 and Appendix A ingests, SBW_0003, faults, digitized features, DEM-based Z

- **Collar Plate 3 / Appendix A.** 68 + 22 georeferenced plate points ingested (`ingest_collar_plate3_locations.R`, `data/raw/arcgis/excel ingest/collar_plate3_clean.csv`; existing coordinates never overwritten, PLSS centroids replaced, comparisons in `data/derived/collar_plate3_coordinate_comparison.csv`). Appendix A spring observations parsed (`helpers/parse_collar_appendix_a.R`) to `data/raw/historical/collar1990_appendixA_spring_observations.csv` and loaded into `Spring_Observations` (1,714 rows, 770 linked to spring Locations).
- **Wells.** Jeppson/Rogers Collar logs and the spa-well log folded into Jeppson Domestic (17004, medium-low confidence, Collar's water-level well), Rogers Domestic and SBW_0002 (`link_collar_logs_to_wells.R`, `data/raw/wells/collar_log_well_links.csv`). 1955 Boyd well (log 2959) coordinate corrected from T18N Sec 4 (8 km north) to Plate 3 (T17N). SBW_0001 is the unmarked discharging abandoned well across the creek; **SBW_0003** is the erupting pipe by the fissure (provisional position at SBF_0001, +/-100 m) with 10 candidate identities in `Well_Identity_Leads` (leading lead Boyd 1962, log 8188). Field task to measure the capped pipe is in `docs/action_items_for_user.md`.
- **Faults and digitized features.** Dhakal fault layer (9 traces) ingested from `Steamboat.gdb` via `data/raw/arcgis/faults/Fault_Traces_Dhakal.gpkg`; fissures (53 lines) and sinter/study-area polygons (24) via `ingest_digitized_features.R` (`Fissure_Traces`, `Mapped_Polygons`; each source layer is authoritative and replaces its rows if its geometry changes). Curved ArcGIS polygons (MULTISURFACE) are read through terra.
- **DEM / Z policy (important).** Every Leapfrog X/Y is NAD83 / UTM 11N (EPSG:26911) and every Z is sampled from the 1 m 3DEP DEM mosaic in `data/raw/dem/` at the feature's CURRENT coordinate at export time (`scripts/leapfrog/dem_helpers.R`). Nothing position-derived is stored, so moved features get a new Z on re-export. `refresh_dem_elevations(con)` (pipeline, before the Leapfrog export) re-derives `Wells.elevation_m` only where it was itself derived from DEM/3DEP (notes marker 'elevation_m from/refreshed from USGS 3DEP' or 'from DEM') or is empty, and never overwrites permit/survey elevations (discrepancies > 10 m listed in `data/derived/dem_elevation_discrepancies.csv`). Adding DEM tiles to the folder is enough; they are mosaicked automatically. Six tiles are on disk (x25-26, y436-438); 3 collars west of the mosaic still use stored elevations.
- **Gotchas found.** NDWR 3DEP web queries can return 504 (rerun). Shapefile 3-D writing needs `SHPT=ARCZ/POLYGONZ/POINTZ` and simple (non-MULTI) parts. The `edit` tool intermittently fails on exact matches in this repo; `readLines()`/`writeLines()` splices work.

## Session 65 (2026-11-07/08): NBMG permit compilation, well classes, Lindsey chemistry, thermal polygons

- **Permit-file matching** (`scripts/qc/nbmg_steamboat_matching_report.R`, read-only; outputs `data/derived/nbmg_steamboat_well_matching.csv`, `nbmg_steamboat_new_wells.csv`, `nbmg_nad27_validation.csv`). `data/raw/nbmg/GEOTHERM06102019.csv` UTMs are NAD27 (EPSG:26711) where `NAD` = 27 (151 of 154 rows); validated against NDOM NAD83 coordinates (median ~40 m as NAD27, ~230 m as NAD83). The three NAD83 rows (41-5, 21-32, 16-32 project) fit NAD83; the NBMG ArcGIS layer is ~221 m off for those three, which likely explains the earlier NDOM discrepancies for 41-5 and 21-32.
- **Schema 28** (`Wells.well_use`, `Wells.well_status_std`; `Wells.well_status` still holds the raw NDOM text) and **schema 29** (`NBMG_Compilation_Records`, staging). `feature_group` added to `vw_wells_gis` and `vw_locations_gis` (production, injection, monitoring, domestic, abandoned, resort_spa, eruption_pipe, historical_exploration, unknown).
- **`ingest_nbmg_compilation.R`** (`RUN_INGEST$nbmg_compilation`): 165 rows staged; 62 new Wells; 70 fill-only fields on 47 matched wells; 13 HOLD rows staged as `held_probable` (Wells untouched; probable same well but coordinate/name conflicts); 33 permit-only and 10 outside-field context rows staged only. Second run adds 0. Wells 285 -> 347.
- **`ingest_nbmg_lithology.R`**: TOPS strings parsed as unit tops (Surface = 0, last unit to TD); 140 intervals in `Well_Lithology` (notes tagged `NBMG TOPS`), wells that already had lithology skipped; review file `data/derived/nbmg_tops_lithology_parsed.csv`. SBW_0003 gets no lithology; its notes and the No. 32 Geyser Well lead now carry the Lindsey (2026) pipe parameters and the NBMG geysering remark.
- **Elevation/coordinate proposals, NOT applied**: `data/derived/well_elevation_coordinate_proposals.csv` (83B-6R elevation 1243.6 m not credible, DEM 1748 m; 83C-6ST1 coordinate 1.1 km east of the 83-6 pad; 13-5R elevation ~100 m below DEM; STMGID MW1 elevation 92 m above DEM, coordinate unverified). `refresh_dem_elevations()` filled 64 more well elevations.
- **Lindsey et al. (2026) Table 5** (`data/raw/historical/lindsey2026_table5_chemistry.csv`, `ingest_lindsey2026_chemistry.R`): SBG001 (pipe) on SBW_0003, SBG002 (runoff) on SBF_0001, date 2025-06 (month precision). Comparison: view `vw_lindsey_vs_field`, `data/derived/lindsey2026_vs_field_comparison.csv`, `lindsey2026_vs_field_ratios.csv`, `output/figures/lindsey_vs_field_chemistry.png`. Pipe Cl/B 22.7 vs 22.6 at the fissure (816); runoff diluted (Cl 638, Cl/B 18.7, charge balance +8.9%). Paper text gives alkalinity as 660-905 mg/L as CaCO3, table gives 215/158 as HCO3; table used. No sample temperature, so no PHREEQC.
- **Thermal polygons** (`scripts/analysis/thermal_threshold_polygons.R`, schema 30 `Thermal_Areas`, `RUN_ANALYSIS$tir_polygons`, default FALSE): the TIR PDF has no embedded georeference, so threshold polygons (>=20/30/40 C: 5794/135/57 m2) are written in LOCAL METRES to `data/derived/thermal_areas/`. `Thermal_Areas` stays empty until `data/raw/arcgis/thermal_infrared/tir_control_points.csv` has >= 3 pixel/lon/lat points (template provided). The 20 C polygon includes warm pads/buildings, not only geothermal ground.
- Backups: `database/archive/geochem_operational_pre_{nbmg_compilation,nbmg_lithology,lindsey2026,dem_refresh_nbmg}_<ts>.sqlite`. Not committed. New raw files needing `git add -f`: lindsey2026_table5_chemistry.csv, tir_control_points_template.csv.

## Session 66 (2026-11-08): thermal-infrared TIFF mapped to temperature, resort discharge budget, A009 duty cycle

- **Preview-PNG error.** `png()` + `plotRGB()` on the aggregated TIFF wrote a 0-byte PNG (a graphics device was still open), and `read` sent it to the API, which rejected it ("image cannot be empty"). Fix: close all devices first, use `terra::spatSample(..., as.raster = TRUE)` instead of `aggregate(fun = "modal")`, and check `file.size()` before reading any image. When a `png()` call leaves a stale device, later files can come out as NA or hold the wrong figure; clear devices before each `png()`.
- **`data/raw/IR/Callahan_2025/thermalmap_lowersinterter.tif`** is a map-layout export, not raw TIR: NAD83 UTM 11N (EPSG:26911), 16,907 x 4,477 px, 3-band RGB, about 0.173 x 0.097 m, georeferenced. It is a semi-transparent magma thermal layer over a hillshade, with blue/white outlines and yellow annotation ellipses and circles baked into the pixels. The ramp matches the "Calibrated T" legend of the calibrated PDF (7-44 C); I assumed the TIFF uses the same stretch (no legend of its own, flight date not known). Temperature = 7 + (nearest magma index - 1)/255 x 37; the ramp saturates at 44 C. Because this TIFF is georeferenced, it may unblock the empty `Thermal_Areas` table that the Session 65 PDF route could not fill (not done).
- **Full-resolution count (read in 1,000-row chunks, exact nearest-magma match, distance < 25, saturation > 60, yellow/blue overlay excluded):** 28,942 pixels = **488 m2 at or above 30 C**; 413 m2 of that inside the sinter terrace outline. The earlier 4-million-pixel sample gave 483 m2.
- **Classification using the yellow rings** (30 shapes extracted at 0.4 m; about 20 identical 13.5 m circles that look like thermal ground-control points, 10 ellipses of 450-2,000 m2, one 30,855 m2 enclosure). Areas at or above 30 C: ellipses **317 m2** (the geothermal figure; 253 m2 in the two main anomalies, the northwest-southeast channel 156 m2 and the fissure zone 96 m2; 64 m2 in 8 small creek-corridor or hillside ellipses), circles 31 m2 (ambiguous), outside every ring 136 m2, other small 3.6 m2. Upper bound if circles count: about 350 m2. Files: `data/derived/thermal_areas/tif_ge30C_by_ring_class.csv`, `tif_yellow_rings_epsg26911.gpkg`. Assumption to keep in mind: the ellipses are analyst annotations, not a verified geothermal boundary, and 30 C pixels are not necessarily geothermal.
- **Area attributable to the resort (at or above 30 C).** The A009 logger (SBW_0002) is 7 m from the bright pads, which are the resort tanks, so I treated them as resort infrastructure: blob 176 (pads plus a thin pipe line) 80.4 m2 (mean 42.4 C), blob 188 (straight bright line along a warm paved surface) 19.7 m2, blob 182 4.5 m2. Total about **104 m2, 21% of the 488 m2** (the amount excluded from the 317 m2). Possible extra: about 10 m2 in two circles near the tanks and about 12 m2 in ellipse e19, where the pipe line ends (may be resort water; unresolved). That is the area of hot surface (tanks, pipes, pavement), not the area of discharge; the warm outflow band is below 30 C and is not counted. Thermal-anomaly index (area x excess over 10 C) gives the same split (resort complex about 23%); it is a relative guide only.
- **Calibration check could not be done.** No logger data fall in the flight windows (TIR 7 Jul 2025 03:47-05:31, zoom 8 Jul 05:19-05:47, 1 Oct 04:38-06:25, zoom 06:31-06:56, all PDT). A010 (SBS_0006) starts 1 Oct 2025 11:20, about 5 h after the flights; the July 2025 loggers in Lindsey et al. (2026) are not in the database. At logger sites the TIFF reads far below the loggers, as expected (SBW_0002: median 42.7 C at the 44 C cap vs 62-66 C in July; SBS_0006: median 14.4 C, max 32 C vs 66.3 C), because loggers are in water or fumaroles and the drone sees surface skin. Next step: ask Callahan for the TGCP surface-temperature readings, the flight date for this TIFF, and the single-band temperature raster.
- **Resort discharge budget** (`docs/resort_discharge_budget_notes.md`, new): Q_TW 58.65 L/s from the 1 May 2026 chloride fluxes (53.52 - 5.42 = 48.10 g/s at 820 mg/L); resort tank Cl 849 mg/L (sample 815, same day). Share = Q x 0.849 / 48.10. Historical rows from White (1968) via Collar (1990): 60 gpm average (6.7%), 155 gpm peak (17.3%); 30 gpm from the 1985 driller test on log 26097 (3.3%); Collar and Sorey & Colvard give a 1989 peak of about 60 gpm, flow induced on weekdays only, inactive May 1988 to March 1989, discharge to Steamboat Creek. About 70% of 1955 well discharge was from the Reno Resort wells, 0.25 mi north of the main terrace. NDWR water-right search could not be run (PermitSearch.aspx needs a form submission; pumpage inventory page lists no files). NDOM FAQ: surface-produced groundwater not returned needs a water right; a domestic right is 2 acre-ft/yr (about 1.2 gpm). New field task in `docs/action_items_for_user.md` (find and GPS the overflow, ask the resort for pump capacity, measure flow, temperature, conductivity and chloride at the outfall, optionally sample above and below the creek entry point).
- **A009 duty cycle** (5-minute record, 29 Apr to 27 Sep 2026, 95 complete days): smooth daily cycle, minimum near 09:00, warming through the day, plateau near 75.9 C from 18:00 to midnight; no pulse signature (5-minute variability 0.2-0.3 C at all hours); weekday vs weekend not significantly different (p 0.11-0.44), weekends show the same daytime warming, so operation looks daily, not Collar's weekday-only pattern. Inferred pump-on fraction about 58% of the day (13-14 of 23 hourly steps), an inference from heat balance only. Illustrative time-averaged shares: 1.9% (30 gpm), 3.9% (60 gpm), 10.0% (155 gpm). Files: `output/figures/resort_tank/a009_hourly_profile_weekday_weekend.png`, `data/derived/resort_tank/a009_*.csv`.
- **Warm area at or above 20 C around the tanks** (window around SBW_0002; same ramp assumptions): 597 m2 total in the window (288 m2 at or above 30 C, 309 m2 at 20-30 C). Tank-adjacent patches total **205 m2 at or above 20 C, of which 98 m2 at or above 30 C**: tank pads, pipe and apron 88.7 m2 (76.7 m2 at or above 30 C); warm ground by the three cylinders 36.4 m2 (unresolved, possible overflow); thin straight bright line 21.2 m2 (pipe or drain trace); rectangular warm yard to the south 58.7 m2 (20-26 C, probably pavement). The 20-30 C part is about 107 m2 (about 48 m2 without the south yard); the 20 C threshold adds only about 12 m2 beyond the pads. **No continuous at-or-above 20 C path connects the tanks to the creek**: the diagonal band (probably a road, ditch or paved edge) reads 15-20 C and the creek 13-15 C, so any discharge band is cooler than 20 C and cannot be separated from pavement and water. The outflow path is unresolved until the overflow is walked in the field. Natural channel patch for contrast: 213 m2 (134 m2 at or above 30 C). Notes and figure: `docs/resort_discharge_budget_notes.md`, `output/figures/thermal_work/tif_ge20_window.png`.
- **SBF_0001 coordinate corrected (overlay check, 2026-11-08).** Overlaying the >=30 C pixels, the 53 mapped fissures, the 9 mapped faults and our points showed the stored SBF_0001 point (a road-edge fix, no recorded source) was ~45 m from the nearest hot pixel and nearest fissure (Fissure 43), although its logger A005 read up to 88 C. The NV26-1 gas-sample GPS fix (39.382222, -119.740556) was 7 m from a hot pixel and 8 m from a fissure, and 10 m from SBF_0002. Per the user's confirmation that the old coordinate is off, SBF_0001 (location_id 68, and with it logger A005 and the NV26-1 alias) was moved 64 m to the NV26-1 fix, then replaced by the user's ArcGIS placement (next bullet), old value kept in `Locations.notes`. Applied through a new, guarded, idempotent step: `data/raw/field/location_coordinate_corrections.csv` + `scripts/ingest/apply_location_coordinate_corrections.R`, wired into `run_pipeline.R` as 'LOCATION COORDINATE CORRECTIONS' just before the proximity audit (needed because `ingest_field.R` never updates an existing Location and `locations.xlsx` is usually open in Excel). SBF_0001 is now 6 m from a hot pixel, 5 m from a fissure and 7 m from SBF_0002 (two sensors in the same fumarole zone). Backup: `database/archive/geochem_operational_pre_sbf0001_coord_<ts>.sqlite`. Other overlay findings: hot fissure blobs lie 0.8-1.6 m from Fissures 42-44 and 5-7 m from White's historical 'closed fissure 25'/'spring 25s'; only 7 of 53 mapped 'closed' fissures have >=1 m2 of >=30 C within 3 m; the resort tanks sit ~8 m from the Low Terrace Fault (hypothesis: shared fault with the fissure zone); loggers A010/A009/A008/A001 are within ~2 m of hot pixels, A002 14 m, A004 116 m. The new CSV needs `git add -f`. `scripts/analysis/thermal_tif_polygons.R` was run later the same day (see the next bullet).
- **ArcGIS-placed coordinates, White-name aliases, Thermal_Areas, maps (2026-11-08, later).** The user placed four points on the thermal streak in ArcGIS (copied decimal-degree coordinates; WGS84 vs NAD83 differ by about 1 m here): SBF_0001 39.3823046, -119.7404300; SBF_0002 39.3822188, -119.7404854; SBW_0003 39.3821774, -119.7405004; NV26-1 39.3822595, -119.7404718. They were appended to `data/raw/field/location_coordinate_corrections.csv` (the SBF_0001 row now goes straight from the original 39.382406, -119.739853 to the ArcGIS point; `coordinate_source = 'arcgis_manual_placement'`, uncertainty 5 m, an estimate) and applied with `apply_location_coordinate_corrections()`, which now also moves a linked `Wells` row that still carries the old coordinate (SBW_0003 well_id 290 moved 61 m from its assumed 'adjacent to SBF_0001' position). All four points are now 0.2-3.4 m from a >=30 C pixel and 0.6-1.1 m from Fissure 42; loggers A005 and A008 moved with SBF_0001 and SBF_0002. NV26-1 is still an alias of SBF_0001 (6 m apart now); its ArcGIS coordinate is not stored as a separate Location. Backup: `database/archive/geochem_operational_pre_arcgis_coords_<ts>.sqlite`. **Aliases:** 9 proximity aliases (<= 10 m, not field-confirmed identities) were appended to `data/raw/locations/location_aliases.csv` and registered: SBF_0002 = spring 25ss and closed fissure 25s renamed 25ss; SBF_0001 = closed fissure 25s renamed 25ss; SBO_00017 and SBO_00018 = spring 45; SBO_00020 = spring 46; SBO_00015 = 44E from White and Geyser Society and spring 44e; SBO_00011 = spring 50n. Not registered (10-30 m, ambiguous, or wells): `data/derived/white_alias_candidates_not_registered.csv`, including SBW_0003 near spring 25ss (3.7 m, but a pipe, not a spring), SBF_0001 near spring 25ss (12.1 m), SBS_0002 between springs 50 and 54, SBW_0002 near well 47 (26.7 m). **Thermal_Areas** now holds 67 polygons from the georeferenced TIFF (`scripts/analysis/thermal_tif_polygons.R`, `build_tif_thermal_polygons(con)`): total 480 m2 vs 488 m2 counted pixel by pixel; ellipse_anomaly 321 m2 (29), resort_infrastructure 109 m2 (12), circle_13m 34 m2 (10), outside_rings 12 m2 (14), other_small 3 m2 (2). The pixel mask is speckled (semi-transparent layer over a hillshade), so a ~0.5 m dilate-then-erode closing is applied before polygonizing; the first attempt without it kept only 21 m2. `survey_date` is 'unknown' (flight date of the TIFF is not recorded) and `uncertainty_c` is NULL. Also written to `data/derived/thermal_areas/tif_ge30C_polygons_epsg26911.gpkg`. **Maps** (everything in EPSG:26911, `output/figures/thermal_work/map_fissure_zone.png`, `map_resort_sw_cluster.png`). **Logger sites that do not sit on a >=30 C polygon despite high logger temperatures:** SBS_0002/A002 (max 69.8 C) is 54 m from the nearest hot polygon, SBS_0003/A004 (40.9 C) 116 m (SBS_0004/A007 is outside the TIFF); SBS_0006/A010 (8 m), SBW_0001/A003 (6 m) and SBS_0001/A001 (3 m) are close but not on the polygons. These are candidates for an ArcGIS re-check of position. The new CSVs under `data/raw/` need `git add -f` (location_coordinate_corrections.csv, location_aliases.csv).
- **Follow-ups (2026-11-08, later still).** (1) User review of the logger positions: SBS_0006, SBS_0001, SBW_0001 and SBS_0003 are fine as stored; SBS_0004 is destroyed and off the thermal map. SBS_0002 (A002) was not in a reasonable place (141 m off) and was moved to the user's ArcGIS placement 39.3804151, -119.7397946 (now 1.5 m from a >=30 C pixel; no White spring within 87 m, so no alias), and SBO_00006 was assigned the same coordinate (moved 3 m, uncertainty 10 m); both are rows in `data/raw/field/location_coordinate_corrections.csv` (backup `database/archive/geochem_operational_pre_sbs0002_coord_<ts>.sqlite`). (2) **GeoPackage layers added** in `export_geopackage.R` (29 layers total now): `thermal_areas` (67 polygons, class parsed from `method`), `location_alias_groups` (8 points, aliases joined) and `location_alias_links` (12 lines from each canonical Location to the Location whose name or external_station_code equals an alias, with approximate distance_m; NV26-1 has no Locations row so no line). Two bugs found and fixed on the way: the polygon WKT was written at 7 digits (`st_as_text` default), which made slivers invalid after reprojection to 4326 (now `digits = 15` plus `st_make_valid`); and the alias join only matched `name`, missing NDEP codes (SB5 etc.), now also `external_station_code`. (3) **Thesis proposal** (`manuscript/00_thesis_proposal.qmd`): new paragraph in Previous work on Lindsey et al. (2026)'s drone thermal surveys and their calibration (six ground-control targets, max difference 1.3 C; small vents underpredicted by pixel averaging; creek water several degrees warm in the mosaics; resort-area warm ground up to 15 C cooler in October); new subsection 'The thermal layer and the database on one map' (method, Table 7 polygon classes, alignment with fissures and faults, point corrections and aliases, resort contribution with Table 8 chloride-share table, A009 duty cycle, limits) with Figures 30-32 (maps and the A009 hourly profile); the 'Planned figures' paragraph on the thermal overlay was rewritten because it is now built. New script `scripts/analysis/thermal_overlay_maps.R` (`build_thermal_overlay_maps(con)`) regenerates the three figures into `output/figures/manuscript/` and is called from `build_manuscript_figures()`. HTML and PDF re-rendered cleanly (PDF 104 pages; docx not re-rendered). The standalone chapters (`03_methods.qmd`, `04_results.qmd`, `05_discussion_and_future_work.qmd`) were not mirrored.
- **Not done:** NDWR permit lookup; thermal-area polygons from this TIFF into `Thermal_Areas`; masking the pipe-end ellipse e19; manuscript text for any of this. Nothing committed. New files that need `git add -f` if tracked: none under `data/raw/`.

## Session 67 (2026-11-08): Micander-informed overview, thermal attribution and budget analyses, proposal and chapter sync

- **Rachel Micander's documents** (`rmicander_draft_thesis_proposal_20220801.docx`, `rmicander_termpaper.docx`, `timeline.docx` in Downloads) were read and her 16 figures viewed (temporary extraction, deleted). Her proposal's order (introduction, geologic background, goals and guiding questions, methods by data source with Ormat data under an NDA, work completed, semester timeline, courses-and-credits table) was used to lay out a new unnumbered 'Acknowledgments' (Rachel first) and 'Project overview and roadmap' in `manuscript/00_thesis_proposal.qmd`, a 'Figure slots for the author' table (F1-F9, modeled on her six proposal figures and term-paper conceptual sections) and a blank 'Program of study: courses and credits' table (author to fill; course numbers to confirm). Crosswalk and open items: `docs/proposal_overview_and_micander_crosswalk.md`. Rachel is also the source of the NBMG timeline used in the chronology.
- **New analyses** (`scripts/analysis/thermal_budget_analysis.R`, read-only on the database; not wired into `run_pipeline.R`): `build_thermal_attribution()` assigns the 67 `Thermal_Areas` polygons to sources by ring centroid (Lower Terrace channel 161 m2, resort tanks/pipe/pavement 109, fissure zone 99, creek-corridor springs and seeps 49 in 17 polygons, circles 34, pipe-end streak 13, other 15; total 480 vs 488 m2 pixel count) and draws `thermal_area_attribution.png`; `estimate_thermal_budget()` gives surface heat loss 0.23-0.44 MW against 11-28 MW carried by 58.65 L/s at 60-130 C (1-3 percent) and an implied thermal-water temperature of 76.8 C (72.8-81.1) from the 1 May 2026 creek energy balance (SBRR 15.2 C at 0.317 m3/s, SBBV 23.7 C at 0.425 m3/s; one date, no heat loss to air, so a lower bound); `build_resort_share_curve_figure()`; `analyze_resort_schedule()`; `build_phreeqc_pca_figure()` (381 samples, 17 variables, PC1 49.5 percent salinity, PC2 28.1 percent pH and carbonate saturation). Outputs in `data/derived/thermal_areas/` and `data/derived/resort_tank/`, figures in `output/figures/manuscript/`. Gotcha: this R session has a global character variable named `sd`; use `stats::sd` in project code. Conductivity timestamps in the database are UTC (creek temperature minimum at 15:00 UTC); A009 and other logger epochs are converted to America/Los_Angeles.
- **Resort schedule result.** A009 by month (May, July, August, September 2026): median hour of the daily minimum 9.5, 9.4, 9.0, 8.3; mean 75.8, 75.8, 75.4, 74.8 C; daily range 2.5, 2.3, 2.6, 3.0 C; warming-or-plateau fraction 0.61, 0.48, 0.57, 0.65. Same daily cycle each month, no weekday-only pattern; September about 1 C cooler with larger swings. Lindsey and others' July 2025 tank trace reads 61-68 C (about 10 C cooler, less regular), so logger position may differ (to confirm). Creek test: SBGG minus SBRR conductance has a daily range of about 30 uS/cm (about 4 percent of the mean difference); correlation with the tank profile 0.50 (weekday) and 0.87 (weekend) over 24 hourly means but 0.07 hour by hour over 73 days, so the resort cycle is not shown to drive the creek.
- **Proposal additions** (115 pages; Figures 1-47, Tables 1-17; HTML, PDF and Word rendered): thermal-source table and figure, heat and chloride budget paragraph and table, 'Is the resort still pumping on the same schedule?', resort share curve figure, a sampling plan in depth (Monte Carlo summary table, calibration pairs, source-stratified Lower Terrace sampling table, repeat thermal flights, decision rules), a proposed Leapfrog extension with the PCA figure, and resistivity (Christopher Kratt, conditional on permission), historical information from Phil Busick and Gene Savoy, Ormat and public-records paragraphs. The same material was mirrored into `03_methods.qmd`, `04_results.qmd` and `05_discussion_and_future_work.qmd` (rendered to HTML, all cross-references resolve) and cross-referenced from `06_calibration_sampling_proposal.qmd`. Chapter numbering was preserved by making the new front sections unnumbered.
- **Housekeeping.** Small hand-maintained CSVs under `data/raw/` added with `git add -f`: `field/location_coordinate_corrections.csv`, `historical/lindsey2026_table5_chemistry.csv`, `arcgis/thermal_infrared/tir_control_points_template.csv`, `historical/mariner_janik_1995_table1_chemistry.csv`, `historical/skalbeck2001_table_b2_flame.csv` and `_steinhardt.csv`. `phreeqc.log` deleted; `chronology_table_orig.txt` and `docs/figures/SGW2026_2025temperatureseries_owencalahan.png` left untracked (stray scratch file; image not referenced by any page).
- **Not done:** the courses-and-credits table is blank; figure slots F1, F3, F4, F5, F7, F8 are for the author; the new analyses are not wired into `run_pipeline.R`; DEMO database not rebuilt; the Word file's embedded image titles still show render-time paths.

### Session 67 continued (2026-11-08): editorial pass on the proposal, F6 table, F9 chart, costs
- **New scripts**: `scripts/analysis/proposal_data_figures.R` (`build_data_sources_table()` writes `data/derived/proposal_tables/data_sources_resolution.csv` from live database counts; `build_data_availability_schedule_figure()` draws `data_availability_schedule.png`, panel A the long records 1938-2026, panel B the 2025-2027 records plus the planned schedule) and `scripts/analysis/pipe_table.R` (`pipe_table()` emits a markdown table with chosen column widths for `results: asis` chunks). The proposal reads the CSV at render time, so counts cannot drift.
- **Proposal edits** (`manuscript/00_thesis_proposal.qmd`, 124 pages, 48 figures, 21 tables, all cross-references and citations resolve): removed the filler word 'real' (254 uses to about 15, kept only where it contrasts with synthetic data) and other filler (genuine, honest, concrete, plainly, deliberately); replaced every script, function, file and table-name reference in the prose with a plain description; moved the discharge-through-time figure from the post-eruption monitoring section to the Previous Work hydrology section; referenced the fissure-zone map and the chronology and credits tables in the text. New content: F6 data-sources table, F9 data-availability and schedule figure, a question-to-answer table and 'why it matters' paragraph in the overview, two background subsections (surface thermal imaging; chloride, heat and water balances), an uncertainty section for the chloride-based discharge (planning errors 10 percent discharge, 5 percent chloride, 3 percent end-member give 58.7 plus or minus 7.6 L/s), costs and timeline (laboratory cost about $11,470 with the major-ion package at planning prices of $45, $135, $225 and $40 per isotope sample; about $4,100 chloride-only and $18,900 with trace elements; non-laboratory items listed without invented amounts), slim-hole reservoir papers (Combs and Goranson 1994, Goranson 1995, Goranson and Combs 2000) and two methodological analogs (Newman and Pepin 2026; Janik and others 2000), and a rewritten Conclusion covering value, limits and how the pieces fit.
- **Not done**: the new sections (costs, uncertainty, background subsections, overview table, data-sources table, schedule figure) are not mirrored into chapters 03-05; laboratory prices are the author's planning estimates, not quotations; the author should still read the whole document for voice, since only the most formulaic wording was changed automatically. Not committed.

## Session 68 (2026-11-08): NVGEOWEL 2009 cross-reference, White GS-6 log, Skalbeck Table 3 check, NDWR Section 27 index, Leapfrog coordinate uncertainty

Executed via an approved Plan-mode plan (`.posit/assistant/plans/2026-11-08-1414-plan.md`). Backup: `database/archive/geochem_operational_pre_nvgeowel_ndwr27_white_20261108_151420.sqlite`. All steps tested on a scratch copy first and are idempotent.

- **NBMG NVGEOWEL 2009 list** (screenshots of the "Nevada Geothermal Well Database List - NVGEOWEL - 2009", printed 12/22/2010, now at epubs.nsla.nv.gov; an earlier edition of the database behind `GEOTHERM06102019.csv`). Hand-transcribed to `data/raw/nbmg/nvgeowel_2009_steamboat_transcription.csv` (145 Washoe rows, T17N-T18N R19E-R20E; T17N R19E, Churchill/Storey and 18N R21E rows skipped as out of scope). New `database/schema/31_nvgeowel_ndwr_index_schema.R` (`NVGEOWEL_Records`, `NDWR_WellLog_Index`), `scripts/ingest/ingest_nvgeowel.R` (`RUN_INGEST$nvgeowel`). Source tracking: `Data_Sources` rows for this list (id 30) and, for the first time, for the 2019 NBMG compilation (id 31). Result: 101 rows in loaded wells, 27 permit-only, 11 held, 5 context-only, 1 without a section (Weigel domestic, not loaded), **0 new wells** (West Reno Well matched the existing API 27-031-80160 row; TD 186 vs 205 ft flagged). Four field disagreements recorded in `flags` (21B-5 TD 470 vs 3001 is the hole at the time of the 2009 list). Matching lessons: keep the well type (production/injection/observation) in numeric-only name keys, or `Production Well No. 1` matches `Observation Well No. 1`; reject numeric-permit conflicts but not DWR-prefixed ones; allow a distinctive name plus section to match despite a TD difference. The original source PDF is not on disk; asked the user to drop it into `data/raw/nbmg/nvgeowel_2009/`.
- **White (1964) GS-6 log in `Well_Lithology`**: `data/raw/historical/white1964_table3_gs_logs.csv` + `scripts/ingest/ingest_white1964_gs_logs.R` (`RUN_INGEST$white_gs_logs`, runs before `ingest_nbmg_lithology`, which it replaces for the same well). Seven intervals read from the page image (PP 458-B p. B17): 0-50 sinter, 50-91 pre-Lake Lahontan alluvium, 91-133 Steamboat basaltic andesite, 133-160 pre-Lousetown alluvium, 160-170 Alta lava, 170-177 granitic silt/sand/gravel (printed under the Alta heading), 177-210 granodiorite (unit AltKgdpKm; "rotten" top). The last 2 ft to the 212 ft total depth are not logged and not invented. Data_Sources id 32.
- **Skalbeck (2001) Table 3 rows citing White 1964 vs White** (`data/derived/skalbeck_table3_vs_white.csv`; 7 agree, 4 conflict, 1 not comparable). GS-5 agrees on altitude (+2.3 m), depth, Tv (41 m = Kate Peak tuff-breccia top at 135 ft) and Kgd (166 m = granodiorite below the dike package at 546 ft). GS-7's Tv 77 m / Kgd 100 m are the top and base of White's Kate Peak dike (253-329 ft) and total depth matches; only its **altitude conflicts** (1622 m vs White's about 5,025 ft = 1531.6 m; the DEM at the stored position reads 1537 m, so Skalbeck is 85-90 m high). GS-6 conflicts on altitude, depth and Kgd. Applied: `Wells` GS-7 elevation 1531.6 m and total depth 410 ft (`white_gs_hole_corrections.csv`). Skalbeck's Figure 5 legend names well 38 "GS-8" while Table 3 calls it "GS-6"; it plots about 200 m from White's GS-6 on Plate 1. The separate row "GS-6 (Skalbeck 2001 Table 3)" (well 353) is kept with a note that its values look mis-keyed (289 m is also ST-9's total depth); no NDWR or NBMG well fits 289 m depth with granodiorite at 30 m (NDWR logs in the area nearest 921/955/957/960 ft).
- **NDWR Section 27 (T18N R20E) index** (second screenshot set, tools.water.nv.gov, 34 logs): all rows were already in `data/raw/ndwr/TM_NDWR_WellLogQuery_all_2026_05_31_files/sheet001.htm`, so they are loaded from that table, not transcribed. `scripts/ingest/ingest_ndwr_sec27_index.R` (`RUN_INGEST$ndwr_sec27`): 30 index-only `Wells` (800 m uncertainty, `coordinate_source = ndwr_welllog_query_assigned_latlon`), 2 linked to existing document wells (126275, 126301), 1 repeated entry (17309 = 11246, same permit, depth and coordinate to 5 decimals), 1 deepening (4849 = deepening of 3551, same owner and coordinate), 25 `driller_report` water levels (depth below land surface at completion, 15-172 ft, not heads), 32 work events. NDWR lat/lon are PLSS/parcel-assigned: 34 logs share only 12 distinct coordinates. Use/work-type codes decoded from the NDWR Well Log Query legend (H domestic, N industrial, P municipal public supply, G monitoring well, Z other, X test well, J industrial cooling; N new, D deepen, P plug/abandon, R recondition, S replacement). Data_Sources id 33.
- **Trans Sierra leads** (`register_trans_sierra_leads.R`, in the Leapfrog step): NDWR Trans Sierra Water logs 11246 (108 ft, 654 m from the plate point) and 10947 (188 ft, 1,197 m) are unconfirmed candidates for the `Bianco` well (Collar 1990 Plate 3 "Bianco (Trans Sierra 4)", 110 ft log). Not merged.
- **Leapfrog collars**: `collar.csv` gains `CoordUncertainty_m`; `export_leapfrog_wells(con, max_coord_uncertainty_m = 300)` leaves 36 wells (30 new NDWR, 6 Collar section-centroid wells) out of the collar table and lists them in `collar_incomplete.csv` (`coordinate_uncertainty_excluded`). Collars now 236 (72 have no stated uncertainty and are kept).
- **Earlier same-day corrections**: `Fault_Traces` dip columns (east, 50 deg minimum, zone-level, White 1964 pp. B48-B50) via `apply_fault_dip_attributes.R`; GS-6 position/depth/elevation via `apply_white_gs_hole_corrections.R`; NBMG two-digit-year date parser fixed (1950 had become 2050; 27 Wells dates repaired).
- **Editing gotchas hit**: a `writeLines(unlist(strsplit(x, "\n", fixed = TRUE)))` round trip silently drops every blank line in the file (`strsplit("", ...)` returns nothing); fixed by restoring from git and inserting with `append()`. A `for (cc in c(a = 1, b = 2))` loop drops names. In an R `for` over `grep()` results, anchor patterns on the real indentation (the NBMG run_step lines are indented two spaces).
- **Not done / open**: Weigel (Domestic, MAR 94) has no section so is not loaded; the 11 held NVGEOWEL rows and the Skalbeck GS-6 identity remain unresolved; GS-5's Wells elevation (1423 m, Skalbeck's) was left (2.3 m from White); the full pipeline was not re-run end to end; the DEMO database was not rebuilt; nothing is committed. New hand-maintained files needing `git add -f`: `data/raw/nbmg/nvgeowel_2009_steamboat_transcription.csv`, `data/raw/historical/white1964_table3_gs_logs.csv`, `data/raw/arcgis/white_plate2/*.csv`, `data/raw/wells/white_gs_hole_corrections.csv`, `data/raw/arcgis/faults/fault_dip_attributes.csv`.

## Session 69 (2026-11-08/09): held rows resolved, GS-5 elevation, first true clean rebuild of the DEMO database, commit and push

- **Held NBMG/NVGEOWEL rows**: `data/raw/nbmg/nbmg_held_resolutions.csv` (13 decisions, all `same_well`, `keep_existing`, with the DEM evidence for each) + `scripts/ingest/resolve_nbmg_held.R` (in `run_pipeline.R` right after `ingest_nbmg_compilation`). Applied to the operational database: 13 held rows resolved, 8 fill-only fields set (API numbers, permits, depths), 0 still held; the 11 NVGEOWEL rows that pointed at them are now `in_db_matched` (112 of 145). NBMG coordinates rejected as erroneous for 87-29 (9.7 km), 23-33RD (10 km), 21B-5, 83B-6, GS-2; 16-28 and 46-28-2 stay low-confidence. `ingest_nvgeowel.R` now re-matches already-staged rows whenever the 2019 staging changes.
- **GS-5** elevation set to White's stated 4,661 ft = 1420.7 m (was Skalbeck's 1423 m) via `white_gs_hole_corrections.csv`.
- **First true clean rebuild.** The earlier 'DEMO rebuild' runs were not clean: `unlink(DB_PATH)` fails silently on Windows while any handle holds the file, so the run continued on the stale file (tell-tale: 'No new NDEP samples', 'staged 0 new row(s)'). The reset now stops with a message if the file survives. A real clean run (DEMO file deleted first, all `RUN_INGEST` flags on, `RUN_ANALYSIS$leapfrog_export` on, 79 min; well-log OCR 34 min) exposed these order and fresh-database bugs, all fixed: (1) `20_injection_operations_schema.R` was never sourced, so the injection-history ingest failed; (2) `apply_white_gs_hole_corrections` ran only in the Leapfrog step, so GS-6/GS-7 kept Skalbeck's values and an extra lithology row (now a step after the Skalbeck ingest, and the Skalbeck split triggers on the attached lithology, using Skalbeck's own table depth); (3) the Section 27 step created duplicate wells for logs 126275/126301 when it ran before the well-log PDFs (now after them); (4) the Lindsey step skipped SBG001 because SBW_0003 was only registered later (now registered at the start of that step); (5) `hold_ocr_outliers()` used `staging_id` before the column existed (`no such column: staging_id`); (6) `register_trans_sierra_leads.R` compared against an NA depth for Bianco (`if` on NA) in a rebuilt database; (7) one unmatched lab or isotope sample code aborted the whole LAB/ISOTOPES step, which would block the field lab results (now a warning that skips only the unmatched codes). Remaining failure seen once: the Skalbeck step's 3DEP elevation fetch hit 504 timeouts from epqs.nationalmap.gov (external; re-run completes). The five failed blocks were re-run verbatim from `run_pipeline.R` on the rebuilt DEMO and all passed; a second full end-to-end run after these last fixes was not repeated.
- **Open decision (action items 21.2)**: the Lindsey SBG001/SBG002 lab and isotope files (`RE25363349SB_clean.csv`, `RE25363381SB_clean.csv`, `isotopes_clean.xlsx`) are skipped with a warning; loading them as a second source would duplicate Table 5 values.
- **Proposal**: `00_thesis_proposal.qmd` gains a 'Well and borehole records' paragraph (source tracking, GS-6/Skalbeck/White reconciliation, NVGEOWEL, held rows, Section 27, 300 m collar cutoff, rebuild note) and a fault-dip sentence (east, at least 50 degrees, zone-level, White et al. 1964); mirrored paragraph in `03_methods.qmd`. HTML and PDF rendered (125 pages).
- **Housekeeping**: `data/derived` was snapshotted before the DEMO runs and restored afterwards so operational-derived files tracked in git are not overwritten by DEMO numbers; operational Leapfrog outputs regenerated.

## Session 70 (2026-11-16): Steamboat Ditch, the SBRR/SBGG locations, and what they mean for the data and the model

- **User field knowledge (not yet measured or documented in the literature):** Steamboat Ditch joins Steamboat Creek just below SBRR and supplies much of the creek flow below that point from about May to September. SBRR in summer is a low-flow, possibly stagnant reach above the confluence, so it is not a valid background (pre-discharge) station in that season. Earlier Steamboat chloride work rarely mentions the ditch. **Decision:** use SBRR as the upstream station when the ditch is off (non-summer); in summer use a station just below the confluence, with manual discharge measurements at calibration visits (no USGS gauge there). Move SBGG upstream toward the terrace, above the Cranes Ditch diversion, because dirt infill in Steamboat Creek before September 2026 lowered the flow at SBGG and affected that logger (open-air exposure from late September). One field day with a hydrologist to measure channel transects at both new sites. Ditch discharge and chloride measured just above the confluence at a few early visits to verify it is low in chloride. Written into the proposal (sampling plan section in `00_thesis_proposal.qmd` and `03_methods.qmd`, plus an 'other costs' row).
- **Ditch term:** not needed if the summer upstream station is below the confluence, because the combined stream is already summed there: Q_TW = (Q_d*C_d - Q_u*C_u) / 820. A separate ditch term (Q_ditch*C_ditch) is needed only if the upstream station stays at SBRR. The ditch is low in chloride, so ignoring it changes Q_TW by roughly 1 to 4 L/s (about 0.2 m3/s at 5 to 15 mg/L, versus about 48 g/s of thermal chloride flux on 2026-05-01); the larger effects are on the conductance-chloride calibration (ditch dilutes conductance below the confluence) and on discharge (needs manual measurement).
- **Effects on data already in hand:** (1) The provisional chloride flux and thermal inflow for 2026-07-15 to 2026-10-10 (`provisional_chloride_flux.R`) use SBRR as upstream with gauge 10349300 discharge of about 0.7 cfs, so ditch water is not in the upstream term; the 18 and 59 L/s results are bounds, not estimates. (2) Gauge 10349849 downstream includes ditch and other inflow. (3) The 2026-05-01 pair (SBRR 17 mg/L) sits at the start of ditch season, so the 58.7 L/s estimate may include ditch water. (4) SBRR summer conductance (300 to 500 uS/cm) describes a stagnant reach, not the water reaching SBGG. (5) The historical NDEP Cl-SC regression pools SB5, SB6 (Steamboat Ditch at Rhodes Road) and STBT02Steamboat-2a, on both sides of the confluence, so its slope mixes ditch and creek water. (6) The Monte Carlo interval test is unchanged as a statement about the SBRR and SBGG records but does not describe the new sites.
- **Model implications, to build when data exist:** add a season flag (ditch on or off, about May to September) and calibrate separately by season; use SBRR as upstream only when the ditch is off; in summer use the below-confluence station with manual discharge; split the ditch (SB6) out of the SBRR `Location_Aliases` group as its own Location; give moved loggers new Locations or deployment-boundary rows so records before and after the move are not joined as one site; build discharge at the new sites from velocity-area transects and manual measurements; keep storm-day flagging (`discharge_event_check.R`).
- **Open items:** dates the ditch carries water; Cranes Ditch diversion location; mixing distance below the confluence; short overlap at old and new sites; hydrologist and equipment for the transect day. No scripts or database tables were changed for this entry.


## Session 71 (2026-11-17): proposal tightening, commit and push

- Split the 9-column cost-options table in `manuscript/00_thesis_proposal.qmd` into a design table (`tbl-costoptions`) and a cost table (`tbl-costoptions2`); both now fit on one PDF page (page 63).
- Removed repeated Steamboat Ditch / SBRR / SBGG explanations: the full statement stays in the sampling-plan section; "From the 2026 record" and the Conclusion now point to it. "Work completed" now labels the 58.65 L/s as a bound.
- HTML, PDF (128 pages, no unresolved references) and docx re-rendered. Page-by-page text read and mirroring into chapters 03-06 were not done this session.
- `sampling_plan_costs.*` was moved to `docs/outreach/archive/` (superseded by `sampling_plan_advisor`). `chronology_table_orig.txt` left untracked (scratch; not committed).

### Session 71 addendum (2026-11-17): ditch correction and number refresh
- **Correction from the author:** the 1 May 2026 SBRR/SBBV samples were taken shortly before Steamboat Ditch began carrying water, so the ditch was not adding water below SBRR and the 58.65 L/s estimate is NOT ditch-limited. Only the July to October provisional flux (SBRR as upstream) is a bound. Fixed in the proposal, chapters 03 and 05; a sentence added to the uncertainty paragraph. The earlier "May estimate is a bound" wording in Session 70 and the first Session 71 commit is superseded.
- Refreshed stale counts: about 1,650 samples, about 380 wells, 236 Leapfrog collars (was 110; the 300 m uncertainty cutoff applies). Exclusion-window wording aligned with the Monte Carlo section (three days before each pull).
- Page-by-page read covered the Introduction, Previous work and proxy chapter text; later chapters and appendices were checked only by number and cross-reference search.

### Session 71 addendum 2 (2026-11-17): Appendix A line-by-line edit, chapter 06 mirror
- Appendix A of `00_thesis_proposal.qmd` read line by line. Rewrote about 25 paragraphs with broken or garbled sentences (workflow, mixing/inverse, titration limits, Cl/B, geothermometer, ternary and mineral-equilibration checks, resort-tank history, imagery, Piper, further-work). Fixed stale counts (404 PHREEQC samples, 236 Leapfrog collars), "Objectives 1 and 3" now RQ1 and RQ3, and the mixing/inverse paragraph no longer contradicts the 12 percent-uncertainty inverse result.
- Chapter 06: cost-options table split into design and cost tables; new "Station locations: Steamboat Ditch season and the SBGG logger" section. Sorey (2000) restatements condensed in the proposal earlier. Chapters 03-05 were not re-read for the same garbled-sentence pattern.

## Session 72 (2026-11-25): ERT feasibility for the Lower Sinter Terrace

- Read the new `docs/literature/MT_steamboat_2021.pdf` (Feucht et al. 2023, GRC Trans. 47). It has no text layer; OCR text saved to `data/derived/ert_feasibility/MT_steamboat_2021_ocr.txt` (via `.ocr_pdf()`, 250 dpi, 40 s). 25 broadband MT sites, mostly one 3.5 km N55E line, 100 m dipoles, over Upper and Middle Steamboat and the crest to the southwest; no station described over the Lower Terrace; <2 ohm-m Middle Steamboat anomaly read as acid-sulfate/argillic alteration. Added bib key `feucht2023`.
- Resistivity record from the literature (grep of pdftotext): White et al. 1964 pp. B59-B61 and plates 3-4 (traverses 19, 23, 5, 18, 1, 6; a = 100 and 200 ft; GS-1 minimum about 500-1,000 ohm-cm; sinter raises resistivity), White 1968 (600 to 1,300 ohm-cm, southwest axis), Sorey & Colvard 1992 (telluric/AMT/AEM, trough to 2 ohm-m), Skalbeck 2001 (helicopter EM, 610 m lines), Huebner 2007 (Redfield soundings). Inventory: `data/derived/ert_feasibility/historic_resistivity_inventory.csv`; plate-4 values read by eye, approximate.
- New `scripts/analysis/ert_feasibility_maps.R` (`build_ert_feasibility_outputs(con)`, read-only): five candidate lines (A repeat of traverse 19 at GS-1, B across fissure zone/SBW_0003, C GS-1 to South Steamboat well, D creek at SBW_0001, E resort tanks) with bearings from the nearest fault; table and gpkg in `data/derived/ert_feasibility/`, map in `output/figures/ert_feasibility/`. Bearings/lengths are placeholders. Plotted wells use `Locations` coordinates (the `Wells` row for South Steamboat well is about 120 m from its `Locations` coordinate).
- New memo `docs/outreach/ert_feasibility_memo.qmd` and PDF (6 pages): what exists, what ERT can and cannot answer (clay vs hot saline water; steam vs dry sinter), candidate lines, access and rights stated as unverified, questions for Dr. Kratt. The `Methods` resistivity paragraph in `03_methods.qmd` and the last-chapter sentence in `00_thesis_proposal.qmd` now cite White, Skalbeck and Feucht.
- Not done: no forward model; Plates 3-4 not georeferenced; deeds not read; Lynne et al. 2008 not on file; the proposal and chapters 03 were not re-rendered after the text edit; nothing committed. Action items are in section 22 of `docs/action_items_for_user.md`.

## Session 73 (2026-12-03): short thesis proposal restructured around the Lower Sinter Terrace; current understanding of the system

The only proposal document now is `manuscript/00_proposal_short.qmd` (renders to `output/reports/manuscript/` as pdf, html, docx; 47 pages, double spaced). **There is no 'long proposal': do not reference `00_thesis_proposal.qmd` or the chapter files from it; they will be rescoped into the thesis later and still carry old numbers.** Quarto's final move fails if the old PDF is open in a viewer (render, then copy `manuscript/00_proposal_short.pdf` over, or ask the user to close it).

**Thesis framing (agreed with Wendy Calvin's feedback).** Central question: how fluid evolves from a deep parent fluid to the Lower Sinter Terrace features and how that controls the thermal signal in Steamboat Creek. Spine of the thesis is the chloride-conductance proxy (RQ3, RQ4); chemistry (RQ1) supplies the end-member; resistivity and the geologic map (RQ2) are structural context; RQ5 is change and context. Five questions: RQ1 source and evolution; RQ2 structure (part 1 resistivity with Chris Kratt, conditional on access; part 2 geologic map with Jim Faulds); RQ3 conductance as chloride proxy (calibration, variable importance incl. a pre-specified ICP-MS tracer list B, Li, As, Cs, Rb, Sb, Br, Sr, Ba, corrections, error budget); RQ4 sampling design (pilot now, refined from measured pairs as a thesis result); RQ5 change and context (discharge series, monitoring-network summary, one multi-feature graph; barometric, precipitation and earthquake effects explored only in that graph). Targets: no more than 10 percent added to thermal-inflow error and R-squared of 0.8 or more (within the Yellowstone range; McCleskey flux error about 7 percent from 5 and 5). Document order: Motivation, Background (study area, how the chloride balance is done, Yellowstone method with equations, monitoring network and NDEP permit), Observations, Research questions with outcomes table, Methods, assumptions table, sampling design and cost, broader implication (leakage detection, stated once), timeline, program of study, acknowledgments, appendix of records and figures.

**Field and station facts now in the text.** The 2025 pipe was UNCAPPED when it erupted; the geyser was ended by pumping cold water for a few days and the pipe was then capped (volume and duration are not documented in Lindsey et al. 2026 or the NBMG timeline; ask NBMG/Dave Lostlen). SBRR was moved about 20 m downstream, below the Steamboat Ditch confluence, for summer ditch flow; the SBRR gauge (10349300), about 20 m away, is the semi-colocated discharge record from about September to May when the ditch is inactive (local knowledge to confirm: Little Washoe Lake flow supplies the creek and the Cranes Ditch diversion). SBGG is south of Steamboat Parkway near SBRR; it was chosen over SBBV for wetland-stagnation concerns; Sorey and Spielman (2008) found about half of the thermal inflow reaches the creek before the Parkway and the rest enters as groundwater seepage between the Parkway and Bella Vista Road, so an SBGG-based outflow is expected to be a LOWER BOUND on total thermal inflow (up to about half lower if that split holds) and is converted to the SBBV history by an SBBV-to-SBGG ratio from paired dates. In May 2026 steaming ground and mineralization were seen at the SBBV location (diffuse Steamboat flow or a separate system: unresolved). Logger placement: SBGG near the creek bed in deeper water, SBRR just below the surface in shallower water; a creek temperature logger sits beside each conductivity logger; hourly Reno air temperature is used only to flag air exposure. SBGG was found in open air at the 12 October retrieval; onset unknown. Working rule: delete the SBGG record from 29 September (daily temperature range change; sensitivity from 1 September), plus the field-visit disturbance rows; there is NO automatic pre-retrieval window and none should be proposed as a future correction. The newest conductivity download had not been ingested when this was written, so numbers may change.

**Poster.** The poster's 27 L/s was an average that included spring samples (not an upstream/downstream pair); the proposal's 58.7 plus or minus about 7.6 L/s applies the Sorey balance to the SBRR and SBBV pair with gauge discharge on 1 May 2026 (shortly before the ditch carried water). The user did this calculation (not Cary). Do not write that the poster 'was not assumed wrong'.

**Sampling design and cost (central, laboratory only).** Base design B2: seven-day daily window in January 2027 (outside a storm), biweekly through October 2027, isotopes at every creek visit, plus SBBV sampled four times (January, April, July, October) with the routine visits. B2 is $12,575 central; fallback A2 (monthly with isotopes) is $8,056. Storm capture is an add-on, not in the base (3 events x 6 samples x 2 stations, isotopes on all: $7,616). Terrace add-ons: logger springs and wells (about 8 sites) or all named features (about 12 sites), quarterly with isotopes. Isotopes are $40 per sample against about $165 for the ALS package. Conductance-reconstruction Monte Carlo (SBGG from 29 Sep removed): daily 3.6/3.1 percent, weekly 6.5/7.7, biweekly 9.1/8.6 at SBRR/SBGG (mean across sites: monthly 10.0, biweekly 8.7, weekly 7.1); this is conductance error, not chloride flux. A hindcast applies the 2027 calibration to the July to October 2026 record. A go/no-go checkpoint follows the January window (step explained by thermal water, R-squared above about 0.5). Weekly with isotopes costs about $9,000 more than B2.

**Counts to quote.** 404 samples with complete PHREEQC chemistry: 317 NDEP monitoring and records-request samples, 79 literature (Mariner and Janik, Sorey and Colvard, Lindsey), 8 from the user's 2026 campaign. NDEP permit UNEV2007204T2025-1 (30 May 2025) raised the combined injection limit from 49,500 to 55,000 gpm; as read from its Table E it makes monthly water chemistry a new requirement at the plant ports and the monitoring wells. The user plans further NDEP records requests through 2027.

**People and credit (decisions).** Cary Lindsey was the user's original advisor (thank her for guidance, data, poster). Rachel Micander planned to write on Steamboat but did not for her thesis; thank her, but do NOT cite her unpublished documents. T. Fischer and K. Mtili (UCSB PhD student) with P. Ruprecht collected and analyzed the fissure gas; Simon Paulson runs the stable isotope laboratory at UNR (isotopes); Nicole Wagoner advised; chemistry is by ALS. Gene Savoy is the owner of the Steamboat Hot Springs Healing Center and Spa (Kayla Ward is its manager); Phil Busick manages the adjacent former Dorothy Towne properties through his company and is not part of the resort. Chris Kratt's contribution and citation wording are still to be agreed with him (placeholder only). Co-authorship on gas, isotope and resistivity results is to be discussed with those collaborators. Access for resistivity is being sought from the spa (Kayla replied 30 Nov 2026 and copied Gene); fieldwork hoped for 14 to 20 December 2026.

**ERT work (also Session 72).** `docs/outreach/ert_feasibility_memo.qmd/.pdf`, `scripts/analysis/ert_feasibility_maps.R`, `data/derived/ert_feasibility/` (inventory, candidate lines A to E). The OCR text of the Ormat MT paper there is NOT committed (copyrighted; literature is cite-not-rehost).

**Code changes.** `scripts/analysis/sampling_cost_model.R`: storm events now `getOption('steamboat.storm_events', 2)` (the short proposal sets 0), new `storm_addon()` and `with_sbbv()`. `scripts/analysis/sampling_frequency/06_monte_carlo_air_exclusion.R`: final scenario removes only SBGG from 29 Sep (no pre-retrieval window), adds a 1 September sensitivity. New `scripts/analysis/proposal_appendix_figures.R` (cost-benefit, barometric, earthquake, Cl/B-by-well figures, network summary table). Gotchas: sourcing the cost model inside the live RStudio session fails with `cannot open file 'sample'` (a global object masks it); run it via `Rscript`. The `edit` tool intermittently fails on exact matches; `readLines()`/`writeLines()` splices work.

**Open items.** SBGG air-exposure start date and ingest of the newest conductivity data (then re-run the Monte Carlo and cost-benefit figure); how the poster's 27 L/s inputs were chosen (user recollection); cold-water kill volume and duration; Chris Kratt wording; whether site counts for add-ons (8 and 12) are right; the `docs/figures/SGW2026_2025temperatureseries_owencalahan.png` file is untracked and unreferenced (left alone).

## Session 74 (2026-12-04): December conductivity readout ingested; SBGG air-exposure window redefined; Monte Carlo and proposal numbers updated

- **New data.** Shuttle readout of 4 Dec 2026 (files copied to `data/raw/conductivity/raw/Conductivity_Logger_1_20261204.csv` and `Conductivity_logger_2_20261204.csv` because the shuttle reuses old file names and the importer dedups on file name). 24,816 new observations; record now runs 15 Jul to 22 Nov 2026 (UTC timestamps in the database). Backup: `database/archive/geochem_operational_pre_conductivity_dec2026_<ts>.sqlite`. Reno hourly air temperature extended to 3 Dec in `data/raw/airtemp/iem_asos_RNO_tmpf_2026-10-14_2026-12-04.csv`.
- **Visit dates.** The physical visits were 22 Aug, 10 Oct and 22 Nov (the "Logged" relaunch rows), not 12 Oct (12 Oct is the date of the shuttle readout folder). SBRR was moved about 20 m downstream, below the Steamboat Ditch confluence, on 22 Nov; records after that are at the new position (noted in `conductivity_logger_deployments.csv`; no new Location row yet).
- **SBGG air exposure.** Conductance does not reveal it (1,156 uS/cm until the pull, 1,158 after the relaunch). Temperature does: SBGG's daily range jumped from about 4 to 7 C on 29 Sep with SBRR unchanged, correlation with air rose to 0.8-0.9, and the range fell to 2-4 C after the logger went back in water at 15:54 local on 10 Oct. Deletion window is now 29 Sep to the 10 Oct relaunch (readings after it are kept); sensitivities start 25 Sep or 1 Sep. The deleted values are not creek conductivity, and the SC25 correction also uses the logger's own (air) temperature.
- **November events (SBGG).** Conductance rose from about 1,100 to 1,600 uS/cm over 1-3 Nov while SBRR stayed near 310 and no rain fell (cause unknown; ditch operations are a candidate, ask the user), declined to 1,100-1,300 by 14-17 Nov, and fell to 540-700 in the 18-19 Nov storm (Reno: 18.3 mm rain + 8 mm snow, then 9.4 mm; GHCN daily to 25 Nov was fetched for this check but is not in the database, which stops at 10 Nov). SBRR rose briefly to about 410 on 19-20 Nov. Smaller dilution dips followed rain on 21-22 Oct, 31 Oct and 13 Nov. The final readings of 22 Nov (about 17-18 uS/cm) are the pulls, not creek values; the loggers were in water until then.
- **Monte Carlo (final scenario), mean reconstruction error, SBRR / SBGG:** daily 3.3 / 4.9 percent, 2 days 4.5 / 7.0, weekly 8.1 / 11.6, biweekly 10.0 / 16.5; mean of the two stations 4, 10, 13 and 16 percent for daily, weekly, biweekly and monthly. Biweekly (B2) no longer meets the 10 percent target on this metric; the proposal now says the metric is what sparse chloride interpolated without the proxy would miss, argues the proxy resolves such events and the samples calibrate it across conductance range and seasons, and keeps B2 with A2 as fallback. This is a decision the user should confirm. Costs unchanged (B2 $12,575, A2 $8,056, weekly with isotopes about $9,000 more than B2).
- **Code.** `06_monte_carlo_air_exclusion.R` scenarios now use a deletion window (`from`, `to`) and no pre-retrieval window; `proposal_appendix_figures.R` and `proposal_timeseries_figures.R` use the same window. The PDF could not be placed in `output/reports/manuscript/` because the old file was open; the new one is at `manuscript/00_proposal_short.pdf` after a render.

## Session 75 (2026-12-05/06): 3D viewer, Plate 3 georeference, NDOM elevation screen, well coordinate corrections, clean-rebuild fixes, proposed ERT lines, cleanup

- **3D viewer** (`scripts/analysis/build_3d_viewer.R`, helpers in `viewer_layers_helpers.R`; `output/viewer/steamboat_3d_viewer.html`, self-contained, about 59 MB): DEM (1 m 3DEP mosaic), Dhakal and White faults and projected fault planes, fissures, White (1964) traverse lines with resistivity curtains/points, gravity, magnetics, self-potential and profile curves, Plate 1/3 geologic maps and Plate 2 sections draped or hung at their holes, NHD creek/ditch lines, a schematic water table, database wells and sites, October and July 2025 drone thermal-infrared grids and their difference, and (new) the proposed ERT lines P1-P5 (optional P3b). All layers are switched from a JavaScript side panel; `window.svApi` (`setLayers`, `showTraverses`, `hideNames`, `axesOff`, `hidePanel`, `view`) lets a script set the scene. Limits: curtains are two nominal depth blocks, the water table is a visualization aid, thermal layers are skin temperature.
- **Proposal figure** (`scripts/analysis/proposal_viewer_figure.R`, `build_proposal_viewer_figure()`): copies the viewer HTML, injects a call to `svApi`, captures it with `chromote` driving Edge (a plain `msedge --screenshot` produced a blank page because the 59 MB page had not finished loading; chromote waits for the canvas) and trims with `magick`. Output `output/figures/manuscript/viewer_proposed_lines.png`, used as Figure 5 / Table 3 in the short proposal's RQ2 paragraph. Read and write the viewer HTML as bytes (`readChar(..., useBytes = TRUE)` / `writeBin`); a `readLines` round trip corrupted the embedded Plotly script (SyntaxError, `Plotly is not defined`).
- **Plate 3 georeference refinement** (`plate3_georef_refine.R`): keeps the delivered affine georeference and adds a local radial-basis shift honoring hand-maintained control points (`data/raw/arcgis/white_plate3/plate3_added_control_points.csv`, force-added to git); validation points are checked, not used. Resort tank SBW_0002 and coarse NBMG Steamboat well coordinates are deliberately not controls.
- **Other new analysis scripts**: `fault_trace_offset.R` (White vs Dhakal fault trace offsets), `thermal_tir_grids.R` (3 m July/October grids and difference), `tir_alignment_check.R` (phase-correlation shift between flights), `digitize_traverse_curves.R` / `digitize_traverses_batch.R` / `build_traverse_point_layer.R` (White traverses). Raster outputs under `data/derived` are not tracked.
- **NDOM permit elevation screen**: `data/derived/ndom_permit_elevation_screen.csv` and `ndom_permit_elevation_vs_dem.csv`; the screen reports which permit elevations were not used (10) and why, so DEM-derived elevations are not replaced by implausible permit values. `viewer_audit_well_elevation_vs_dem.csv` and `docs/notes/viewer_audit_2026-12-05.md` hold the viewer audit.
- **Well coordinate corrections**: `data/raw/wells/well_coordinate_corrections.csv` + `scripts/ingest/apply_well_coordinate_corrections.R` (pipeline step 'WELL COORDINATE CORRECTIONS', after NDOM and NBMG). A row applies only while the stored coordinate still equals the recorded old coordinate (1 m), so manual fixes are never overwritten and a rebuild puts the correction back. Examples: Steamboat No. 2 and No. 4 (moved to the Plate 3 symbols), GS-1 (sheet position replaces the NBMG coordinate 105 m away). The CSV is git-ignored under `data/raw/` and needs `git add -f`.
- **Clean-rebuild fixes (order matters)**: (1) `ingest_ndom_wells` now runs BEFORE the NBMG compilation, because fill-only ingestion never lets precise NDOM permit coordinates replace NBMG's coarse ones if NBMG loads first; (2) a second `ingest_white_geyser_features` pass runs after the Skalbeck, Collar and well-log ingests so GS-1 and Herz 1/2 exist when it fills them; (3) `ingest_historical_skalbeck2001.R`, `ingest_ndom_wells.R` and `parse_sgs_ocr_text.R` fixes found by the clean DEMO rebuilds. Rule: clean rebuilds expose order dependence that an incrementally grown operational database hides; compare the clean DEMO against operational after any ingest change.
- **Proposed ERT lines**: `data/derived/ert_feasibility/proposed_ert_lines_2026-12.csv` and `proposed_ert_line_crossings_2026-12.csv` (P1 710 m strike line through the fissure zone and capped pipe; P2 repeats White T19; P3 repeats T23; P4 short cross-creek line; P5 creek-parallel; optional P3b repeats T5; about 10 spreads, about 6 field days, minimum set P1-P3 in 2-3 days). Digitize White T25, T2 and T17 first. Access is conditional on the spa.
- **Repository cleanup**: root PNGs moved to `Figures/` (the differing root `isotope_mixing_plot.png` is `Figures/isotope_mixing_plot_root_version.png`); stale root `ROADMAP.html` removed (June copy); dated working notes moved to `docs/notes/`; `.gitignore` now excludes `data/derived/arcgis_export_26911/`, `data/derived/**/*.tif` and White traverse plate crops. Deletion candidates (superseded export folder, scratch database, OCR text of a copyrighted paper, empty `Photo_Archive/`, `Steamboat_project/` RStudio leftovers) were moved to the assistant scratch folder, not deleted. `database/archive/` (48 GB, 112 backups) pruning awaits an explicit go-ahead.
- **Gotchas**: a global object can mask functions when sourcing inside the live RStudio session; the auto-mode safety check blocks `rm -rf`, `git checkout --` and similar even after plan approval, so move to scratch instead and ask for explicit confirmation of irreversible steps.

### Session 75 addendum (2026-12-06): well coordinate differences and second clean DEMO rebuild

- Evidence table `data/derived/well_coordinate_clean_rebuild_differences.csv` (demo vs operational, source rank, DEM elevation gap). Five rows applied to operational (Peigh, Cox I-1, Curti Domestic and Barn, Herz Domestic; Plate 3 or NBMG NAD27 position replaces the older one); 83C-6ST1 and nine more (GS-2, 34-32, GS-8, 21-32, 41-5, GS-3, GS-4, GS-7, SBW_0003) are rows with old = the rebuild value, so a rebuild puts the reviewed position back.
- The second clean DEMO rebuild had no failed stages and NDOM loaded before NBMG. It showed that NBMG and Dhakal points loaded before NDOM or Plate 3 survive fill-only ingestion, hence the extra rows. On a copy of the rebuilt demo the corrections left 6 differences (three provisional NDWR logs, GS-5 at 8 m, Herz 1 and 2, which are created after the corrections step). A third full rebuild was not run to confirm.
- A rebuild overwrites tracked files in data/derived, docs/data and docs/figures: snapshot them first and restore after.
