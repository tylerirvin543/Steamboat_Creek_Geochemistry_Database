Steamboat Hydrothermal Data Platform
================
Tyler Irvin

- [Overview](#overview)
- [Setup and Running the
  Pipeline](#setup-and-running-the-pipeline)
  - [Prerequisites](#prerequisites)
  - [First-Time Setup](#first-time-setup)
  - [Running Non-Interactively /
    Scripted](#running-non-interactively--scripted)
  - [Typical Workflows](#typical-workflows)
  - [Where Outputs Land](#where-outputs-land)
- [Scientific Context and Purpose](#scientific-context-and-purpose)
- [System Architecture](#system-architecture)
  - [Repository Structure](#repository-structure)
- [ETL Pipeline
  (Extract–Transform–Load)](#etl-pipeline-extracttransformload)
  - [The system implements a structured ETL
    workflow:](#the-system-implements-a-structured-etl-workflow)
- [Raw Data Inputs and User
  Interaction](#raw-data-inputs-and-user-interaction)
  - [How Users Interact with Raw
    Data](#how-users-interact-with-raw-data)
- [Database and Data Model](#database-and-data-model)
- [Analysis Views](#analysis-views)
- [Hydraulic Gradient System](#hydraulic-gradient-system)
- [Script Architecture and Pipeline
  Execution](#script-architecture-and-pipeline-execution)
  - [Documentation by Folder](#documentation-by-folder)
  - [User Data Ingestion](#user-data-ingestion)
- [Database Structure](#database-structure)
  - [Core Tables](#core-tables)
  - [Analysis Layer (Views)](#analysis-layer-views)
  - [Hydrologic Views](#hydrologic-views)
  - [Spatial Views (GIS)](#spatial-views-gis)
- [Quality Control System](#quality-control-system)
  - [QA / QC Framework](#qa--qc-framework)
  - [Outputs](#outputs)
  - [Design Principle](#design-principle)
- [GIS Export and Spatial
  Integration](#gis-export-and-spatial-integration)
- [Future Development](#future-development)
- [Why This System Matters](#why-this-system-matters)
- [Hydraulic Gradient System](#hydraulic-gradient-system-1)
  - [Status: ✅ Implemented](#status-white_check_mark-implemented)
  - [Outputs](#outputs-1)
  - [Scientific Use](#scientific-use)
- [Geochemistry System](#geochemistry-system)
  - [Status: ✅ Implemented
    (initial)](#status-white_check_mark-implemented-initial)
  - [Capabilities](#capabilities-1)
- [Temperature System](#temperature-system)
  - [Status: ✅ Implemented](#status-white_check_mark-implemented-1)
  - [Use](#use)
- [PHREEQC Geochemical Modeling](#phreeqc-geochemical-modeling)
  - [Goal](#goal)
  - [Planned Outputs](#planned-outputs)
  - [Design](#design)
- [Isotope System (Next Phase)](#isotope-system-next-phase)
  - [Planned Integration](#planned-integration)
  - [Purpose](#purpose)
  - [Design Principle](#design-principle-1)
- [Flux System (Planned)](#flux-system-planned)
  - [Future Table](#future-table)
  - [Purpose](#purpose-1)
  - [Troubleshooting and Expected
    Errors](#troubleshooting-and-expected-errors)
  - [Debugging Individual Ingest
    Pipelines](#debugging-individual-ingest-pipelines)
  - [Why This Approach Matters](#why-this-approach-matters)
  - [Link to Github Pages Hosted Website for
    Index.html](#link-to-github-pages-hosted-website-for-indexhtml)
  - [Citation & Reuse](#citation--reuse)

# Overview

This repository implements a **fully reproducible hydrothermal data
platform** for Steamboat Springs, Nevada. It integrates hydrologic,
geochemical, thermal, and (future) isotopic datasets into a single
relational database, enabling consistent analysis of system behavior
through space and time. The system is designed for iterative field
campaigns, regulatory data integration, and research-grade
interpretation workflows, with outputs suitable for both GIS
environments and geochemical modeling platforms such as PHREEQC.

The underlying goal is to transform fragmented environmental
observations into a **coherent, queryable representation of the
hydrothermal system**, where hydraulic state, thermal behavior, and
chemical evolution can be analyzed together.

------------------------------------------------------------------------

# Setup and Running the Pipeline

This section is the practical "clone it and run it" companion to the
architecture description above.

## Prerequisites

- **R** 4.3 or newer (developed and verified against 4.6.1).
- **RStudio** is assumed but not required -- everything here is plain R
  invoked via `Rscript` or `source()`.
- **Core R packages**: `DBI`, `RSQLite`, `dplyr`, `tidyverse`, `readxl`,
  `rmarkdown`, `sf`, `lubridate`, `here`, `zoo`. Install with:

  ``` r
  install.packages(c("DBI", "RSQLite", "tidyverse", "readxl",
                     "rmarkdown", "sf", "lubridate", "here", "zoo"))
  ```

- **Optional, feature-specific packages** -- only needed if you enable
  the corresponding pipeline stage:
  - `ranger`, `mgcv` -- Cl sampling-frequency modeling
    (`scripts/analysis/sampling_frequency/`).
  - `ggdist`, `ggbeeswarm`, `ggalluvial`, `ComplexHeatmap` (the last via
    `BiocManager::install("ComplexHeatmap")`) -- website chemistry
    visualizations.
  - `tesseract`, `pdftools` -- well-log/NDEP-PRR PDF OCR
    (`scripts/ingest/ingest_well_logs.R`,
    `scripts/ingest/ingest_ndep_prr.R`). Requires
    `Sys.setenv(R_USER_DATA_DIR = "<project>/.tesseract_cache")` to be
    set **before** `library(tesseract)` on a locked-down machine, so the
    package's language-data cache lands inside the project instead of a
    user profile directory it may not be allowed to create (see
    Troubleshooting below).
  - `exiftool` (external binary, bundled at
    `data/raw/images/exiftool/exiftool.exe`) -- photo/video GPS
    extraction (`scripts/ingest/ingest_image_locations.R`).
  - `DiagrammeR`, `DiagrammeRsvg`, `rsvg`, `qrcode`, `av` -- documentation
    diagrams, the poster QR code, and video compression respectively;
    none of these affect the database or GIS outputs.
  - **PHREEQC** (external executable, not an R package) -- required only
    for `RUN_ANALYSIS$phreeqc*` stages. Install USGS PHREEQC and confirm
    it resolves at
    `C:/Program Files/USGS/phreeqc/bin/Release/phreeqc.exe`, or put
    `phreeqc` on your `PATH` -- `scripts/phreeqc/utils_phreeqc.R` checks
    both locations automatically and errors clearly
    (`"PHREEQC executable not found"`) if neither resolves. No PHREEQC
    stage runs unless explicitly toggled on (see below), so its absence
    never blocks a normal ingestion/QC/website run.

## First-Time Setup

1. Clone the repository and open `Steamboat_Geochemistry_Database.Rproj`
   in RStudio (or just set it as your R working directory).
2. Install the core packages above.
3. Decide which database you want to work against:
   - `database/geochem_demo.sqlite` -- safe to delete/rebuild at will;
     use this the first time, or whenever you just want to see the
     pipeline run end-to-end without touching real field data.
   - `database/geochem_operational.sqlite` -- the real, persistent
     research database. Treat it like production: **back it up to**
     `database/archive/<name>_<timestamp>.sqlite` before any run that
     changes schema or re-ingests a large source, even though most
     individual ingest scripts are idempotent on their own.
4. Source the orchestrator:

   ``` r
   source("scripts/run_pipeline.R")
   ```

   Run interactively in RStudio with nothing pre-set, it will ask three
   questions via `utils::menu()` -- target database (DEMO/OPERATIONAL),
   ingestion profile (all sources / core chemistry only / skip
   ingestion), and whether to rebuild the website -- then run
   unattended. This is the easiest way to do a first smoke test.

## Running Non-Interactively / Scripted

For `Rscript`, CI, or any run where you want to bypass the menu prompts,
assign `MODE`, `RUN_INGEST`, `RUN_ANALYSIS`, and/or `BUILD_WEBSITE` as
plain variables **before** sourcing the script -- any variable already
set is left alone and its prompt is skipped:

``` r
MODE <- "OPERATIONAL"          # "DEMO" or "OPERATIONAL"

RUN_INGEST <- list(
  ndep = TRUE, field = TRUE, logger = TRUE, ndwr = TRUE,
  conductivity = TRUE, well_network = TRUE, well_logs = FALSE,
  ndom_wells = TRUE, ndwr_stream_flow = TRUE,
  historical_sorey1992 = FALSE          # only needed once; see AGENTS.md
)

RUN_ANALYSIS <- list(
  phreeqc = FALSE,                      # opt-in: calls an external .exe per sample
  phreeqc_mixing = FALSE, phreeqc_inverse = FALSE, phreeqc_gas_phase = FALSE,
  leapfrog_export = FALSE
)

BUILD_WEBSITE <- FALSE

source("scripts/run_pipeline.R")
```

`run_pipeline.R` itself is the authoritative list of every `RUN_INGEST`/
`RUN_ANALYSIS` flag and its default per profile -- treat the example
above as illustrative, not exhaustive; the values shown are the ones
most likely to be toggled, not every field this project has ever added.
Non-interactive runs with nothing set at all default safely to
`MODE = "DEMO"` with every working ingest source enabled and both
`RUN_ANALYSIS` and `BUILD_WEBSITE` off.

## Typical Workflows

- **Quick smoke test** -- run interactively against DEMO, accept the
  default menu answers. Good for verifying the environment is set up
  correctly after a fresh clone or a dependency change.
- **Routine field-data update (OPERATIONAL)** -- back up the database,
  then set only the `RUN_INGEST` flags for the sources that actually
  have new files (e.g. `field = TRUE`, everything else `FALSE`) to avoid
  unnecessary re-processing of unchanged sources.
- **Full OPERATIONAL rebuild** (after a schema change, or to verify
  nothing has silently drifted) -- back up first, then run with every
  `RUN_INGEST` flag `TRUE`. Expect the well-log OCR stage alone to take
  several minutes if it is included.
- **PHREEQC / Leapfrog runs** -- these are always opt-in
  (`RUN_ANALYSIS`), never triggered by a plain ingestion run, since they
  call an external executable or are meant to seed a separate desktop
  tool. Enable only the specific flag you need.
- **Website rebuild only** -- set `RUN_INGEST` to skip everything
  (profile 3 in the interactive menu, or every flag `FALSE`) and
  `BUILD_WEBSITE <- TRUE` to re-render `website/*.Rmd` into `docs/`
  without touching the database at all.

## Quick Console Commands for Common Tasks

Every command below assumes the R working directory is the project
root (RStudio does this automatically if you open the `.Rproj`). Each
is a self-contained snippet -- paste the whole block into the console.

**Full ingest + analysis (profile 1), OPERATIONAL database:**
``` r
MODE <- "OPERATIONAL"
RUN_INGEST <- list(ndep = TRUE, field = TRUE, logger = TRUE, conductivity = TRUE,
  ndwr = TRUE, lab = TRUE, isotope = TRUE, flux = TRUE, usgs = TRUE,
  usgs_historic_chem = TRUE, noaa_weather = TRUE, image_locations = TRUE,
  ndep_prr = TRUE, monitor_well_locations = TRUE, promote_ndep_staged = TRUE,
  well_network = TRUE, well_logs = TRUE, ndom_wells = TRUE, ndwr_stream_flow = TRUE,
  historical_sorey1992 = TRUE, mariner_janik_1995 = TRUE, skalbeck2001 = TRUE, barometric_pressure = TRUE,
  earthquakes = TRUE, fault_traces = TRUE)
BUILD_WEBSITE <- TRUE
source("scripts/run_pipeline.R")
```

**Chemistry-only re-ingest (profile 2) -- when only new field/lab/NDEP data arrived:**
``` r
MODE <- "OPERATIONAL"
RUN_INGEST <- list(ndep = TRUE, field = TRUE, lab = TRUE, isotope = TRUE, flux = TRUE,
  logger = FALSE, conductivity = FALSE, ndwr = FALSE, usgs = FALSE,
  usgs_historic_chem = FALSE, noaa_weather = FALSE, image_locations = FALSE,
  ndep_prr = FALSE, monitor_well_locations = TRUE, promote_ndep_staged = TRUE,
  well_network = TRUE, well_logs = FALSE, ndom_wells = FALSE, ndwr_stream_flow = FALSE,
  historical_sorey1992 = FALSE, mariner_janik_1995 = FALSE, skalbeck2001 = FALSE, barometric_pressure = FALSE,
  earthquakes = FALSE, fault_traces = FALSE)
BUILD_WEBSITE <- FALSE
source("scripts/run_pipeline.R")
```

**Skip ingestion entirely -- just rebuild views/QC/reports/website from what's already in the database (profile 3):**
``` r
MODE <- "OPERATIONAL"
RUN_INGEST <- setNames(as.list(rep(FALSE, 24)),
  c("ndep","field","logger","conductivity","ndwr","lab","isotope","flux","usgs",
    "usgs_historic_chem","noaa_weather","image_locations","ndep_prr",
    "monitor_well_locations","promote_ndep_staged","well_network","well_logs",
    "ndom_wells","ndwr_stream_flow","historical_sorey1992","mariner_janik_1995","skalbeck2001",
    "barometric_pressure","earthquakes","fault_traces"))
BUILD_WEBSITE <- TRUE
source("scripts/run_pipeline.R")
```

**Run PHREEQC speciation/saturation-index only** (auto-skips if nothing changed since the last run -- see `should_rerun_phreeqc()`):
``` r
RUN_ANALYSIS <- list(phreeqc = TRUE)
MODE <- "OPERATIONAL"; RUN_INGEST <- profile_presets <- NULL  # see note below
source("scripts/run_pipeline.R")
```
(If you've already sourced `run_pipeline.R` once this session and just
want to re-run PHREEQC without a full pipeline pass, call the function
directly instead: `con <- dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite"); source("scripts/phreeqc/09_run_phreeqc.R"); run_phreeqc_pipeline(con)`.)

**Run a real PHREEQC mixing/inverse/gas-phase config row** (after filling in
`data/raw/phreeqc/{mixing,inverse,gas_phase}_config.csv` with real sample_ids -- never guessed automatically):
``` r
RUN_ANALYSIS <- list(phreeqc = TRUE, phreeqc_mixing = TRUE, phreeqc_inverse = TRUE, phreeqc_gas_phase = TRUE)
source("scripts/run_pipeline.R")
```

**Export the GeoPackage only** (no ingestion, uses whatever is already in the database):
``` r
con <- DBI::dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite")
source("scripts/ingest/create_gis_views.R"); create_gis_views(con)
source("scripts/ingest/export_geopackage.R"); export_geopackage(con)
```

**Export the Leapfrog well CSVs only:**
``` r
con <- DBI::dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite")
source("scripts/leapfrog/export_leapfrog.R"); export_leapfrog(con)
```

**Render one notebook / the whole `notebooks/` project:**
``` r
quarto::quarto_render("notebooks/07_historical_context_sorey1992.qmd")  # one file
quarto::quarto_render("notebooks")                                      # everything
```

**Render the website only** (never call `rmarkdown::render_site()` directly -- it deletes anything under `docs/` with no source in `website/`, including `docs/literature/`; always go through the protected wrapper):
``` r
con <- DBI::dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite")
source("scripts/run_pipeline.R")  # define the functions, then Ctrl+C / interrupt once db connects if you only need the function defs
export_website_data_files(con); build_website(); export_website_data_files(con)
```

**Regenerate the facies/mixing/SI diagnostic figures only** (re-reads
whatever the database currently contains -- every function below
always re-queries fresh, there is no caching/staleness risk):
``` r
con <- DBI::dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite")
source("scripts/analysis/cluster_hydrochemical_facies.R")
source("scripts/analysis/build_facies_diagnostic_plots.R")
fc <- run_facies_clustering(con)
plot_facies_dendrogram(fc); plot_facies_silhouette_diagnostic(fc)
plot_facies_agreement_heatmap(fc); plot_facies_alluvial(fc); plot_facies_ion_raincloud(fc)
source("scripts/analysis/build_mixing_and_distribution_plots.R")
plot_mixing_fraction_distribution(con); plot_si_distribution_by_group(con)
```
Or regenerate all of them (plus the random-forest importance figure)
in one pipeline pass, without touching ingestion:
``` r
RUN_ANALYSIS <- list(diagnostic_figures = TRUE, facies_rf_importance = TRUE)
MODE <- "OPERATIONAL"
RUN_INGEST <- setNames(as.list(rep(FALSE, 24)),
  c("ndep","field","logger","conductivity","ndwr","lab","isotope","flux","usgs",
    "usgs_historic_chem","noaa_weather","image_locations","ndep_prr",
    "monitor_well_locations","promote_ndep_staged","well_network","well_logs",
    "ndom_wells","ndwr_stream_flow","historical_sorey1992","mariner_janik_1995","skalbeck2001",
    "barometric_pressure","earthquakes","fault_traces"))
BUILD_WEBSITE <- FALSE
source("scripts/run_pipeline.R")
```

**Run the random-forest facies-importance check on its own:**
``` r
con <- DBI::dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite")
source("scripts/analysis/cluster_hydrochemical_facies.R")
source("scripts/analysis/facies_random_forest.R")
fc <- run_facies_clustering(con)
rf <- run_facies_random_forest(fc)
rf$plot_importance  # OOB error / held-out test accuracy printed to console too
```

**Run QC only:**
``` r
con <- DBI::dbConnect(RSQLite::SQLite(), "database/geochem_operational.sqlite")
source("scripts/qc/qc_data_integrity_checks.R"); run_qc_checks(con)
```

Sourcing `scripts/run_pipeline.R` (with no flags pre-set) also prints a
full **flag reference table** to the console before doing anything else
-- every `RUN_INGEST`/`RUN_ANALYSIS` name, its current value, and a
one-line description -- so you can always check what a run will do
without opening the script.

## Notebook Map and Run Order

`notebooks/` holds this project's living-reference Quarto notebooks --
each one a real (not slideware) record of a scientific question, the
code that answers it, and its current real-vs-synthetic status. This
table is a quick index; each notebook's own opening section states its
question and status in more detail.

| # | File | Question | Real data? | Depends on |
|---|------|----------|------------|------------|
| 00 | `00_full_report.qmd` | Combines 01-08 into one PDF/HTML report | -- | 01-08 |
| 01 | `01_conductivity_temporal_structure.qmd` | Diurnal/seasonal structure in the conductivity record; minimum Cl-sampling frequency | Real (conductivity); synthetic (Cl-conductance model, self-test only) | -- |
| 02 | `02_sc_discharge_weather.qmd` | SC vs. USGS discharge and regional precipitation | Real (SC, weather); USGS discharge not yet populated | -- |
| 03 | `03_temperature_sc_correlation.qmd` | Lagged cross-correlation, temperature loggers vs. conductivity | Real | -- |
| 04 | `04_photo_location_workflow.qmd` | How photo-derived GPS becomes a `Locations` row | Real (process doc) | -- |
| 05 | `05_data_inventory_and_well_network.qmd` | Data-availability audit; well/port/injection network; well-log OCR; NDOM/NDWR cross-validation | Real | -- |
| 06 | `06_phreeqc_geochemical_modeling.qmd` | Speciation, saturation indices, geothermometry, mixing/inverse/gas-phase modeling | Real (speciation/SI/geothermometry); representative, not time-paired, end-members for mixing/inverse | -- |
| 07 | `07_historical_context_sorey1992.qmd` | Cross-references Sorey & Colvard (1992) against this database; carries the Skalbeck (2001) subsurface model and several hydrology side-analyses (see note below) | Real | -- |
| 08 | `08_statistical_synthesis.qmd` | Equations + code for every statistical method used project-wide; additional cross-cutting stats (correlation matrix, PCA, mixed-effects trend, variogram) | Real | Reads the *persisted* `Facies_Cluster_Assignments`/`Facies_Cluster_Runs` tables (populated by `run_pipeline.R`'s `RUN_ANALYSIS$facies_clusters` flag or a manual `register_facies_clusters()` call) -- does not require notebook 07 to have run in the same session |
| 09 | `09_sampling_campaign_design.qmd` | Real Monte Carlo sampling-frequency result on the actual SBRR/SBGG conductivity record; feeds the calibration-sampling recommendation | Real | Reuses `scripts/analysis/sampling_frequency/04_monte_carlo_subsampling.R`, the same framework notebook 01 demonstrates on synthetic data |

**Known organizational issue, not yet fixed**: notebook 07 has grown well
beyond its title (Sorey & Colvard 1992 historical context) to also cover
the Skalbeck (2001) subsurface geologic model and several "homeless"
hydrology side-analyses (Steamboat Ditch losing-reach hypothesis,
Truckee-Ditch chemical separation, local seismicity vs. water level,
temperature-vs-barometric-pressure). A future split (e.g. a dedicated
`10_subsurface_geologic_model.qmd` for the Skalbeck thread) is a
concrete, scoped next step -- not attempted yet because it needs
dedicated time for careful line-range surgery and a full re-render
cycle, not a partial edit.

Notebooks 06/07/08 carry a `notebooks/_freeze/` cache (they hit the live
database and, for 06, the real PHREEQC executable -- expensive to
re-run on every render); 00-05 and 09 do not, since they re-run cheaply
and safely on every render.

## Where Outputs Land

- `docs/` -- the rendered documentation website (GitHub Pages source);
  regenerated entirely by `build_website()` on every website rebuild --
  never hand-edit files here directly.
- `output/` -- pipeline reports, the GeoPackage export, QC figures, the
  data-availability chart; treated as disposable/regenerable, not
  version-controlled.
- `data/derived/` -- analysis-stage CSV outputs (e.g. NDOM coordinate
  discrepancies, well-log match candidates, sampling-frequency results).
- `database/archive/` -- manual timestamped backups made before a
  risky operation; nothing here is auto-pruned, so periodically review
  it if disk space matters.

------------------------------------------------------------------------

# Scientific Context and Purpose

This project addresses a central hydrothermal question:

> **What is the hydraulic, thermal, and geochemical state of the system
> through time and space?**

To support this, the system combines:

- groundwater level data (hydraulic head and gradients)
- geochemical measurements (major ions, field chemistry)
- continuous temperature monitoring
- future isotope tracers and thermodynamic modeling

These datasets collectively enable interpretation of groundwater flow,
fluid mixing, recharge sources, and hydrothermal upflow zones. The
platform is not just a database, but an **analytical framework for
geothermal system characterization**.


## Key Literature Sources

Several published sources are treated as load-bearing references
throughout this project (cited fully in
`docs/literature/annotated_bibliography.qmd`, in chronological
order):

- **Sorey, M.L. and Colvard, E.M. (1992)** and Sorey's related
  1979/2000/2008/2017 chloride-discharge papers -- the classic USGS
  study of thermal-water discharge to Steamboat Creek, and this
  project's own ~70-year discharge-through-time baseline.
- **Dhakal et al. (2025)** -- the current Ormat/CPI numerical model
  of the reservoir (Volsung), whose production well -> port ->
  injection well flow diagram this project's `Production_Port_Links`/
  `Port_Injection_Links` tables directly transcribe, and whose grid
  domain/permeability-anisotropy values inform the Leapfrog zonation
  discussion below.
- **Klein, Johnson & Spielman (2007)** -- the single most useful map
  of the historical groundwater monitor-well network at Steamboat.
- **Skalbeck, J.D. (2001)** -- a UNR PhD dissertation combining
  2.75-D gravity/aeromagnetic forward modeling with Cl/B mixing
  analysis, and this project's single richest hydraulic-
  conductivity/confining-layer reference. Three real datasets from
  it are ingested directly: (1) Table A-2's 241-point Qal/Tv/
  AltKgdpKm/Kgd depth-to-bedrock grid (`Geophysical_Depth_Model_
  Points`), exported as both real Leapfrog horizon points and, as of
  2026-09-26, per-point "mini well log" formation intervals
  (`geophysical_lithology_intervals.csv` -- see "Planned: Leapfrog
  3D geologic model export" below); (2) Table 3's 41 named well-
  control points, each with its own real depth-to-Tv/Kgd/pKm/total-
  depth log, feeding the SAME formation-unit-constrained
  `Well_Lithology` vocabulary as real well logs; (3) real dated Cl/B
  chemistry (Tables 1/2/B-1/B-2) and, for SBG-TH1/2/3, a genuine
  1985-1998 monthly water-depth series -- one of very few pre-2000
  continuous water-level records in this entire project. See
  `scripts/ingest/ingest_historical_skalbeck2001.R` and
  `notebooks/07_historical_context_sorey1992.qmd`'s Skalbeck section
  for the full detail, including the real Table A-2/B-2 OCR-
  parsing caveats documented there.

- **Nehring, N.L. (1979, 1980)** -- early USGS geochemical studies;
  the 1980 report's Table 7 (real well data reproduced from White
  1968a: depth, temperature, enthalpy, Cl) is now ingested
  (`ingest_historical_nehring1980.R`), adding 15 new provisional
  1960s-era wells (GS-1 through GS-4, GS-8, Mt Rose 1, Herz 1/2,
  E Reno, W Reno, Senges, Rodeo, SB-4, No. 32, SSW) not previously
  in this database.
- **Vaughan et al. (2005)** -- real airborne thermal-infrared
  mineral mapping (MASTER/SEBASS) of the surface acid-sulfate
  alteration zone (kaolinite/montmorillonite/alunite). A real,
  qualitative cross-reference for this project's `AltKgdpKm` unit
  (the same class of clay alteration, lower-permeability than fresh
  rock) -- gives no numeric hydraulic-conductivity value itself, so
  this remains qualitative, not quantitative.
- **White, D.E., Thompson, G.A. & Sandberg, C.H. (1964, USGS PP
  458-B)** and **White, D.E. (1968, USGS PP 458-C)** -- the classic
  geologic/hydrologic characterization of the whole Steamboat system,
  read in full (2026-10-24) with a specific focus on the Lower Sinter
  Terrace ("Low Terrace" in White's own terminology). Real findings
  now used directly in this project: a two-layer shallow-saline/
  deep-meteoric mixing structure at the South Steamboat well,
  hydraulically connected to an erupting production well; the
  Lower Terrace's chief hot-water aquifer (an andesitic tuff-breccia
  dike at drill hole GS-1, 158 C at 193 ft -- the terrace's hottest
  point); and "Steamboat well 4," a 1947-48 uncapped Low Terrace well
  that erupted continuously once drilling hit its aquifer -- a direct
  historical analog to the 2025 Busick-property eruption, with
  chemistry of the same real magnitude as this project's own 2026
  resort-tank sample. Plate 2's real, scaled cross-sections through
  the Low Terrace/GS-1 and the South Steamboat well are a future
  Leapfrog-section/georeferencing candidate. A real citation-key swap
  in `manuscript/references.bib` (`white1968` was actually the 1964
  paper) was found and fixed in the same pass.
------------------------------------------------------------------------

# System Architecture

The system follows a strict layered structure:

**Raw data → Normalized database → Analysis views → Computation →
Export**

Raw datasets are never modified directly. Instead, ingestion scripts
normalize external data into a consistent relational schema. Analysis
views then define reusable, standardized datasets that drive all
computation, modeling, and GIS outputs.

This separation ensures reproducibility and prevents contamination of
raw observations with downstream interpretation.

------------------------------------------------------------------------

## Repository Structure

```
data/           raw (gitignored), processed, derived (small tables tracked; rasters and exports ignored)
database/       SQLite databases (gitignored), schema files 01-31, archive/ of timestamped backups (local only)
scripts/        ingest/, analysis/, qc/, phreeqc/, leapfrog/, templates/, documentation/, run_pipeline.R
notebooks/      living reference notebooks 01-10 and 00_full_report.qmd
manuscript/     short thesis proposal (00_proposal_short.qmd) and chapter drafts
docs/           GitHub Pages site output, notes/ (working notes), outreach/, action_items_for_user.md
website/        R Markdown sources for the documentation site
phreeqc/        PHREEQC run inputs/outputs
Figures/        hand-made and template-generated figures (isotope, diagram and upflow plots)
output/         generated figures, viewer, reports (gitignored)
README.md, ROADMAP.md, AGENTS.md, Steamboat_project.Rproj
```

------------------------------------------------------------------------

# ETL Pipeline (Extract–Transform–Load)

The platform implements a structured ETL pipeline that converts external
datasets into a unified system.

Extraction pulls data from regulatory sources (NDEP), hydrologic
databases (NDWR), field measurements, and temperature logger files.
Transformation standardizes identifiers, parses timestamps, handles
qualifiers (e.g., detection limits), aligns spatial references through a
shared `coord_key`, and maps analytes into a consistent internal schema.
Loading inserts data into relational tables with strict uniqueness
rules, ensuring idempotent ingest and full provenance tracking via the
`Ingest_Run_Log`.

A critical design decision is that **samples are uniquely identified by
`external_sample_id`**, preserving the integrity of laboratory and
isotope linkages across all datasets.

## The system implements a structured ETL workflow:

### Extract

- NDEP regulatory datasets  
- NDWR wells + water levels  
- field sampling data  
- temperature logger files  
- (future) isotope datasets

------------------------------------------------------------------------

### Transform

- normalization of identifiers (samples, events, stations)
- unit standardization
- parsing of timestamps and qualifiers
- spatial key alignment (`coord_key`)
- analyte mapping (NDEP → internal schema)

------------------------------------------------------------------------

### Load

- insertion into relational SQLite database
- idempotent ingest (no duplicates)
- full provenance tracking via `Ingest_Run_Log`

------------------------------------------------------------------------

# Raw Data Inputs and User Interaction

All external data enter the system through structured files located in:

data/raw/

- Each data source has its own expected format and ingestion pathway.

Data Types The system currently supports:

*NDEP regulatory exports* CSV files (NormalizedData, StationData)
contain chemistry, station metadata, sampling identifiers

*NDWR well and water level data* Excel files (site metadata + water
levels) define well construction and time-series hydrologic data

*Field sampling data* user-generated templates (Excel/CSV) define
samples, field parameters, and metadata

*Temperature logger files* CSV exports from sensors continuous
time-series data

*Laboratory data* (future expansion) structured analyte tables linked
via external_sample_id

*Flux measurements* (planned) discharge / flow measurements from springs
and streams

*USGS historic chemistry* (added 2026-09-05) WQP long-format exports;
stored alongside live USGS discharge in the same `USGS_Timeseries`
table, keyed by parameter code, so both are directly comparable

*NOAA weather* (added 2026-09-05) precipitation/temperature exports;
multiple source formats supported via format auto-detection, not
filename convention

*Field photos* (added 2026-09-05) EXIF GPS extraction via `exiftool`,
paired with a human-confirmed filename-to-site mapping before any
`Locations` row is created or compared

*NDEP Public Records Request documents* (added 2026-09-05, pilot)
PDF lab reports, parsed and staged for review -- distinct from the
open-data NDEP Water Quality Portal source above. Staged rows are
promoted into core chemistry tables only after a human confirms a
location for that station in
`data/raw/ndep/PRR/staged_ndep_location_map.csv`, via the separate
manual step `scripts/ingest/promote_staged_ndep.R` -- as of this
writing, 4 of 13 staged stations (Boyd Dom, Jeppson Dom, Rogers Well,
Soccer Field) have been promoted this way, matched by exact name
against NBMG's statewide "Geothermal_Wells" ArcGIS Open Data layer
rather than guessed or digitized-from-topo-map coordinates

## How Users Interact with Raw Data

Users do not manually insert data into the database. Instead, they:

Place files into the appropriate data/raw/ subdirectory Ensure column
formats match documented expectations Run run_pipeline.R with relevant
ingest flags enabled

### Key Design Principle

Raw data are:

- never modified after ingestion
- archived before processing
- transformed only through scripts

This ensures complete reproducibility and provenance tracking.

# Database and Data Model

The SQLite database is the single source of truth and contains
normalized tables for locations, wells, sampling events, samples,
measurements, and observations. Relationships are enforced through
foreign keys, and uniqueness constraints ensure data integrity without
artificial deduplication.

Hydrologic data are represented through wells and water level
observations, while geochemistry and field measurements link directly to
samples. Temperature data are managed as time-series associated with
deployed loggers. Each dataset connects spatially through the Locations
table and temporally through timestamps or sampling events.

------------------------------------------------------------------------

# Analysis Views

All analysis views are rebuilt on every pipeline run to ensure they
remain consistent with the evolving schema. These views define the
contract between raw data and analysis, and all downstream computation
depends on them.

Hydrologic views compute hydraulic head from depth-to-water measurements
and provide cleaned datasets for interpretation, including time-filtered
and quality-filtered subsets. Spatial views expose geometry and
consistent coordinates for GIS export, while maintaining alignment
through the shared `coord_key`.

Because views are deterministic and recreated each run, they eliminate
the risk of stale or inconsistent derived data.

------------------------------------------------------------------------

# Hydraulic Gradient System

Hydraulic gradients are computed as a derived dataset using spatial
pairing of wells with synchronized measurements. Coordinates are
projected to a metric system, distances are calculated, and head
differences are normalized to produce gradients. Direction and magnitude
are derived for each pair, enabling vector-based representations of
groundwater flow.

The resulting dataset is stored as a table and exported as spatial
vectors, allowing direct visualization in GIS and supporting
interpretation of flow paths, hydraulic structure, and potential upflow
zones.

------------------------------------------------------------------------

# Script Architecture and Pipeline Execution

Script Architecture and How Components Interact The system is
intentionally modular, but all components are coordinated through the
pipeline orchestrator.

Orchestrator `run_pipeline.R`

This script is the entry point and coordinates all stages:

- sets runtime configuration (mode + ingest flags)
- loads schema and helper functions
- runs ingestion scripts conditionally
- triggers analysis, QC, and export stages

It ensures reproducible execution and enforces the correct order of
operations.

------------------------------------------------------------------------

Ingestion Scripts (scripts/ingest/)

Each ingestion script corresponds to a specific data source:

- ingest_ndep.R → regulatory chemistry
- ingest_ndwr.R → wells + water levels
- ingest_field.R → field sampling
- ingest_temperature_loggers.R → sensor time-series

Each script performs:

- parsing of raw files
- normalization of identifiers
- validation of relationships
- insertion into database

Helper scripts support these processes by handling:

- datetime parsing
- spatial alignment (coord_key)
- sample reconstruction and lookup

------------------------------------------------------------------------

Analysis Scripts (scripts/analysis/) These scripts generate derived
datasets from core tables:

- create_analysis_views.R → defines reusable views
- calc_gradients.R → computes hydraulic gradients

Analysis always operates on views, not raw tables, ensuring consistency.

------------------------------------------------------------------------

QC Scripts (scripts/qc/) QC scripts evaluate data integrity across all
systems:

- completeness checks
- range validation
- structural consistency

Outputs include:

- QC summary table
- CSV reports for inspection

------------------------------------------------------------------------

Export Scripts

- create_gis_views.R → prepares spatial views
- export_geopackage.R → writes GIS-ready layers

These scripts convert relational data into formats usable in ArcGIS or
QGIS.

------------------------------------------------------------------------

Key Architectural Principle Each script performs one responsibility
only, but all are orchestrated into a unified pipeline.

All scripts are designed to be both **independently executable for
debugging** and fully integrated within the pipeline.

## Documentation by Folder

Detailed documentation is provided at the folder level to keep this
project-level README concise.

- `database/schema/README.md`  
  Describes the relational schema, table definitions, and design
  rationale.

- `scripts/ingest/README.md`  
  Documents each ingestion pipeline, expected inputs, idempotent
  behavior, and common failure modes.

- `data/raw/README.md`  
  Describes required input formats, column conventions, and validation
  rules for user-edited files.

- `docs/README.md`  
  Contains workflow diagrams, methodology notes, and manuscript drafts.

- `docs/notes/`
  Dated working notes (viewer audit, resort discharge budget, proposal overview crosswalk).

Users are encouraged to start here, then follow links into
subdirectories for implementation details.

## User Data Ingestion

Users interact with the pipeline primarily through two configuration
blocks defined at the top of `run_pipeline.R`

MODE \<- “DEMO” \# DEMO \| OPERATIONAL

### DEMO Mode (Teaching & Reproducibility)

- Database is rebuilt from scratch
- Regulatory (NDEP) data are ingested automatically
- Deterministic output suitable for instruction and documentation

### OPERATIONAL Mode (Research Use)

- Database persists across sessions

- Schema is created once

- Ingest pipelines are run explicitly

- Protects real field and laboratory data from accidental rebuild

- Activated in `run_pipeline.R` by setting:

  MODE \<- “OPERATIONAL”

### Selective Ingestion

RUN_INGEST \<- list( ndep = TRUE, field = TRUE, logger = TRUE, ndwr =
TRUE, lab = FALSE, flux = FALSE )

Each flag enables or disables a specific ingestion module. This allows
the user to:

run only specific datasets (e.g., just NDWR updates) avoid unnecessary
recomputation debug ingestion pipelines independently integrate new data
sources incrementally

------------------------------------------------------------------------

### Interactive Entry Point

When `run_pipeline.R` is sourced interactively (e.g. in RStudio) with
`MODE`/`RUN_INGEST`/`BUILD_WEBSITE` not already set, it prompts with
`utils::menu()` for the target database, ingestion profile, and whether
to rebuild the website, then proceeds unattended. Non-interactive runs
(`Rscript`, CI) default safely to `MODE = "DEMO"` with all working
sources enabled. Setting any of those three variables before sourcing
the script (as a plain assignment) bypasses the prompts -- this is how
scripted/automated runs should invoke it.

### Manual Confirmation / Promotion Steps

A recurring pattern in this project: automated ingestion **stages**
ambiguous data rather than guessing an identity, and a separate,
human-driven `register_*`/`promote_*` step (each backed by a small,
version-controlled mapping CSV) confirms it before it reaches a core
table. Examples: `promote_staged_ndep.R` (NDEP PRR station name ->
location), `register_monitor_well_locations.R` /
`register_well_coordinates.R` / `register_well_network.R` (well
identity/coordinate/role confirmation), `promote_well_log_documents.R`
(well-log -> named well). These are wired into `run_pipeline.R` as
their own flagged stages precisely so a completed round of manual
confirmation work is never silently lost on a future database rebuild
-- but the mapping CSVs themselves are only ever as complete as a human
has made them; an empty or partial mapping file means "nothing
confirmed yet," not "nothing to confirm."

### Version-Controlling New Raw-Data Files

`data/raw/` is gitignored by default (it can get large and often holds
sensitive/unpublished data), but the small, hand-maintained CSVs that
encode real provenance decisions (the mapping/deployment/coordinate
files referenced throughout this README) are exactly the kind of file
that *should* be tracked. Because git will not evaluate a
per-file `!`-negation inside an already-ignored directory, adding one
of these requires `git add -f <path>` explicitly -- a plain `git add`
or a `!data/raw/whatever.csv` gitignore rule will not pick it up.

# Database Structure

## Core Tables

- Locations  
- Wells  
- Water_Level_Observations  
- Sampling_Events  
- Samples  
- Field_Measurements  
- Lab_Analyses  
- Temperature_Observations  
- Temperature_Loggers  
- Data_Sources  
- Ingest_Run_Log

------------------------------------------------------------------------

## Analysis Layer (Views)

Analysis views are **rebuilt every pipeline run** and act as the
contract between raw data and analysis.

## Hydrologic Views

- `vw_hydraulic_head`
- `vw_hydraulic_head_clean`
- `vw_water_level_latest`
- `vw_water_level_daily_best`

------------------------------------------------------------------------

### Capabilities

- hydraulic head calculation  
- clean time-series extraction  
- well comparison across time

------------------------------------------------------------------------

## Spatial Views (GIS)

- `vw_wells_gis`
- `vw_locations_gis`
- `vw_temperature_timeseries`

These provide:

- consistent geometry (`geom_wkt`)
- spatial-key alignment (`coord_key`)
- GIS-ready attributes

------------------------------------------------------------------------

# Quality Control System

Quality control is implemented as a non-destructive validation layer
that inspects all data domains, including field measurements, laboratory
analyses, logger data, and hydrologic observations. QC checks identify
missing parameters, invalid values, structural inconsistencies, and
anomalies in time-series behavior.

Results are summarized in a database table and written to CSV reports
for inspection. QC does not alter the data; instead, it provides
transparency and ensures that downstream analyses are based on known
data quality.

## QA / QC Framework

QC checks include:

- missing field parameters  
- major ion completeness  
- logger anomalies  
- out-of-range temperatures  
- orphaned samples

------------------------------------------------------------------------

## Outputs

- QC_Summary table  
- CSV reports (`qc_reports/`)

------------------------------------------------------------------------

## Design Principle

QC does not modify data — it flags issues for interpretation.

------------------------------------------------------------------------

# GIS Export and Spatial Integration

The system produces a consolidated GeoPackage containing spatial layers
derived from analysis views. Each layer includes geometry, attributes,
and spatial keys, allowing seamless integration into GIS platforms.
These outputs support mapping, spatial analysis, and visualization of
hydrologic and geochemical relationships.

Gradients, temperature data, wells, and sampling locations can all be
explored spatially, enabling interpretation of the hydrothermal system
in a geographic context.

**Known issue (2026-09-25, flagged for later correction, not yet
fixed):** visually comparing the GeoPackage's well points against
satellite imagery shows some wells' coordinates are not exactly on
their real surface location -- expected, since most come from
NBMG/NDWR/ArcGIS-digitization matching rather than a survey-grade
fix (each layer's `coordinate_uncertainty_m` column already records
this). `data/derived/well_coordinate_review.csv` is a scaffold for
logging specific, confirmed mismatches as they're found (well_id,
current vs. suggested coordinate, who reviewed it, when) so real
corrections aren't lost between sessions -- fill it in by hand as you
spot real discrepancies; nothing currently populates it automatically
(pixel-level satellite matching is out of scope for this pipeline).

------------------------------------------------------------------------

------------------------------------------------------------------------

------------------------------------------------------------------------

# Future Development

The next stages focus on expanding analytical capability rather than
infrastructure.

Isotope data (δ18O, δD) will be integrated as a parallel measurement
system linked to samples, enabling mixing analysis and identification of
recharge sources. PHREEQC integration will convert chemical observations
into thermodynamic models, producing speciation and saturation indices.
Flux measurements will allow estimation of hydrothermal discharge and
heat flow, completing the system’s ability to quantify mass and energy
transport.

Ultimately, these components will feed into a higher-level analysis
layer focused on detecting hydrothermal upflow zones through the
integration of gradients, temperature anomalies, and geochemical
signatures.

------------------------------------------------------------------------

# Why This System Matters

This project demonstrates how environmental data can be transformed into
a reproducible scientific system through careful architecture. It
enforces provenance, preserves raw observations, separates
transformation from interpretation, and integrates multiple data domains
into a unified analytical platform.

The result is not just a database, but a **scalable hydrothermal
modeling workflow** that can be extended to other geothermal systems and
environmental datasets.

**Concretely, versus a spreadsheet-per-campaign approach:**

- Raw files are never mutated -- every ingest script reads from
  `data/raw/` and only ever *appends* new rows, so re-running an ingest
  after dropping in a new file is always safe (see "New data-drop
  locations" below for exactly where each source goes).
- Every source's provenance is queryable, not just remembered -- the
  `Data_Sources` table and `source_id` foreign keys mean any row in the
  database can be traced back to *which* source produced it (e.g. NDEP
  open-data portal vs. a Public Records Request PDF are two distinct,
  always-distinguishable sources, even though both ultimately populate
  chemistry tables).
- Every GIS/report output is regenerable from the database, not
  hand-maintained -- `output/geopackage/hydro_data.gpkg` and the
  pipeline report are produced fresh from current data every run, so
  they can never silently drift out of sync with what's actually in
  the database.
- Ingest is incremental and idempotent by design (deduplication keyed
  on natural identifiers -- `(logger_id, timestamp)`,
  `(station_id, date, parameter)`, file content hashes, etc.) --
  running the same ingest twice, or with old files still present,
  never double-counts or corrupts existing data.

## New data-drop locations

As of 2026-09-05, the raw-data folders below also accept these newer
source types (each with its own idempotent ingest script, wired into
`run_pipeline.R`'s `RUN_INGEST` flags):

| Source | Drop location | Ingest script |
|---|---|---|
| USGS historic grab-sample chemistry (WQP export) | `data/raw/usgs/fullphyschem_station_download/*.csv` | `ingest_usgs_historic_chemistry.R` |
| NOAA weather (precipitation/temperature) -- any of the formats seen so far | `data/raw/noaa/*.csv` | `ingest_noaa_weather.R` |
| Field photos (for EXIF GPS location extraction) | `data/raw/images/image_drop/*` (+ a human-maintained `data/raw/images/image_location_map.csv`) | `ingest_image_locations.R` |
| NDEP Public Records Request documents | `data/raw/ndep/PRR/PPR_<date>/*.pdf` (new request = new dated sibling folder, never overwrite) | `ingest_ndep_prr.R` (pilot; stages to `Staging_NDEP_WQ` for review, does not write directly to core tables) |
| Conductivity/EC loggers (HOBO/Onset) | `data/raw/conductivity/` (+ `conductivity_logger_deployments.csv`) | `ingest_conductivity.R` |
| NDWR "Well Driller's Report" PDFs (any future batch) | any directory of these PDFs, e.g. `data/raw/ndwr/Ormat_well_logs/` -- see that folder's own `README.md` for the download/naming workflow | `ingest_well_logs.R` (OCR + NDWR log-number cross-reference + BLM PLSS lookup; see "Well & Facility Flow Network" below) |
| Human-curated well/port network assignments (from a flow diagram like Dhakal et al. 2025 Fig. 5) | `data/raw/wells/dhakal_well_network.csv`, `well_aliases.csv` | `register_well_network.R` |
| Well coordinates from an external source (NBMG, ArcGIS digitization, etc.) | `data/raw/wells/*_coordinates*.csv` | `register_well_coordinates.R` |
| ArcGIS-digitized point/polygon layers (satellite-overlay wells, facility footprints) | `data/raw/arcgis/*.shp` | `register_facility_areas.R` |
| Field photos **and now videos** (mp4/mov/m4v) for EXIF GPS extraction | `data/raw/images/image_drop/*` (+ `image_location_map.csv`) | `ingest_image_locations.R` (as of 2026-09-06; most videos checked so far carry no embedded GPS at all, so they still need a manual coordinate/station code in the mapping file, same as any un-geotagged photo) |
| Literature PDFs for citation (never re-hosted, never committed) | `docs/literature/*` (gitignored) | none -- read manually for citation details, see `website/references.Rmd` |
| NDOM (Nevada Division of Minerals) well-permit records (permit #, API #, BLM lease #, well type, status, spud/completion dates, total depth, elevation, UTM coordinates) | `data/raw/ndom/Ormat Steamboat Wells.xlsx` | `ingest_ndom_wells.R` (cross-validates existing coordinates -- see "NDOM Well-Permit Cross-Validation" below) |
| NDWR spring/stream flow (daily discharge, cfs) | any directory with a `SiteData`/`SpringAndStreamFlow`-shaped two-sheet xlsx pair, e.g. `data/raw/ndwr/TM_Spring_Stream_Flowdata_*_files/` | `ingest_ndwr_stream_flow.R` |
| Fissure/fumarole free-gas chemistry (dry-gas composition, carbon isotopes, noble-gas ratios) | `data/raw/gas(new)/fischer_gas_2026_clean.csv` (hand-transcribed from the real multi-block source spreadsheet) | `ingest_fischer_gas_data.R` (also runs the air correction, D'Amore-Panichi geothermometry, and historical comparison -- see `scripts/analysis/gas_air_correction.R`/`gas_historical_comparison.R`) |
| Reviewed well coordinate corrections (old coordinate guard, source, uncertainty, reason) | `data/raw/wells/well_coordinate_corrections.csv` (git-ignored; `git add -f`) | `apply_well_coordinate_corrections.R` |
| Extra Plate 3 georeference control points | `data/raw/arcgis/white_plate3/plate3_added_control_points.csv` | `scripts/analysis/plate3_georef_refine.R` |
| USGS NHD creek and ditch lines (re-downloadable cache) | `data/raw/hydro/nhd_steamboat_flowlines.gpkg` | `build_3d_viewer.R` via `fetch_nhd_flowlines()` |

**Note on `data/raw/ndwr/` layout:** the NDWR SiteData/WaterLevelData xlsx
files live *inside* their corresponding `*_WellLogQuery_..._files/`
companion folders (that's simply where the NDWR "Web Page, Filtered"
export puts them) -- `run_pipeline.R`'s `ingest_ndwr()` calls point there
directly, not at `data/raw/ndwr/` itself. If these files move again,
update the two paths in the `RUN_INGEST$ndwr` step.

## NDOM Well-Permit Cross-Validation

NDOM (Nevada Division of Minerals) publishes the official state permit
record for every geothermal well -- a genuinely independent source from
the NBMG/ArcGIS-digitized coordinates this project relied on previously.
`ingest_ndom_wells.R` converts each record's UTM coordinate (NAD83 UTM
Zone 11N) to lat/lon and, per well, either fills a gap (coordinate,
elevation, total depth, well role, or the new identifier columns --
`ndom_permit`, `api_number`, `blm_lease_number`, `well_status`,
`spud_date`, `completion_date`, `field_name`, `land_type` -- whichever of
these `Wells` currently has as `NULL`) or, if a coordinate already exists
and disagrees with NDOM's by more than 100 m, logs the discrepancy to
`data/derived/ndom_coordinate_discrepancies.csv` instead of silently
overwriting it. The full raw record is staged verbatim in
`NDOM_Well_Records` regardless of match outcome. Two names are
deliberately NOT auto-merged with a similarly-named existing well without
a human decision: `14-33` vs. `14A-33` (two distinct real NDOM permits,
independently confirmed as separate wells by Dhakal et al. 2025's own
Table 1) and the two bare `"1"`/`"3"` thermal-gradient holes (renamed
`TG-1`/`TG-3` before registration, since a literal well_name of `"1"` is
too generic to be safe going forward).

This ingestion also surfaced a real, pre-existing unit bug: `elevation_m`
on both `Wells` and `Locations` had been storing raw feet (from
`ingest_ndwr.R`) despite its name -- fixed at the source (`ingest_ndwr.R`
now converts feet to meters on insert) plus a one-time retroactive
migration (`database/schema/09_ndom_wells_schema.R`) for any
already-populated rows.

## NDWR Spring/Stream Flow

`ingest_ndwr_stream_flow.R` loads daily manual discharge readings (cfs)
from NDWR's spring/stream flow exports -- first supplied 2026-09-12 as 4
gauged sites on Whites Creek (Truckee Meadows basin, going back to 2017).
Each site is registered as an ordinary `Locations` row
(`site_type = 'creek'`) so it slots into the same GIS/website map
machinery as every other location, with the time series itself in the
new `Stream_Flow_Observations` table. Matching is keyed on
`external_station_code`, not `coord_key` -- two of the four real sites
in this dataset share an identical rounded lat/lon (e.g. a diversion
structure and its "above"/"below" companion points), so coordinates
alone are not a safe identity key here.

## Data Availability Reporting

`scripts/analysis/data_availability.R` answers "what data do we have, and
for what time period?" across every major dated table in one place --
previously only approximated indirectly (an ingest-log growth curve and a
temperature-observation histogram on the website). It handles each
table's own date-storage quirk (Excel serial numbers, Unix epoch
seconds, ISO strings, and -- as discovered while building this --
`Sampling_Events.date` mixing *both* Excel-serial and Unix-epoch-day
conventions within the same column for different rows; see the
Troubleshooting section below) and produces:

- `data/derived/data_availability/data_availability.csv` -- one row per
  source with `start_date`/`end_date`/`n_records`.
- `output/figures/data_availability_timeline.png` -- a horizontal
  bar/Gantt-style chart, one bar per source spanning its earliest to
  latest dated record, colored by data type (continuous logger vs.
  discrete/event vs. external time series).

![Data availability by source](output/figures/data_availability_timeline.png)

Runs automatically, unconditionally, in the pipeline's export stage
(`build_data_availability_outputs(con)` in `run_pipeline.R`) -- it's
read-only reporting, not gated by any `RUN_INGEST` flag.

# 3D Viewer

`scripts/analysis/build_3d_viewer.R` writes `output/viewer/steamboat_3d_viewer.html`, a self-contained plotly page (about 59 MB) with a side panel that switches layers on and off: terrain, faults and projected fault planes, fissures, White (1964) traverses with resistivity curtains and geophysical points, White geologic maps and sections, creek and ditch lines, a schematic water table, database wells and sites, the July and October 2025 drone thermal grids, and the proposed ERT lines. Inputs are the DEM mosaic and GeoPackages in `data/derived/arcgis_export_26911/` (git-ignored, regenerated), the database and `data/derived/thermal_areas/`. Run `source('scripts/analysis/build_3d_viewer.R'); build_3d_viewer()`. Limits: curtains are two nominal depth blocks, not inversions; the water table is a visualization aid; thermal layers are skin temperature. `scripts/analysis/proposal_viewer_figure.R` captures the scene used in the thesis proposal (needs Microsoft Edge and the `chromote` package).

# Well Coordinate Corrections and Precedence

`data/raw/wells/well_coordinate_corrections.csv` is applied by `apply_well_coordinate_corrections.R` after every NDOM and NBMG ingest. A row applies only while the stored coordinate still equals its recorded old coordinate (1 m), so a later manual fix is never overwritten, and a rebuild puts the correction back. The old coordinate and the reason stay in `Wells.notes`. Where sources disagree, the order of preference is: field GPS or a DEM-corroborated position; NDOM permit coordinates (about 30 m); plate- or sheet-based historic positions (about 50 to 75 m); NDWR PLSS cross-references (about 800 m); NBMG compilation coordinates (stated 75 m, some kilometres off). A lower-ranked source wins only with a stated reason in the `reason` column.

# NDOM Permit Elevation Screen

Permit elevations from NDOM are compared with the 1 m DEM at the well position (`data/derived/ndom_permit_elevation_vs_dem.csv`); implausible values are not used and are listed in `ndom_permit_elevation_screen.csv`, so DEM-derived elevations are not replaced by bad permit values. `viewer_audit_well_elevation_vs_dem.csv` is the same comparison for every well drawn in the viewer.

# Plate 3 Georeference Refinement

`scripts/analysis/plate3_georef_refine.R` keeps the ArcGIS affine georeference of White (1968) Plate 3 and adds a local radial-basis shift that honors extra control points (`data/raw/arcgis/white_plate3/plate3_added_control_points.csv`); validation points are only checked. The result is an axis-aligned UTM raster for the viewer (`data/derived/white_plate3/`).

# Clean Rebuild Order and What It Caught

A clean DEMO rebuild (delete the DEMO file first; the reset now stops if the file cannot be removed) exposes order dependence that a grown operational database hides. Found so far: NDOM must load before NBMG (fill-only ingestion never replaces coarse NBMG coordinates with precise permit ones); the White/Geyser feature ingest needs a second pass after Skalbeck, Collar and the well logs create GS-1 and Herz 1/2; and several ingest steps assumed rows that a fresh database does not yet have. After changing any ingest, compare a clean DEMO against operational.

------------------------------------------------------------------------

# Well & Facility Flow Network

## Status: 🟡 Partially implemented (production→port routing real; injection-side and several well identities still open)

Represents Ormat's production well → commingling port (Galena 1/2/3,
SB2/3, SBHR) → injection well routing, transcribed from Dhakal et al.
(2025)'s Figure 5 flow diagram, plus the raw NDWR well-log PDFs that
back up individual well construction records.

**Schema:** `Wells.well_role` (production/injection/monitor/domestic/
unknown), `Well_Aliases` (a well may have several names -- diagram
labels, UIC permit IDs, historical GS-numbers), `Sampling_Ports`,
`Production_Port_Links`/`Port_Injection_Links` (both carry
`valid_from`/`valid_to`, since routing is an operational choice that can
change), and `Facility_Areas` (polygon footprints digitized from
satellite imagery). Two views, `vw_production_to_port` and
`vw_port_to_injection`, expose each leg independently so real partial
data renders without waiting on the harder-to-source leg.

**Well-log ingestion:** `ingest_well_logs.R` OCRs (via `tesseract`,
falling back through a labeled field → unlabeled scan → UTM-conversion
chain) and/or NDWR-log-number-cross-references NDWR "Well Driller's
Report" PDFs into a `Well_Log_Documents` staging table -- never assigned
a `well_id` without a human-confirmed match in
`data/raw/ndwr/well_log_document_map.csv`, following this project's
standing rule against guessing well identity from proximity or owner
name alone. Logs with real coordinates/construction data but no
confirmed identity are still registered as their own provisional `Wells`
rows (named `"Unidentified Well (NDWR Log <log_number>)"`,
`well_role = 'unknown'`) via `register_provisional_well_logs()`, so the
real data is visible/mappable rather than stranded in staging.

**Known gaps** (see `AGENTS.md` for full per-well provenance): several
Dhakal-diagram well identities (`PW-1/2/3`, `13-5R`, `21B-5R`, `83B-6R`,
`23-33RD`) still lack a coordinate; well `2-1`'s role is unconfirmed;
and matching individual well logs to named wells has so far only
produced leads, not confirmed identities (a lat/lon-only match can be
misleadingly close -- e.g. one log initially looked like an 18 m match
to a known production well, but its completion date was 8 years off).

**NDOM well-permit data** (see "NDOM Well-Permit Cross-Validation" above)
closed several of these gaps directly -- 30 wells got a coordinate for
the first time, 24 previously-unrecorded wells (mostly 1980s-90s
observation/production wells) were added as provisional `Wells` rows,
and `14-33` was added to the network CSV (Middle Steamboat / Galena 3,
matching sibling `14A-33`) once Dhakal et al. (2025)'s Table 1 confirmed
them as two distinct, separately-classified wells.

**Adding new NDWR well-log PDFs:** drop new "Well Driller's Report"
scans into `data/raw/ndwr/Ormat_well_logs/` (or a sibling folder) and
re-run the pipeline -- `ingest_well_logs.R` picks up any new file
automatically, idempotent on file content, so re-running after adding
more logs never redoes work already done. Full instructions (where to
download logs from NDWR's public tools, the filename convention the
pipeline expects, and what gets extracted/tracked) live in
`data/raw/ndwr/Ormat_well_logs/README.md`. As of 2026-09-12, a fourth
lat/lon fallback (a BLM Public Land Survey System lookup from
Section/Township/Range) and structured `work_type`/`proposed_use`/
diameter extraction were added, plus a `Well_Work_Events` table so a
well's status history (new -> deepened -> abandoned) is tracked over
time rather than overwritten -- see `AGENTS.md` session 24 for the
full change list.



# Hydraulic Gradient System

## Status: ✅ Implemented

Hydraulic gradients are computed between wells using:

- spatial pairing (projected coordinates)
- time-matched observations
- distance-based filtering

------------------------------------------------------------------------

## Outputs

- `Hydraulic_Gradients` table
- vector geometries (flow direction)
- GIS export layer

------------------------------------------------------------------------

## Scientific Use

- groundwater flow direction mapping  
- identification of hydraulic highs/lows  
- detection of hydrothermal upflow zones


## Known limitation (as of 2026-09-05)

The current implementation only connects **pairs of wells sampled at
the same timestamp** with a straight line and `Δhead / distance` -- it
does not do any spatial interpolation. With 3+ wells this produces a
tangle of pairwise vectors anchored to whichever wells happened to be
sampled together, not to a spatially consistent surface -- which is
why past ArcGIS exports of this layer alone were hard to interpret as
a coherent flow field. Treat this layer as a quick per-pair sanity
check, not a substitute for a potentiometric surface (below).

Separately, a schema-drift bug (`Locations.coord_key` missing from
some already-created operational databases even though it's in the
schema definition) was silently breaking several *other* GIS layers
(`locations`, `vw_temperature_timeseries`, `vw_major_ions`,
`vw_isotopes_gis`) -- `export_geopackage.R`'s per-layer `tryCatch`
meant this failed quietly rather than crashing the export, so those
layers may have been silently missing from earlier GeoPackage exports
too. This has been fixed with an additive migration in
`01_define_schema.R` (backfills `coord_key` from lat/lon on any
database missing it); re-export the GeoPackage to pick up the
previously-missing layers.

## Planned: potentiometric surfaces

A real potentiometric surface needs spatial interpolation over a grid,
not pairwise lines. Planned design (not yet implemented):

- **Inputs:** well hydraulic head time series (`vw_hydraulic_head_clean`,
  already available), a boundary condition from creek elevation
  (not yet in the database -- needs a DEM extract or surveyed points),
  and ideally a DEM for context/masking (also not yet present).
- **Method:** grid-based interpolation (IDW via `gstat`, or a
  thin-plate spline) over a regular point grid, computed per sampling
  timestamp rather than one static surface, since head *change* over
  time is part of the scientific question.
- **Storage:** a new `Potentiometric_Surface_Grid` table (x, y,
  timestamp, interpolated_head, method, uncertainty) rather than a
  raster file, so it stays queryable/versioned like everything else in
  this database; exported to the GeoPackage as an additional layer
  alongside (not replacing) `hydraulic_gradients`.
- **Contaminant-transport link:** once a head surface exists, the same
  interpolation machinery can produce a chloride surface to support
  qualitative transport-direction mapping -- a distinct follow-up step,
  not attempted alongside the head surface itself.

------------------------------------------------------------------------

## Leapfrog 3D geologic model export

Raised 2026-09-12 as a proposed direction; **built and actively
used as of 2026-09-26** (this section previously said "not yet
built" -- refreshed to match the real, current state). Motivation:
this project's well/chemistry data currently only ever gets exported as
2D GIS layers (the GeoPackage); a 3D geologic model (implicit modeling
in Leapfrog, informed by well collars/lithology and, eventually, fault
and alteration surfaces) is a plausible next step toward defining
fault-bounded flow compartments -- useful both as more defensible
PHREEQC mixing end-members (group wells by compartment, not just by
name) and as the layer/zone geometry a future MODFLOW model would need.

**Design: a new, separate, optional export stage, not a replacement for
the GeoPackage.** Mirrors `export_geopackage.R`'s pattern exactly --
its own script (`scripts/leapfrog/export_leapfrog.R`, with
`export_leapfrog_wells()`, `export_leapfrog_geophysical_horizons()`,
and, added 2026-09-26, `export_leapfrog_geophysical_lithology()`),
its own `RUN_ANALYSIS$leapfrog_export` flag (default `FALSE`, opt-in,
same posture as `RUN_ANALYSIS$phreeqc`), and its own output directory
(`output/leapfrog/`) -- so it can be toggled on/off independently and
never blocks or slows down a normal pipeline run.

**Data feasibility, checked directly against the database (updated
2026-09-26):**

| Leapfrog input | Status |
|---|---|
| Collar table (X/Y/Z + depth) | **113 of ~250 wells fully ready** (lat/lon + elevation_m + total_depth all populated); another ~136 have partial data -- exportable as a separate "incomplete" layer, not silently dropped |
| Survey/deviation table | One well (`83C-6ST1`) has a real, literature-sourced deviation survey (Akerley et al. 2021); every other hole is exported as a straight vertical trace (no real deviation data exists for it), stated explicitly, not silently assumed |
| Lithology/interval table | **Substantially improved 2026-09-26.** `Well_Lithology` now carries a `formation_unit` column (controlled Qal/Tv/AltKgdpKm/Kgd vocabulary, matching Skalbeck 2001's own model units) alongside the original free-text `description` -- real intervals now exist for 83C-6ST1 (literature), the candidate 23-5 log, and 10 wells resolved from Skalbeck (2001) Table 3's own real per-well depth-to-formation data (58 real intervals). A NEW, separate `geophysical_lithology_intervals.csv` treats each of Skalbeck (2001) Table A-2's 241 real grid points as its own "mini well log" (689 real intervals across all 241 points) -- see "Key Literature Sources" above and `notebooks/07_historical_context_sorey1992.qmd`'s Skalbeck section for the full detail. 83 wells also have `top_perforation`/`bottom_perforation` (casing/screen interval), exported separately as `completion_interval.csv` -- explicitly not lithology |
| Fault surfaces | **Still none exist in this project.** The only Dhakal-sourced spatial data on disk (`data/raw/arcgis/dhakal .shp/`) is well points and power-plant polygons, not fault traces. Candidate sources (Dhakal et al. 2025 Figure 1, Collar & Huntley 1990 Figure 1, possibly White et al. 1964 PP 458-B Plate 1) are raster figures in PDFs, not georeferenced layers -- needs manual digitizing (in ArcGIS, using this project's own well coordinates as control points). `ingest_fault_traces.R` and the `Fault_Traces`/`Alteration_Zones` schema already exist and are wired into `run_pipeline.R` (currently a safe no-op with zero real rows) -- ready the moment a digitized shapefile is dropped in |
| Alteration surfaces | **No source identified yet.** Nothing in this project's schema or any ingested source; White et al. (1964, PP 458-B) is an unchecked candidate |
| Horizon points (formation-top elevations) | **Real, 4 of 4 formation contacts** (top of Qal is implicit at ground surface; base-of-Qal/base-of-Tv/top-of-AltKgdpKm/depth-to-bedrock-Kgd are all exported, the 4th -- top-of-AltKgdpKm -- added 2026-09-26, closing a real gap where only 3 of the 4 real Skalbeck (2001) Table A-2 contacts were being exported) -- `geophysical_horizons.csv`, 964 rows, all 241 points with a real USGS-3DEP surface elevation so true Z (not just depth-below-surface) is populated throughout |
| Gridded layer surfaces | **New 2026-09-26.** `export_leapfrog_geophysical_grid_surfaces()` interpolates the 241 real Table A-2 points onto a regular 100 m grid (matching Dhakal et al. 2025's own model cell size) via IDW (`gstat::idw()`), producing three real layered surfaces (base of Qal, base of Tv, top of fresh Kgd) -- `geophysical_grid_surfaces.csv`, 63,840 grid cells. This is a real geostatistical interpolation, not a made-up grid; no variogram has been fitted for these specific surfaces yet, so it is IDW, not kriging. See `notebooks/07_historical_context_sorey1992.qmd` for a raster-map view and a quasi-3D `plotly` scatter of the same layers |

**Proposed "ArcGIS out, ArcGIS back in" workflow** (this is the "future
ArcGIS files fed back in for reformat" loop): this project already
exports wells/locations/facility areas to the GeoPackage today, which
is enough to serve as control-point context for manual digitizing. The
proposed loop is:

1. Export wells/locations (already possible today via the GeoPackage)
   for the user to load into ArcGIS as digitizing control points.
2. Digitize faults (and, once a source exists, alteration boundaries)
   in ArcGIS as a shapefile/GeoJSON, referenced to those same well
   coordinates.
3. **New ingestion step (not yet built):** a small `ingest_fault_traces.R`
   (mirroring `register_facility_areas.R`'s `sf::st_read()` + reproject-
   to-EPSG:4326 pattern) reads that shapefile back into a new
   `Fault_Traces` table (fault_id, name, geom_wkt LINESTRING/MULTILINESTRING,
   source, notes) -- and, later, an `Alteration_Zones` table (polygon)
   the same way `Facility_Areas` already works for power-plant polygons.
4. `export_leapfrog.R` reformats whatever is in `Fault_Traces`/
   `Alteration_Zones` into Leapfrog's expected polyline/GM-surface input
   alongside the well collar/lithology tables -- the same underlying
   data, reformatted for a different consumer, not a second copy
   maintained by hand.

**Open decisions, not resolved yet (raised 2026-09-12, deferred to the
user before building):**
- Coordinate system for the Leapfrog export: lat/lon (WGS84, matches
  every other export in this project) vs. a projected CRS in meters
  (UTM Zone 11N -- Leapfrog generally prefers this for real 3D distance
  math). Leaning UTM 11N but not decided.
- Who digitizes the faults and how carefully (user-led in ArcGIS with
  well-coordinate control points is the recommended path; a rough
  automated pixel-referenced attempt from the raw figure image was
  raised as a lower-confidence fallback, not recommended as the primary
  approach).
- Alteration data source: unresolved. White et al. (1964, PP 458-B) is
  an unchecked candidate; otherwise this stays out of scope until a
  source is identified.

**Proposed phasing for whoever picks this up next:**

1. Build `export_leapfrog_wells(con)` only -- collar + assumed-vertical
   survey + the completion-interval proxy table, for the 109 (+76
   partial) wells, clearly labeled as not-lithology. This has no
   external dependency and can be built and tested today.
2. Design and build the `Fault_Traces`/`Alteration_Zones` schema and
   ingestion scripts (structure only -- these can exist and be tested
   with a synthetic/empty shapefile before any real digitized data
   exists, consistent with this project's "build the capability, wait
   for real data" pattern already used for PHREEQC mixing/inverse
   modeling).
3. Once real digitized fault (and, if a source turns up, alteration)
   data exists, extend `export_leapfrog.R` to reformat it alongside the
   well tables, and resolve the CRS decision above before finalizing
   the format.
4. Much later, out of scope for now: a MODFLOW grid/zone export drawing
   on the same fault-bounded compartments, and revisiting PHREEQC
   mixing end-member grouping by compartment rather than by well name
   alone.

**Using Dhakal et al. (2025)'s own numerical model to inform zonation
(2026-09-26, scoped, not built):** Dhakal et al. (2025)'s Volsung
reservoir model (the same source as this project's `Production_Port_
Links`/`Port_Injection_Links` flow network, Section "Well & Facility
Flow Network" above) is a real, quantitatively documented 3D
permeability model, not just a flow diagram -- checked directly against
the paper's own text (`docs/literature/Dhakal.pdf`) before writing this:

- **What's quantitatively usable as-is**: the model's own grid domain
  (15 km x 15 km, 100 m x 100 m cells, 157,388 cells total, UTM Zone
  11N easting 254,000-269,000 m / northing 4,354,500-4,369,500 m,
  elevation +1750 to -1000 m RSL) gives a real, citable bounding box
  and vertical extent for any future Leapfrog/MODFLOW grid built for
  this project -- no digitizing needed, just transcribing these
  numbers. The paper also states two real, usable permeability
  anisotropy ratios (kx:kz = 10:1 reservoir-wide, 15:1 specifically for
  Lower Steamboat's faults, reflecting more horizontal-stratigraphy-
  dominated flow there) and one real absolute value (a 0.001 mD
  "very low permeable" layer imposed at 1400 m RSL as the model's own
  top boundary condition, not a measured rock property).
- **What is NOT quantitatively available**: Dhakal et al. (2025) does
  NOT publish a per-rock-type permeability table (mD) for its Upper/
  Middle/Lower Steamboat thermal-area zonation -- Figure 7 ("Reservoir
  model permeability structures") is a rendered 3D-perspective figure
  in the PDF, not a data table, the same "real information trapped in
  a raster figure" situation already flagged for the fault-trace map
  (Figure 1) above. Building a Leapfrog volume model directly from
  Figure 7's zones would need the same manual digitizing/
  georeferencing workflow, not something extractable by
  scripting/OCR.
- **Recommended use, once faults are digitized (Phase 2/3 above)**:
  rather than treating permeability/thermal-area zonation as a fourth
  parallel digitizing task, use the *fault traces themselves* (Figure
  1, Collar & Huntley 1990's Figure 1 -- both already flagged as the
  fault-digitizing candidates) as the compartment boundaries, and
  assign each resulting fault-bounded compartment a qualitative
  Upper/Middle/Lower Steamboat thermal-area label straight from
  Dhakal et al. (2025) Table 1's own well groupings (already
  transcribed into `data/raw/wells/dhakal_well_network.csv` -- see
  "Well & Facility Flow Network" above). This reuses data this
  project already has (well-to-thermal-area assignment) instead of
  re-digitizing Figure 7 from scratch, and gives PHREEQC mixing/
  inverse work a real, literature-grounded compartment scheme for
  end-member grouping (the "revisit PHREEQC end-member grouping by
  fault-bounded compartment" item in the phasing list above) --
  qualitative zone membership now, with real mD values only if/when a
  future request specifically needs the numerical model's underlying
  simulation deck (not published in the GRC paper itself).

------------------------------------------------------------------------


# Geochemistry System

## Status: ✅ Implemented (initial)

- NDEP chemistry integrated
- analytes standardized across sources
- lab + field data unified

------------------------------------------------------------------------

## Capabilities

- major ion analysis  
- charge balance (future)  
- geochemical trend analysis

------------------------------------------------------------------------

# Temperature System

## Status: ✅ Implemented

- continuous logger ingest
- time-series stored and indexed
- spatial linkage through Locations

------------------------------------------------------------------------

## Use

- thermal anomaly detection  
- temporal variability analysis  
- hydrothermal signal identification

------------------------------------------------------------------------

# PHREEQC Geochemical Modeling

## Status (2026-09-06)

Wired into `run_pipeline.R` as an opt-in analysis stage
(`RUN_ANALYSIS$phreeqc`, default `FALSE` since it calls a slow external
executable per sample) and verified against real chemistry in the
operational database. `scripts/phreeqc/utils_phreeqc.R` builds PHREEQC
SOLUTION blocks, runs the standalone PHREEQC 3 executable via
`system2()`, and parses results back into the database; the modeling
code itself is split across `08_build_phreeqc_tables.R` (derives
`PHREEQC_Solutions` from `Lab_Analyses`/`Field_Measurements`/
`Isotope_Analyses`), `09_run_phreeqc.R` (speciation, saturation
indices, temperature-sweep and activity-based geothermometry),
`10_run_phreeqc_mixing.R` (two-end-member Cl mixing fractions + PHREEQC
MIX blocks), `11_run_phreeqc_inverse.R` (PHREEQC `INVERSE_MODELING`
mixing + mineral mass-transfer), and `12_run_phreeqc_gas_phase.R`
(CO2/H2S `GAS_PHASE` degassing equilibria). `scripts/phreeqc/
run_phreeqc_analysis.R` is the single entry point for all five modes.
PHREEQC 3 must be installed separately (not bundled in this repo);
`PHREEQC_EXE`/`PHREEQC_DB` environment variables override the default
search path (`C:/Program Files/USGS/phreeqc/...`).

**Speciation/SI is producing real results today**: as of this session,
8 real samples (across fumarole/seep/spring/transect/well site types)
have complete-enough chemistry (temperature, pH, Na, Cl at minimum) to
run, using the LLNL database (auto-selected for temperatures above
100C). The remaining ~812 samples in the database are missing one or
more of those four fields and are logged with a specific reason via
`get_phreeqc_eligible()` rather than silently skipped. A real, minor
bug was found and fixed this session: `database/schema/
lab_analyte_map.R`'s `phreeqc_name` for SO4 and Si were the *species*
names ("SO4", "SiO2") rather than the PHREEQC *element* names ("S",
"Si") that SOLUTION blocks actually require -- this silently dropped
sulfate and silica from every PHREEQC run with a `WARNING: Could not
find element in database` that was easy to miss. Separately (not a
bug): none of the 8 currently-eligible samples have a lab-measured
Alkalinity value yet, so carbonate mineral saturation indices
(Calcite/Aragonite/Dolomite) come back undefined for all of them until
alkalinity titrations are added to the lab dataset.

**Mixing, inverse modeling, and gas-phase equilibria are built and
self-tested against synthetic end-members** (`demo_mixing_model()`,
`demo_inverse_model()`, `demo_gas_phase()`, or all three via
`demo_phreeqc_analysis()`) -- real chloride chemistry doesn't yet
overlap the conductivity logger record closely enough (see the
sampling-frequency workstream above) to pick confident real thermal/
meteoric end-members, so these three modes stay manual-invocation-only
(never auto-run by `run_pipeline.R`) and require the caller to name
real `sample_id`s explicitly -- they are never inferred automatically.
The inverse-modeling self-test surfaces (and documents rather than
hides) a known PHREEQC numerical edge case: a synthetic 2-end-member +
phase scenario runs to completion (exit code 0) but finds 0 feasible
models due to a ~1e-9 residual on an unused methane redox couple --
this is a PHREEQC quirk, not a flaw in this project's input generation.

## Planned Outputs

- speciation (done, real data)
- saturation indices (done, real data, pending Alkalinity for full carbonate coverage)
- geothermometers (done: quartz/chalcedony SI-based, activity-based Na/K, temperature-sweep multicomponent)
- mixing models (done, self-tested on synthetic data, pending real end-members)
- inverse models (done, self-tested on synthetic data, pending real end-members)
- gas-phase / degassing equilibria (done, self-tested on synthetic data)

## Design

`PHREEQC_Solutions` (derived input rows) -> PHREEQC (external exe) ->
`PHREEQC_Results` / `PHREEQC_Temp_Sweep` / `PHREEQC_Mixing_Results` /
`PHREEQC_Inverse_Results` / `PHREEQC_Gas_Phase_Results` (long-format
result tables) -> `interpret_phreeqc_results()` (automated
human-readable text) and the QC stage (`PHREEQC_Run_Failures` surfaces
any sample that didn't converge with any thermodynamic database tried).


# Gas-Informed Parent-Fluid Reconstruction and Flowpath Trace (2026-10-24)

## Status: Built, real results, one real open limitation documented

Following the first real fissure gas data (Fischer/Ruprecht UCSB,
April 2026, see the PHREEQC section above), `scripts/phreeqc/
15_gas_informed_parent_fluid.R` works backward from a measured
(post-boiling) water sample toward a "parent" fluid composition using
a standard steam-loss enthalpy balance (Giggenbach Na/K reservoir
temperature -- not quartz, which this project's own data consistently
places below measured discharge temperature) and a PHREEQC `GAS_PHASE`
re-equilibration at reservoir pressure, seeded with the real,
air-corrected gas composition. `scripts/analysis/
fluid_evolution_flowpath.R` traces both the reconstructed parent and
the measured discharge forward through a real Lower Sinter Terrace
well and this project's own Steamboat Creek chloride-mass-balance
stations (SBRR, then downstream SBBV), covering chemistry, PHREEQC
saturation indices, geothermometry, and stable isotopes at every real
node.

**Real result**: the fissure and resort-tank parent fluids converge to
within 2.1% on chloride, tighter than their raw measured values --
consistent with (not proof of) a shared deep source. Real PHREEQC
inverse modeling with the parent fluid as an end-member finds 0
feasible models for both real targets, traced to the same
already-documented ~1e-9 numerical-residual PHREEQC quirk from this
project's synthetic self-tests (not a geochemical rejection).

**A real, resolved database-sensitivity finding**: the resort-tank
sample's gas-equilibration step fails to converge with LLNL but
converges (to an implausibly acidic pH ~2.0-2.1) with `phreeqc.dat`/
`wateq4f.dat`. Root-caused via controlled experiments (not guessed):
the cause is the resort tank's own higher measured field pH (9.0 vs.
8.3 for the fissure), not database choice -- re-running its exact
chemistry with only the starting pH changed to 8.3 converges cleanly
on all three databases within 0.1 pH units of the fissure's result.
Scaling the imposed gas load to each sample's own buffering capacity
(alkalinity) instead of a fixed value was tested as a follow-up and
confirms, rather than resolves, this finding (negligible effect, since
the two samples' alkalinities are similar) -- the resort tank's own
elevated field pH remains the sole identified driver, documented as a
real, current limitation of the reconstruction rather than silently
worked around.

Outputs: `data/derived/phreeqc/parent_fluid_*.csv` (reconstruction,
mixing comparison, database-sensitivity sweep, pH root-cause tests,
gas-load-scaling test) and `output/figures/manuscript/
parent_fluid_comparison.png` / `fluid_evolution_flowpath.png` /
`lst_conceptual_flowpath.png` / `parent_fluid_database_sensitivity.png`.
Not wired into `run_pipeline.R` (manual-invocation-only, same
philosophy as the other PHREEQC mixing/inverse/gas-phase modes --
never auto-run on guessed end-members).
# Isotope System (Next Phase)

## Planned Integration

- δ18O  
- δD  
- additional tracers

------------------------------------------------------------------------

## Purpose

- mixing analysis  
- recharge source identification  
- hydrothermal vs meteoric discrimination

------------------------------------------------------------------------

## Design Principle

Isotopes:

- attach to Samples  
- do NOT require full chemistry dataset  
- integrate via analysis views

------------------------------------------------------------------------

# Flux System (Planned)

## Future Table

Flux_Measurements:

- location_id  
- timestamp  
- flux_value

------------------------------------------------------------------------

## Purpose

- quantify discharge  
- estimate heat flux  
- constrain system mass balance

------------------------------------------------------------------------

## Troubleshooting and Expected Errors

- This system is designed to fail loudly and informatively when
  assumptions are violated.
- Common errors are expected and usually indicate data or workflow
  issues

### Common Expected Errors

    no such table: Locations

**Cause**: Schema has not been created yet in OPERATIONAL mode Fix: Run
schema creation once before ingesting data

    invalid or closed connection

**Cause**: Database connection was closed before a script attempted to
use it Fix: Ensure that only the orchestrator (index.Rmd) manages
dbConnect() / dbDisconnect()

    Empty plots or suppressed figures

**Cause**: No data have been ingested yet in OPERATIONAL mode Fix: This
is expected behavior; ingest scripts must be run explicitly

    Ingest scripts insert zero rows

**Cause**: No new data or duplicate external identifiers Fix: Confirm
that new external IDs are present in input files

    A CRLF text file (.Rmd/.R/.yml/.css/.gitignore) has doubled \r\r\n
    line endings, or an edited file suddenly renders with visible
    literal "title:"/"output:" text instead of being parsed as YAML

**Cause**: on Windows R, `writeLines(x, con, sep = "\r\n")` opens a
text-mode connection that itself auto-translates every `\n` to `\r\n`;
the explicit `"\r\n"` separator's own trailing `\n` then gets
translated a second time, doubling the carriage return (`\r` +
auto-translated `\n` becomes `\r` + `\r\n` = `\r\r\n`). This broke
`website/timeline.Rmd`'s YAML front matter outright (pandoc silently
fell back to treating it as plain text) and had also quietly corrupted
several other website `.Rmd` files, `_site.yml`, `styles.css`, and
`run_pipeline.R` itself without visibly breaking their rendering, until
a project-wide search for doubled carriage returns caught it. **Fix**:
never pass an explicit CRLF separator to `writeLines()` on this
platform; use the default (a plain newline) and let Windows perform
the single translation itself. To repair an already-corrupted file,
strip all stray carriage-return characters first, then write back with
a plain newline separator.

------------------------------------------------------------------------

## Debugging Individual Ingest Pipelines

*Each ingestion pipeline is designed to be run independently for
debugging*

------------------------------------------------------------------------

## Why This Approach Matters

*This project demonstrates reproducible science practices that scale
beyond a single dataset:*

- Clear separation between *data*, *infrastructure*, and *analysis*
- Explicit provenance and audibility
- Safe handling of real research data
- Transparency in how raw observations become scientific observations

This architecture is transferable to other environmental, geochemical,
ecological, and geothermal studies.

------------------------------------------------------------------------

## Link to Github Pages Hosted Website for Index.html

<https://tylerirvin543.github.io/Steamboat_Creek_Geochemistry_Database/>

As of 2026-09-06 the site (source in `website/`, rendered to `docs/` via
`rmarkdown::render_site()`) has eight pages: Overview, Scientific
Context, **Timeline**, Pipeline, Data System, Results, References, and
About. Timeline is a photo/video-driven account of the 2025 Lower
Sinter Terrace eruption and response, dated from each asset's own EXIF
capture timestamp rather than guessed; Results includes a real,
poster-stage chloride mass-balance finding (Irvin and Lindsey, 2026,
GRC poster); a QR code linking back to this live site (generated with
the `qrcode` R package, in `website/assets/qr/`) appears on that poster
and on the About page. **Never edit `docs/` directly**: it is fully
regenerated by `build_website()` in `run_pipeline.R`, which also backs
up and restores `docs/literature/` around every render (that folder has
no counterpart in `website/`'s own input tree, so `render_site()`'s
normal cleanup would otherwise delete it; this happened once, see
`AGENTS.md`'s session notes, before the guard was added).

## Citation & Reuse

**This repository is designed for instructional and research use. Please
cite or aknowledge appropriately if reused or adapted.**
