# ============================================================
# run_pipeline.R
#
# Purpose:
# Master orchestration script for the hydrothermal data system.
# This script is designed to be the single entry point for executing the entiredata workflow,
# from raw ingestion to final exports.
#
# Executes:
#  - Database setup
#  - Data ingestion (multi-source)
#  - Derived analysis (hydraulic head, gradients)
#  - QA/QC validation and audits
#  - GIS export (GeoPackage)
#  - Website data export (CSV)
#
# Design Principles:
#  - Fully reproducible
#  - Single database (source of truth)
#  - Clear stage-based execution
#  - Transparent logging for debugging
#
# ============================================================
# 
# ============================
# LOAD LIBRARIES
# ============================
library(DBI)
library(RSQLite)
library(dplyr)
library(rmarkdown)

# ============================
# CONFIGURATION
# ============================

if (basename(getwd()) == "scripts") setwd("..")

DB_DEMO <- "database/geochem_demo.sqlite"
DB_PROD <- "database/geochem_operational.sqlite"

# ============================================================
# PIPELINE ENTRY POINT / QUICK START
# ============================================================
# Sourcing this script interactively (e.g. from the RStudio console)
# asks three quick questions -- which database to target, which
# ingestion profile to run, and whether to rebuild the website --
# then runs unattended. Non-interactive runs (Rscript, CI) skip the
# prompts and default to a safe DEMO rebuild with all working
# sources enabled.
#
# Every ingest step behind these choices is designed to be safe to
# re-run: sources that already exist are skipped or left untouched
# (file-level tracking tables, coordinate/natural-key anti_joins, or
# a UNIQUE-indexed Data_Sources.name -- see each
# scripts/ingest/ingest_*.R for its specific mechanism), so running
# with the same choices twice in a row should insert nothing new the
# second time.
#
# To skip the prompts entirely and run with fixed choices (e.g. from
# another script, or to override just one thing), set MODE,
# RUN_INGEST, and/or BUILD_WEBSITE directly before sourcing this
# file -- any of the three already set will be left alone below.
# ============================================================

pipeline_menu <- function() {
  mode_choice <- utils::menu(
    c("DEMO -- rebuild a throwaway demo database from scratch (safe, always starts empty)",
      "OPERATIONAL -- update the real project database, preserving existing data"),
    title = "\nWhich database should this run target?"
  )
  mode <- if (mode_choice == 2) "OPERATIONAL" else "DEMO"  # 0 (cancelled) or 1 -> safe default

  profile_choice <- utils::menu(
    c("All available sources (recommended)",
      "Core chemistry only (NDEP, field, lab, isotopes -- skip loggers/USGS/weather/photos)",
      "Skip ingestion entirely -- just rebuild views, QC, and exports from what is already in the database"),
    title = "\nWhich data sources should be ingested?"
  )
  if (profile_choice == 0) profile_choice <- 1  # cancelled -> safe default

  website_choice <- utils::menu(
    c("No (faster -- rebuild separately later with rmarkdown::render_site if needed)",
      "Yes, rebuild the website too"),
    title = "\nRebuild the documentation website after this run?"
  )

  list(mode = mode, profile = profile_choice, build_website = identical(website_choice, 2L))
}

# Named by profile_choice above. flux (Cl-discharge transects) is now on
# in the chemistry-bearing presets: data/raw/discharge/stream_discharge.xlsx
# had two columns both literally named "transect_id" per sheet, a
# source-spreadsheet defect resolved 2026-09-05 -- see ingest_flux.R for
# which one is authoritative and why. The file itself is still just a
# header-only template with no populated rows yet, so this currently
# ingests 0 rows; it's wired in now so real transect data starts flowing
# the moment it's entered, without needing another pipeline-code change.
profile_presets <- list(
  `1` = list(ndep = TRUE, field = TRUE, logger = TRUE, conductivity = TRUE, ndwr = TRUE,
             lab = TRUE, isotope = TRUE, flux = TRUE, usgs = TRUE, usgs_historic_chem = TRUE,
             noaa_weather = TRUE, image_locations = TRUE, ndep_prr = TRUE,
             monitor_well_locations = TRUE, promote_ndep_staged = TRUE, well_network = TRUE, well_logs = TRUE, ndom_wells = TRUE, ndwr_stream_flow = TRUE, historical_sorey1992 = TRUE, mariner_janik_1995 = TRUE, skalbeck2001 = TRUE, barometric_pressure = TRUE, earthquakes = TRUE, fault_traces = TRUE, injection_operating_history = TRUE, fischer_gas = TRUE, white_geyser_features = TRUE, collar_spring_observations = TRUE, digitized_features = TRUE, nbmg_compilation = TRUE, white_gs_logs = TRUE, nvgeowel = TRUE, ndwr_sec27 = TRUE, lindsey2026_chemistry = TRUE),
  `2` = list(ndep = TRUE, field = TRUE, logger = FALSE, conductivity = FALSE, ndwr = FALSE,
             lab = TRUE, isotope = TRUE, flux = TRUE, usgs = FALSE, usgs_historic_chem = FALSE,
             noaa_weather = FALSE, image_locations = FALSE, ndep_prr = FALSE,
             monitor_well_locations = TRUE, promote_ndep_staged = TRUE, well_network = TRUE, well_logs = TRUE, ndom_wells = TRUE, ndwr_stream_flow = TRUE, historical_sorey1992 = TRUE, mariner_janik_1995 = TRUE, skalbeck2001 = TRUE, barometric_pressure = TRUE, earthquakes = TRUE, fault_traces = TRUE, injection_operating_history = TRUE, fischer_gas = TRUE, white_geyser_features = TRUE, collar_spring_observations = TRUE, digitized_features = TRUE, nbmg_compilation = TRUE, white_gs_logs = TRUE, nvgeowel = TRUE, ndwr_sec27 = TRUE, lindsey2026_chemistry = TRUE),
  `3` = list(ndep = FALSE, field = FALSE, logger = FALSE, conductivity = FALSE, ndwr = FALSE,
             lab = FALSE, isotope = FALSE, flux = FALSE, usgs = FALSE, usgs_historic_chem = FALSE,
             noaa_weather = FALSE, image_locations = FALSE, ndep_prr = FALSE,
             monitor_well_locations = FALSE, promote_ndep_staged = FALSE, well_network = FALSE, well_logs = FALSE, ndom_wells = FALSE, ndwr_stream_flow = FALSE, historical_sorey1992 = FALSE, mariner_janik_1995 = FALSE, skalbeck2001 = FALSE, barometric_pressure = FALSE, earthquakes = FALSE, fault_traces = FALSE, injection_operating_history = FALSE, fischer_gas = FALSE, white_geyser_features = FALSE, collar_spring_observations = FALSE, digitized_features = FALSE, nbmg_compilation = FALSE, white_gs_logs = FALSE, nvgeowel = FALSE, ndwr_sec27 = FALSE, lindsey2026_chemistry = FALSE)
)

if (!exists("MODE") || !exists("RUN_INGEST") || !exists("BUILD_WEBSITE")) {
  if (interactive()) {
    .pipeline_choices <- pipeline_menu()
    if (!exists("MODE")) MODE <- .pipeline_choices$mode
    if (!exists("RUN_INGEST")) RUN_INGEST <- profile_presets[[as.character(.pipeline_choices$profile)]]
    if (!exists("BUILD_WEBSITE")) BUILD_WEBSITE <- .pipeline_choices$build_website
  } else {
    message("[QUICK START] Non-interactive session -- defaulting to MODE=", "DEMO", ", all working sources, no website build.")
    if (!exists("MODE")) MODE <- "DEMO"
    if (!exists("RUN_INGEST")) RUN_INGEST <- profile_presets[["1"]]
    if (!exists("BUILD_WEBSITE")) BUILD_WEBSITE <- FALSE
  }
}

# 2026-09-26: a caller-supplied RUN_INGEST list (e.g. README's own
# documented "skip ingestion" snippet) can omit a flag added after that
# snippet was written -- confirmed this actually happened for
# `skalbeck2001` (present in every profile_presets entry above, but
# missing from README's manually-typed 24-name list, which predates
# this source). Previously this crashed deep inside the ingest stage
# with an opaque "argument is of length zero" once the missing flag's
# NULL reached a run_step() condition, rather than failing clearly (or
# not failing at all). Backfilling any missing flag from profile 3
# (skip-everything, the safest possible default) makes a partial,
# hand-written RUN_INGEST list behave the same as an intentional
# "skip this stage" -- never crash, never silently ingest something
# the caller didn't ask for.
.missing_ingest_flags <- setdiff(names(profile_presets[["3"]]), names(RUN_INGEST))
if (length(.missing_ingest_flags) > 0) {
  message("[QUICK START] RUN_INGEST is missing flag(s), defaulting to FALSE (skip): ",
          paste(.missing_ingest_flags, collapse = ", "))
  RUN_INGEST <- modifyList(profile_presets[["3"]][.missing_ingest_flags], RUN_INGEST)
}

# RUN_ANALYSIS is a small, separate flag list (not folded into RUN_INGEST)
# for derived-modeling stages that are not data ingestion. PHREEQC calls an
# external executable per sample and can be slow, so it defaults to FALSE
# and must be explicitly opted into -- set RUN_ANALYSIS <- list(phreeqc = TRUE)
# before sourcing this file to enable it for a given run. Mixing/inverse/
# gas-phase modeling are not run automatically at all (see
# scripts/phreeqc/run_phreeqc_analysis.R) since they require the caller to
# name real end-member sample_ids, which should never be guessed.
# (Old single-line default replaced 2026-09-06 -- see the CONSOLE UX HELPERS block below, which sets RUN_ANALYSIS$phreeqc and the new phreeqc_force_rerun/_mixing/_inverse/_gas_phase flags individually.)

DB_PATH <- if (MODE == "DEMO") DB_DEMO else DB_PROD

# ============================================================
# CONSOLE UX HELPERS: timers, section banners, structured errors
# ============================================================
# 2026-09-06: run_pipeline.R had per-step timers scattered ad hoc
# (some steps timed via run_step()/run_analysis_step(), others not
# timed at all) and no overall run duration or failure recap. These
# three pieces give every stage a consistent look and produce a single
# summary table (see PIPELINE SUMMARY, bottom of file) instead of
# having to scroll back through the whole console log to see what
# happened, how long it took, and whether anything failed.
PIPELINE_START_TIME <- Sys.time()
.STAGE_LOG <- list()

#' Record one stage's outcome for the end-of-run summary table.
.log_stage <- function(name, start_time, status = "OK", note = NA_character_) {
  elapsed <- round(as.numeric(difftime(Sys.time(), start_time, units = "secs")), 1)
  .STAGE_LOG[[length(.STAGE_LOG) + 1]] <<- data.frame(
    stage = name, seconds = elapsed, status = status, note = note, stringsAsFactors = FALSE
  )
  invisible(elapsed)
}

#' Consistent section-header banner (replaces the repeated 3-line
#' message("\n===...")/message(" TITLE")/message("===...") blocks that
#' were previously copy-pasted at every major section).
section_banner <- function(title) {
  message("\n", strrep("=", 62))
  message(" ", title)
  message(strrep("=", 62))
}

# RUN_ANALYSIS defaults, filled in individually (not as one list()) so
# a caller who only sets RUN_ANALYSIS <- list(phreeqc = TRUE) before
# sourcing this file does not lose the other flags to a missing-name
# NULL. phreeqc_force_rerun/_mixing/_inverse/_gas_phase are new
# 2026-09-06 -- see the PHREEQC GEOCHEMICAL MODELING section below and
# scripts/phreeqc/run_phreeqc_analysis.R's "USER-FRIENDLY AUTOMATION
# LAYER" for what each does.
if (!exists("RUN_ANALYSIS")) RUN_ANALYSIS <- list()
if (is.null(RUN_ANALYSIS$phreeqc)) RUN_ANALYSIS$phreeqc <- FALSE
if (is.null(RUN_ANALYSIS$phreeqc_force_rerun)) RUN_ANALYSIS$phreeqc_force_rerun <- FALSE
if (is.null(RUN_ANALYSIS$phreeqc_mixing)) RUN_ANALYSIS$phreeqc_mixing <- FALSE
if (is.null(RUN_ANALYSIS$phreeqc_inverse)) RUN_ANALYSIS$phreeqc_inverse <- FALSE
if (is.null(RUN_ANALYSIS$phreeqc_reaction_path)) RUN_ANALYSIS$phreeqc_reaction_path <- FALSE
if (is.null(RUN_ANALYSIS$phreeqc_gas_phase)) RUN_ANALYSIS$phreeqc_gas_phase <- FALSE
if (is.null(RUN_ANALYSIS$leapfrog_export)) RUN_ANALYSIS$leapfrog_export <- FALSE
if (is.null(RUN_ANALYSIS$tir_polygons)) RUN_ANALYSIS$tir_polygons <- FALSE
if (is.null(RUN_ANALYSIS$facies_clusters)) RUN_ANALYSIS$facies_clusters <- FALSE
if (is.null(RUN_ANALYSIS$aquifer_classification)) RUN_ANALYSIS$aquifer_classification <- FALSE
if (is.null(RUN_ANALYSIS$diagnostic_figures)) RUN_ANALYSIS$diagnostic_figures <- FALSE
if (is.null(RUN_ANALYSIS$facies_rf_importance)) RUN_ANALYSIS$facies_rf_importance <- FALSE
if (is.null(RUN_ANALYSIS$well_production_history)) RUN_ANALYSIS$well_production_history <- FALSE

#' Print a quick reference of every RUN_INGEST/RUN_ANALYSIS flag with a
#' one-line description and its current value, so a user does not have
#' to open this script to know what a run will/will not do. Called
#' automatically right after the flags are finalized above.
print_pipeline_help <- function(run_ingest, run_analysis) {
  ingest_desc <- c(
    ndep = "NDEP production-well chemistry (public record request)",
    field = "Field sampling metadata + chemistry (locations/events/samples)",
    logger = "Temperature-logger deployments + time series (Elitech)",
    conductivity = "Stream EC/temperature loggers (HOBO/Onset)",
    ndwr = "NDWR well-log index (owner/PLSS/coordinates)",
    lab = "Normalized long-format lab chemistry",
    isotope = "Delta-18O/delta-D isotope analyses",
    flux = "Stream-discharge/transect measurements",
    usgs = "Live USGS discharge/water-level/temperature",
    usgs_historic_chem = "Historic USGS grab-sample specific conductance",
    noaa_weather = "NOAA daily weather (temp/precip)",
    image_locations = "EXIF-GPS extraction from photos/video",
    ndep_prr = "NDEP Public Records Request PDFs (staging only)",
    monitor_well_locations = "Klein (2007)-sourced monitor-well coordinates",
    promote_ndep_staged = "Promotes staged NDEP PRR chemistry into core tables",
    well_network = "Production well -> port -> injection well flow network",
    well_logs = "NDWR driller's-report PDFs (OCR + cross-reference)",
    ndom_wells = "NDOM official well-permit records",
    ndwr_stream_flow = "NDWR daily manual creek discharge",
    historical_sorey1992 = "Sorey & Colvard (1992) historical chemistry/wells",
    mariner_janik_1995 = "Mariner & Janik (1995) gas/water chemistry",
    skalbeck2001 = "Skalbeck (2001) UNR dissertation: depth-to-bedrock points + well completions",
    barometric_pressure = "Hourly Reno Airport barometric pressure (IEM ASOS)",
    earthquakes = "USGS regional earthquake catalog",
    collar_spring_observations = "Collar (1990) Appendix A hot-spring observations (1977-1988)",
    digitized_features = "Digitized fissure lines and sinter/study-area polygons (ArcGIS)",
    nbmg_compilation = "NBMG permit/well compilation (Steamboat rows): staging + new wells, fill-only",
    white_gs_logs = "White (1964) Table 3 drill-hole logs into Well_Lithology (GS-6; replaces the coarser NBMG TOPS version)",
    nvgeowel = "NBMG NVGEOWEL 2009 well list (hand-transcribed): cross-reference to the 2019 compilation and Wells, source tracking",
    ndwr_sec27 = "NDWR well logs for T18N R20E Sec 27: index table, index-only wells, static water levels",
    lindsey2026_chemistry = "Lindsey et al. (2026) Table 5 samples (pipe on SBW_0003, runoff on SBF_0001) + comparison with our samples",
    fault_traces = "Digitized fault/lineament traces (no-op until a shapefile exists)",
    injection_operating_history = "NDEP UIC permit injection pressure/rate history (per-document snapshots)",
    fischer_gas = "Fischer/Ruprecht UCSB fissure gas samples (NV26-1/2/3, April 2026)",
    white_geyser_features = "White 1964/1968 + Geyser Society + Mariner & Janik GIS feature inventory"
  )
  analysis_desc <- c(
    phreeqc = "PHREEQC speciation/saturation-index batch run (slow, opt-in)",
    phreeqc_force_rerun = "Force PHREEQC to re-run even if nothing changed",
    phreeqc_mixing = "Real PHREEQC mixing runs from data/raw/phreeqc/mixing_config.csv",
    phreeqc_inverse = "Real PHREEQC inverse-modeling runs from .../inverse_config.csv",
    phreeqc_reaction_path = "Real forward PHREEQC REACTION-path titrations from .../reaction_path_config.csv",
    phreeqc_gas_phase = "Real PHREEQC gas-phase runs from .../gas_phase_config.csv",
    leapfrog_export = "Export well collar/survey/interval/lithology CSVs for Leapfrog",
    tir_polygons = "Thermal-infrared threshold polygons (local metres; placed on the map only with tir_control_points.csv)",
    facies_clusters = "Persist hydrochemical facies clustering to the database",
    aquifer_classification = "Derive Wells.aquifer_type from real barometric efficiency",
    diagnostic_figures = "Re-save facies/mixing/SI diagnostic PNGs from current data",
    facies_rf_importance = "Random-forest variable importance for facies membership",
    well_production_history = "Extract TFT Table 2 well production/injection snapshots from Wells.notes"
  )
  message("\n[FLAG REFERENCE] RUN_INGEST (set before sourcing to override):")
  for (nm in names(ingest_desc)) {
    val <- if (!is.null(run_ingest[[nm]])) run_ingest[[nm]] else NA
    message(sprintf("  %-26s %-6s %s", nm, as.character(val), ingest_desc[[nm]]))
  }
  message("\n[FLAG REFERENCE] RUN_ANALYSIS (all default FALSE unless set before sourcing):")
  for (nm in names(analysis_desc)) {
    val <- if (!is.null(run_analysis[[nm]])) run_analysis[[nm]] else NA
    message(sprintf("  %-26s %-6s %s", nm, as.character(val), analysis_desc[[nm]]))
  }
  message("")
}

print_pipeline_help(RUN_INGEST, RUN_ANALYSIS)


message("\n[QUICK START] Mode: ", MODE, " | Website rebuild: ", BUILD_WEBSITE)

# ============================
# CONNECT DATABASE
# ============================

section_banner("STARTING PIPELINE")

dir.create("database", recursive = TRUE, showWarnings = FALSE)

message("\n[SETUP] Connecting to database:")
message("  Path: ", DB_PATH)
message("  Mode: ", MODE)

con <- dbConnect(SQLite(), DB_PATH)
dbExecute(con, "PRAGMA foreign_keys = ON;")

# ============================
# LOAD CORE COMPONENTS
# ============================

message("\n[SETUP] Loading schema + helpers")

source("database/schema/01_define_schema.R")
source("database/schema/02_conductivity_schema.R")
source("database/schema/03_weather_schema.R")
source("database/schema/04_photo_location_schema.R")
source("database/schema/05_well_network_schema.R")
source("database/schema/06_facility_areas_schema.R")
source("database/schema/07_well_logs_schema.R")
source("database/schema/08_phreeqc_schema.R")
source("database/schema/09_ndom_wells_schema.R")
source("database/schema/10_ndwr_stream_flow_schema.R")
source("database/schema/11_fault_traces_schema.R")
source("database/schema/12_earthquake_schema.R")
source("database/schema/13_facies_clusters_schema.R")
source("database/schema/14_aquifer_classification_schema.R")
source("database/schema/15_well_deviation_surveys_schema.R")
source("database/schema/16_geophysical_depth_points_schema.R")
source("database/schema/17_formation_unit_schema.R")
source("database/schema/18_logger_uncertainty_schema.R")
source("database/schema/19_location_aliases_schema.R")
source("database/schema/20_injection_operations_schema.R")
source("database/schema/21_well_production_history_schema.R")
source("database/schema/22_gas_analyses_schema.R")
source("database/schema/23_reaction_path_schema.R")
source("database/schema/24_fix_field_temperature_units_schema.R")
source("database/schema/25_spring_observations_schema.R")
source("database/schema/26_well_identity_leads_schema.R")
source("database/schema/27_digitized_features_schema.R")
source("database/schema/28_well_classes_schema.R")
source("database/schema/29_nbmg_compilation_schema.R")
source("database/schema/30_thermal_areas_schema.R")
source("database/schema/31_nvgeowel_ndwr_index_schema.R")
source("database/schema/21_well_production_history_schema.R")

source("scripts/ingest/helpers/parse_datetime.R")
source("scripts/ingest/helpers/update_geometry.R")
source("scripts/ingest/helpers/compute_specific_conductance.R")

source("scripts/analysis/create_analysis_views.R")
source("scripts/analysis/calc_gradients.R")

source("scripts/ingest/create_gis_views.R")
source("scripts/ingest/export_geopackage.R")

source("scripts/qc/validate_database.R")
source("scripts/qc/qc_data_integrity_checks.R")
source("scripts/qc/qc_conductivity_checks.R")
source("scripts/qc/audit_sample_duplicates.R")
source("scripts/qc/create_qc_views.R")

message("\n[SETUP] Loading time-series alignment helpers")

source("scripts/ingest/helpers/align_timeseries.R")
source("scripts/ingest/helpers/get_data.R")
source("scripts/ingest/helpers/temp_flow.R")
source("scripts/ingest/helpers/sample_flow.R")
source("scripts/ingest/helpers/sample_flux.R")
source("scripts/ingest/helpers/nearest_station.R")

message("\n[SETUP] Loading advanced analysis helpers")

source("scripts/analysis/build_gradient_products.R")
source("scripts/analysis/build_temp_gradient_links.R")
source("scripts/analysis/build_isotope_pairs.R")
source("scripts/analysis/build_analysis_products.R")

source("scripts/phreeqc/utils_phreeqc.R")
source("scripts/phreeqc/08_build_phreeqc_tables.R")
source("scripts/phreeqc/09_run_phreeqc.R")
source("scripts/phreeqc/10_run_phreeqc_mixing.R")
source("scripts/phreeqc/11_run_phreeqc_inverse.R")
source("scripts/phreeqc/12_run_phreeqc_gas_phase.R")
# 2026-09-06: gas geothermometry + gas mixing capability, built ahead of
# real data for the planned UCSB (Tobias Fischer) fumarole/geysering-
# fissure gas sampling campaign. Standalone, data-frame-based modules --
# no database table, no RUN_INGEST/RUN_ANALYSIS flag, no automatic
# execution here. Only sourced so their self-tests
# (demo_gas_geothermometry(), demo_gas_mixing()) are reachable via
# demo_phreeqc_analysis(); see scripts/phreeqc/13_gas_geothermometry.R
# and 14_gas_mixing.R for the full rationale.
source("scripts/phreeqc/13_gas_geothermometry.R")
source("scripts/phreeqc/14_gas_mixing.R")
# 2026-10-25: forward PHREEQC REACTION-path titration -- the
# complement to run_phreeqc_inverse() (see 11_run_phreeqc_inverse.R
# and 16_reaction_path_titration.R for the full rationale: every real
# inverse-modeling attempt against SBW_0001 finds zero feasible
# solutions, so this mixes the known real end-members at a known
# fraction and titrates calcite/dolomite forward instead of asking
# the solver to search blindly).
source("scripts/phreeqc/16_reaction_path_titration.R")
source("scripts/phreeqc/run_phreeqc_analysis.R")

# optional
source("scripts/ingest/helpers/interpolate_timeseries.R")
source("scripts/ingest/helpers/lag_analysis.R")

# ============================
# DEMO RESET
# ============================

if (MODE == "DEMO") {
  
  message("\n[RESET] DEMO mode → rebuilding database")
  
  dbDisconnect(con)
  unlink(DB_PATH)
  # unlink() fails silently on Windows while any R connection or other process still holds the file; continuing would "rebuild" on stale data
  if (file.exists(DB_PATH)) stop("[RESET] Could not delete ", DB_PATH, " (still open elsewhere?). Close other connections (e.g. dbDisconnect(con), or restart R) and rerun.")
  
  con <- dbConnect(SQLite(), DB_PATH)
  dbExecute(con, "PRAGMA foreign_keys = ON;")
  
  source("database/schema/01_define_schema.R")
source("database/schema/02_conductivity_schema.R")
source("database/schema/03_weather_schema.R")
source("database/schema/04_photo_location_schema.R")
source("database/schema/05_well_network_schema.R")
source("database/schema/06_facility_areas_schema.R")
source("database/schema/07_well_logs_schema.R")
source("database/schema/08_phreeqc_schema.R")
source("database/schema/09_ndom_wells_schema.R")
source("database/schema/10_ndwr_stream_flow_schema.R")
source("database/schema/11_fault_traces_schema.R")
source("database/schema/12_earthquake_schema.R")
source("database/schema/13_facies_clusters_schema.R")
source("database/schema/14_aquifer_classification_schema.R")
source("database/schema/15_well_deviation_surveys_schema.R")
source("database/schema/16_geophysical_depth_points_schema.R")
source("database/schema/17_formation_unit_schema.R")
source("database/schema/18_logger_uncertainty_schema.R")
source("database/schema/19_location_aliases_schema.R")
source("database/schema/20_injection_operations_schema.R")
source("database/schema/21_well_production_history_schema.R")
source("database/schema/22_gas_analyses_schema.R")
source("database/schema/23_reaction_path_schema.R")
source("database/schema/24_fix_field_temperature_units_schema.R")
source("database/schema/25_spring_observations_schema.R")
source("database/schema/26_well_identity_leads_schema.R")
source("database/schema/27_digitized_features_schema.R")
source("database/schema/28_well_classes_schema.R")
source("database/schema/29_nbmg_compilation_schema.R")
source("database/schema/30_thermal_areas_schema.R")
source("database/schema/31_nvgeowel_ndwr_index_schema.R")
source("database/schema/21_well_production_history_schema.R")
}

# ============================================================
# INGEST STAGE
# ============================================================

section_banner("INGEST STAGE")

#' Run one ingest step with a clear header, elapsed time, warning
#' capture, and error containment. 2026-09-06: previously an error in
#' any single ingest step (e.g. a malformed source file) hard-stopped
#' the *entire* pipeline with a raw R traceback -- every other,
#' unrelated ingest source never even got a chance to run. Failures
#' are now caught, reported with a clear "[ERROR] <name> failed: ..."
#' line, recorded in the end-of-run PIPELINE SUMMARY, and the pipeline
#' continues with the next step. Warnings are similarly caught and
#' tagged "[WARNING] <name>: ..." instead of appearing as a detached
#' R warning message with no stage context.
run_step <- function(flag, name, expr) {
  stage_label <- paste0("INGEST: ", name)
  if (flag) {
    message("\n[INGEST] ---- ", name, " ----")
    start_time <- Sys.time()
    n_warnings <- 0L

    result <- tryCatch({
      withCallingHandlers({
        force(expr)
        NULL
      }, warning = function(w) {
        n_warnings <<- n_warnings + 1L
        message("  [WARNING] ", name, ": ", conditionMessage(w))
        invokeRestart("muffleWarning")
      })
    }, error = function(e) e)

    elapsed <- round(as.numeric(difftime(Sys.time(), start_time, units = "secs")), 1)

    if (inherits(result, "error")) {
      message("[ERROR] ", name, " failed after ", elapsed, " sec: ", conditionMessage(result))
      message("[INGEST] Continuing with remaining pipeline steps.")
      .log_stage(stage_label, start_time, status = "FAILED", note = conditionMessage(result))
    } else {
      warn_note <- if (n_warnings > 0) paste0(n_warnings, " warning(s)") else NA_character_
      message("[INGEST] Completed ", name, " (", elapsed, " sec)",
              if (n_warnings > 0) paste0(" -- ", n_warnings, " warning(s), see above") else "")
      .log_stage(stage_label, start_time, status = "OK", note = warn_note)
    }
  } else {
    message("\n[INGEST] Skipping ", name)
    .log_stage(stage_label, Sys.time(), status = "SKIPPED", note = NA_character_)
  }
}

run_step(RUN_INGEST$ndep, "NDEP", {
  source("scripts/ingest/ingest_ndep.R")
})

run_step(RUN_INGEST$ndep, "LOCATION ALIASES (SBRR/SB5/SB6/STBT02Steamboat-2a)", {
  # Registers real Location_Aliases rows grouping NDEP creek stations
  # confirmed to be the same real-world point as this project's own
  # SBRR conductivity-logger location (~12-133 m apart) -- per
  # explicit user decision, keeps both Locations rows separate rather
  # than merging; this only adds the grouping metadata. Idempotent.
  # See database/schema/19_location_aliases_schema.R and
  # data/raw/locations/location_aliases.csv.
  source("scripts/ingest/register_location_aliases.R")
  register_location_aliases(con)
})

run_step(RUN_INGEST$ndep, "LOCATION COORDINATE CORRECTIONS", {
  # Re-applies human-reviewed coordinate corrections (e.g. SBF_0001, moved onto
  # the thermal-imagery fissure streak at the NV26-1 GPS fix) after field ingest
  # re-creates the original coordinate. Guarded and idempotent. See
  # data/raw/field/location_coordinate_corrections.csv.
  source("scripts/ingest/apply_location_coordinate_corrections.R")
  apply_location_coordinate_corrections(con)
})

run_step(TRUE, "LOCATION/WELL COORDINATE-PROXIMITY AUDIT", {
  # Systematic, regenerable coordinate-proximity scan across every
  # coordinate-having Locations row (which covers Conductivity_Loggers/
  # Temperature_Loggers too, since neither carries its own lat/lon --
  # both resolve to a point only via location_id) plus a Wells-vs-
  # Locations pass (Wells has its own independent coordinate). Added
  # 2026-09-27 to generalize the one-off SBRR/SB5/SB6/
  # STBT02Steamboat-2a discovery into a standing report -- excludes
  # pairs already resolved via Location_Aliases, never auto-matches
  # anything. Always run (cheap, read-only besides the CSV).
  source("scripts/qc/qc_location_proximity.R")
  qc_location_proximity(con)
})

run_step(RUN_INGEST$field, "FIELD", {
  source("scripts/ingest/ingest_field.R")
  ingest_field(con)
})

run_step(RUN_INGEST$logger, "TEMPERATURE LOGGERS", {
  source("scripts/ingest/ingest_temperature_loggers.R")
  ingest_temperature_loggers(con)
})

run_step(RUN_INGEST$conductivity, "CONDUCTIVITY LOGGERS", {
  source("scripts/ingest/ingest_conductivity.R")
  ingest_conductivity(con)
  source("database/schema/18_logger_uncertainty_schema.R")
  source("database/schema/19_location_aliases_schema.R")
  create_logger_uncertainty_schema(con)
  seed_logger_specifications(con)
})

# 2026-09-12: paths below point inside the WellLogQuery "_files"
# subfolders because the user reorganized data/raw/ndwr/ (moving the
# SiteData/WaterLevelData xlsx files out of the folder root and into
# their respective WellLogQuery _files companion folders). Update these
# two paths again if the raw files move a third time.
run_step(RUN_INGEST$ndwr, "NDWR WELLS + WATER LEVELS", {
  source("scripts/ingest/ingest_ndwr.R")
  
  ingest_ndwr(
    con,
    "data/raw/ndwr/PV_NDWR_WellLogQuery_all_2026_05_31_files/PV_NDWR_SiteData_2026_05_31.xlsx",
    "data/raw/ndwr/PV_NDWR_WellLogQuery_all_2026_05_31_files/PV_NDWR_WaterLevelData_2026_05_31.xlsx"
  )
  
  ingest_ndwr(
    con,
    "data/raw/ndwr/TM_NDWR_WellLogQuery_all_2026_05_31_files/TM_NDWR_SiteData_2026_05_31.xlsx",
    "data/raw/ndwr/TM_NDWR_WellLogQuery_all_2026_05_31_files/TM_NDWR_WaterLevelData_2026_05_31.xlsx"
  )
})

run_step(RUN_INGEST$ndwr_stream_flow, "NDWR SPRING/STREAM FLOW", {
  # Daily manual discharge readings (cfs) at 4 NDWR-monitored
  # spring/stream sites on Whites Creek (Truckee Meadows basin),
  # supplied 2026-09-12 (data/raw/ndwr/TM_Spring_Stream_Flowdata_2026_09_12_files/).
  # Registers each site as a Locations row (site_type = 'creek') and
  # loads the daily discharge time series into Stream_Flow_Observations.
  # Idempotent on (location_id, date, method). See
  # scripts/ingest/ingest_ndwr_stream_flow.R.
  source("scripts/ingest/ingest_ndwr_stream_flow.R")
  ingest_ndwr_stream_flow(con)
})

run_step(RUN_INGEST$lab, "LAB", {
  source("scripts/ingest/ingest_lab.R")
  ingest_lab(con)
})

run_step(RUN_INGEST$isotope, "ISOTOPES", {
  source("scripts/ingest/ingest_isotopes.R")
  ingest_isotopes(con)
})

run_step(RUN_INGEST$flux, "FLUX", {
  source("scripts/ingest/ingest_flux.R")
  ingest_flux(con)
})

run_step(RUN_INGEST$usgs, "USGS", {
  source("scripts/ingest/ingest_usgs.R")
  ingest_usgs(con)
  # 2026-09-26: air-temperature time series from the same SBRR gauge
  # (USGS-10349300), parameter code 00020, downloaded into a separate
  # data/raw/usgs/air_temperature_data/ folder rather than
  # data/raw/usgs/input/ -- reuses ingest_usgs()'s existing generic
  # per-folder/per-parameter-code handling (same pattern already used
  # for discharge vs. historic specific-conductance) via its new
  # base_dir argument, no new ingest logic needed. Stored in the same
  # USGS_Timeseries table, so joinable to discharge/SC on
  # (station_id, datetime) with no schema change.
  ingest_usgs(con, base_dir = "data/raw/usgs/air_temperature_data")
})

run_step(RUN_INGEST$usgs_historic_chem, "USGS HISTORIC CHEMISTRY", {
  source("scripts/ingest/ingest_usgs_historic_chemistry.R")
  ingest_usgs_historic_chemistry(con)
})

run_step(RUN_INGEST$noaa_weather, "NOAA WEATHER", {
  source("scripts/ingest/ingest_noaa_weather.R")
  ingest_noaa_weather(con)
})

run_step(RUN_INGEST$barometric_pressure, "BAROMETRIC PRESSURE (RENO AIRPORT, IEM ASOS)", {
  # Real (non-synthetic) barometric-pressure source, unblocking the
  # barometric-efficiency stub in notebooks/07_historical_context_sorey1992.qmd.
  # See data/raw/airpressure/README.md for the source/download process.
  source("scripts/ingest/ingest_barometric_pressure.R")
  ingest_barometric_pressure(con)
})

run_step(RUN_INGEST$collar_spring_observations, "COLLAR 1990 APPENDIX A SPRING OBSERVATIONS", {
  # Dated hot-spring observations joined to spring Locations by spring number.
  source("scripts/ingest/ingest_collar_spring_observations.R")
  ingest_collar_spring_observations(con)
})

run_step(RUN_INGEST$earthquakes, "EARTHQUAKE CATALOG (USGS)", {
  # Real local seismicity catalog -- checks whether nearby events
  # coincide with detectable anomalies in water level/temperature/
  # barometric response. See data/raw/earthquakes/README.md.
  source("scripts/ingest/ingest_earthquakes.R")
  ingest_earthquakes(con)
})

run_step(RUN_INGEST$image_locations, "IMAGE LOCATIONS (EXIF GPS)", {
  source("scripts/ingest/ingest_image_locations.R")
  ingest_image_locations(con)
})

run_step(RUN_INGEST$ndep_prr, "NDEP PUBLIC RECORDS REQUEST (PILOT)", {
  # NOTE: this only stages rows into Staging_NDEP_WQ. Promoting staged
  # rows into Samples/Lab_Analyses (once a station has a confirmed
  # location in data/raw/ndep/PRR/staged_ndep_location_map.csv) is a
  # deliberately separate, manual step -- see
  # scripts/ingest/promote_staged_ndep.R -- not run automatically here.
  source("scripts/ingest/ingest_ndep_prr.R")
  ingest_ndep_prr(con)
})

run_step(RUN_INGEST$promote_ndep_staged, "PROMOTE STAGED NDEP CHEMISTRY", {
  # Promotes any Staging_NDEP_WQ row whose station now has a resolved
  # lat/lon in staged_ndep_location_map.csv (e.g. Eich Well) into
  # Samples/Lab_Analyses. Idempotent: only rows with promoted_at IS
  # NULL are touched, and re-running with no newly-resolved stations
  # promotes nothing further. See scripts/ingest/promote_staged_ndep.R.
  source("scripts/ingest/promote_staged_ndep.R")
  promote_staged_ndep(con)
})

run_step(RUN_INGEST$monitor_well_locations, "LITERATURE-SOURCED MONITOR WELL LOCATIONS", {
  # Registers wells identified from literature (currently: Klein et
  # al. 2007's Fig. 1 monitor-well network) that carry no chemistry of
  # their own, so promote_staged_ndep()'s pipeline doesn't apply to
  # them. Idempotent: keyed on Locations.external_station_code
  # (UNIQUE), existing rows are left untouched. See
  # scripts/ingest/register_monitor_well_locations.R and
  # data/raw/ndwr/klein2007_monitor_well_locations.csv.
  source("scripts/ingest/register_monitor_well_locations.R")
  register_monitor_well_locations(con)
})

run_step(RUN_INGEST$well_network, "DHAKAL WELL/PORT FLOW NETWORK", {
  # Registers Wells/Well_Aliases/Sampling_Ports/Production_Port_Links/
  # Port_Injection_Links rows for the Dhakal et al. (2025) production
  # well -> port -> injection well flow network. Idempotent: only adds
  # new rows, never updates existing ones. See
  # scripts/ingest/register_well_network.R and
  # data/raw/wells/dhakal_well_network.csv /
  # data/raw/wells/well_aliases.csv.
  source("scripts/ingest/register_well_network.R")
  register_well_network(con)
  # Coordinate matches (currently NBMG Geothermal_Wells) are a separate,
  # independently-reviewed claim from network topology -- see
  # scripts/ingest/register_well_coordinates.R for provenance details.
  source("scripts/ingest/register_well_coordinates.R")
  register_well_coordinates(con)
  # Second, independent coordinate source: ArcGIS satellite-overlay
  # digitization of the Dhakal figure (data/raw/arcgis/*.shp). Same
  # never-overwrite idempotency -- only fills wells still missing a
  # coordinate after the NBMG pass above.
  register_well_coordinates(con, coords_csv = "data/raw/wells/dhakal_wells_arcgis.csv")
  source("scripts/ingest/register_facility_areas.R")
  register_facility_areas(con)
})

run_step(RUN_INGEST$fault_traces, "FAULT TRACES (USER-DIGITIZED, ARCGIS)", {
  # No-op until real digitized fault/lineament shapefiles exist under
  # data/raw/arcgis/faults/ -- see scripts/ingest/ingest_fault_traces.R's
  # header for the full 'ArcGIS out, ArcGIS back in' workflow.
  source("scripts/ingest/ingest_fault_traces.R")
  ingest_fault_traces(con, source_citation = "Dhakal et al. (2025) fault figure, digitized in ArcGIS")
  # 2026-11-08: dip direction and stated dip angle from the literature (zone-level), from a hand-maintained table
  source("scripts/ingest/apply_fault_dip_attributes.R")
  apply_fault_dip_attributes(con)
})

run_step(RUN_INGEST$digitized_features, "DIGITIZED FISSURES AND POLYGONS (ARCGIS)", {
  # Fissure lines and sinter polygons digitized in ArcGIS; each source layer replaces its rows if it changed.
  source("scripts/ingest/ingest_digitized_features.R")
  ingest_digitized_features(con)
})

run_step(RUN_INGEST$ndom_wells, "NDOM WELL-PERMIT DATA", {
  # Moved ahead of the NBMG compilation on 2026-12-05: a clean rebuild loaded NBMG's coarse coordinates (stated 75 m, some kilometres off) first, and fill-only ingestion then
  # never let the more precise NDOM permit coordinates replace them; the operational database had been built in the other order.
  # Ingests NDOM (Nevada Division of Minerals) permitted-well data for
  # Ormat's Steamboat wells (data/raw/ndom/Ormat Steamboat Wells.xlsx,
  # supplied by Keith Hayes/NDOM 2026-09) -- the official state permit
  # record used to cross-validate existing NBMG/ArcGIS-sourced well
  # coordinates and fill gaps for wells never previously matched to any
  # coordinate. Never overwrites an existing Wells field; coordinate
  # conflicts > 100 m are logged to
  # data/derived/ndom_coordinate_discrepancies.csv for manual review
  # rather than applied automatically. See
  # scripts/ingest/ingest_ndom_wells.R and
  # database/schema/09_ndom_wells_schema.R (also contains a one-time
  source("scripts/ingest/ingest_ndom_wells.R")
  ingest_ndom_wells(con)
})

run_step(RUN_INGEST$nbmg_compilation, "NBMG PERMIT COMPILATION (STEAMBOAT WELLS)", {
  # Staging of every Steamboat-area permit row; real wells added fill-only; permit-only rows stay staged.
  source("scripts/ingest/ingest_nbmg_compilation.R")
  ingest_nbmg_compilation(con)
  # 2026-11-08: held rows (identity exact, NBMG coordinate far from the stored one) resolved from a hand-made decision file
  source("scripts/ingest/resolve_nbmg_held.R")
  resolve_nbmg_held(con)
  if (isTRUE(RUN_INGEST$white_gs_logs)) {
    # 2026-11-08: White (1964) Table 3 logs go in before the NBMG TOPS summary of the same logs, which they replace
    source("scripts/ingest/ingest_white1964_gs_logs.R")
    ingest_white1964_gs_logs(con)
  }
  source("scripts/ingest/ingest_nbmg_lithology.R")
  ingest_nbmg_lithology(con)
  source("scripts/ingest/annotate_sbw0003_geyser_lead.R")
  annotate_sbw0003_geyser_lead(con)
  source("database/schema/28_well_classes_schema.R")
})

run_step(RUN_INGEST$nvgeowel, "NBMG NVGEOWEL 2009 WELL LIST (CROSS-REFERENCE)", {
  # Hand-transcribed list rows matched to the 2019 compilation and Wells; adds only real wells found nowhere else
  source("scripts/ingest/ingest_nvgeowel.R")
  ingest_nvgeowel(con)
})

run_step(RUN_INGEST$lindsey2026_chemistry, "LINDSEY ET AL. (2026) CHEMISTRY", {
  # SBW_0003 (the eruption pipe) is where the SBG001 sample goes; it is otherwise only registered later, in the Leapfrog step
  source("scripts/ingest/register_sbw0003_and_boyd_fix.R")
  register_sbw0003_and_boyd_fix(con)
  source("scripts/ingest/ingest_lindsey2026_chemistry.R")
  ingest_lindsey2026_chemistry(con)
  source("scripts/analysis/lindsey2026_vs_field_comparison.R")
  lindsey_vs_field(con)
})
# 2026-09-06 bug fix: this run_step() call was previously left nested
# *inside* the "DHAKAL WELL/PORT FLOW NETWORK" run_step() block above
# (missing closing brace), so WELL LOG PDFs ingestion only ever ran
# when RUN_INGEST$well_network was TRUE, regardless of its own
# RUN_INGEST$well_logs flag -- found while auditing this file for the
# console-UX pass. Now a properly independent step.

run_step(RUN_INGEST$well_logs, "WELL LOG PDFs", {
  # Stages NDWR "WELL DRILLER'S REPORT" PDFs (data/raw/ndwr/Ormat_well_logs/)
  # into Well_Log_Documents -- most have no extractable text (OCR
  # blocked in this sandbox, per earlier sessions), so this mostly
  # captures whatever an NDWR log-number cross-reference can supply
  # (owner, PLSS location, coordinates, completion date) rather than
  # full drillers-report detail. Idempotent on (file_path, file_hash).
  # See scripts/ingest/ingest_well_logs.R.
  source("scripts/ingest/ingest_well_logs.R")
  ingest_well_logs(con, source_batch = "NDWR ArcGIS public well-log export, 2026-09-12")
  # 2026-10-29: second batch -- the NDWR driller's reports reproduced in
  # Appendix B of Collar (1990) (strat wells, private wells, spa well),
  # each extracted to its own PDF named by NDWR log number. Their field
  # values were read from the scans and live in the two manual CSVs below;
  # identity mapping is in well_log_document_map.csv.
  ingest_well_logs(con, log_dir = "data/raw/ndwr/Collar_1990_AppB_well_logs",
                   source_batch = "Collar (1990) M.S. thesis, Appendix B (scanned NDWR driller's reports)")
  # 2026-09-26: several older (1950s-1960s) NDWR form variants have a
  # real static water level visible on the scanned image that OCR
  # simply never locates (a genuinely empty field, not a misread) --
  # data/raw/ndwr/well_log_water_level_overrides.csv lets a human who
  # read the scan directly supply the real value; always applied
  # before promotion so both functions below pick it up automatically.
  apply_well_log_water_level_overrides(con)
  # 2026-09-26: broader sibling of the water-level override above --
  # data/raw/ndwr/well_log_manual_transcriptions.csv +
  # well_log_lithology_manual.csv let a human who read a scanned log
  # directly supply total depth, hole/casing diameter, perforation
  # interval, static AND pumping water level, and real lithology
  # intervals -- always preferred over whatever OCR did or didn't
  # produce.
  apply_well_log_manual_transcriptions(con)
  # Promotion to Wells/Water_Level_Observations requires a human-
  # confirmed log_number -> well_name mapping (identity is NOT
  # guessed from an NDWR cross-references bare "ORMAT" owner name) --
  # see data/raw/ndwr/well_log_document_map.csv (currently empty; no
  # confident matches established yet).
  # 2026-10-29: private wells from Collar (1990) App. B, located at PLSS section centroids
  source("scripts/ingest/register_collar_private_wells.R")
  register_collar_private_wells(con)
  promote_well_log_documents(con)
  # 2026-09-05 (session 11): none of the 7 real Steamboat logs cleared
  # the bar for a confident name match after cross-checking NBMG dates
  # AND locations together (see AGENTS.md) -- rather than leaving this
  # real coordinate/depth/water-level data stranded in staging, give
  # each a provisional Wells row so it's visible/mappable while staying
  # unambiguous that it isn't a confirmed identity match.
  register_provisional_well_logs(con)
  # Repeatable spatial-match QC report (session 24): for every
  # well-log document with a coordinate, lists the nearest existing
  # Wells/Locations row and its distance -- replaces a one-off
  # conversation-driven nearest-candidate pass with a standing,
  # regenerable artifact a human can review before adding entries to
  # well_log_document_map.csv. Never auto-matches.
  source("scripts/qc/qc_well_log_matches.R")
  qc_well_log_matches(con)
})

run_step(RUN_INGEST$ndwr_sec27, "NDWR WELL LOGS, T18N R20E SECTION 27 (INDEX ONLY)", {
  # Runs after the well-log PDFs so logs that already have a document well (126275, 126301) are linked, not duplicated
  source("scripts/ingest/ingest_ndwr_sec27_index.R")
  ingest_ndwr_sec27_index(con)
})

run_step(RUN_INGEST$ndom_wells, "WELL COORDINATE CORRECTIONS", {
  # Reviewed corrections to Wells coordinates (data/raw/wells/well_coordinate_corrections.csv), re-applied after every rebuild; guarded by the recorded old coordinate.
  source("scripts/ingest/apply_well_coordinate_corrections.R")
  apply_well_coordinate_corrections(con)
})

run_step(RUN_INGEST$injection_operating_history, "NDEP UIC INJECTION PRESSURE/RATE HISTORY", {
  # Ingests injection-well wellhead pressure and rate limits transcribed
  # from NDEP UIC permits/temporary permits
  # (data/raw/ndep/injection_pressure_rate_history.csv) into
  # Injection_Operating_History -- one row per (well, metric,
  # document). Currently populated from Temporary UIC Permit
  # UNEV2007204T2025-1 (issued 2025-05-30, raised the field's combined
  # injection-rate limit from 49,500 to 55,000 gpm for IW-1, IW-4,
  # IW-5, IW-6, 21-32, 42A-32, 64A-32). Supports the question (flagged
  # 2026-10-04) of whether permitted injection pressure/rate increases
  # correlate with, and may have contributed to, the hydrothermal
  # changes preceding the Lower Sinter Terrace eruption -- future NDEP
  # permits/reports should be transcribed into the same CSV so this
  # becomes a real multi-document time series. See
  # scripts/ingest/ingest_injection_operating_history.R and
  # database/schema/20_injection_operations_schema.R.
  source("scripts/ingest/ingest_injection_operating_history.R")
  ingest_injection_operating_history(con)
  source("scripts/analysis/injection_pressure_plot.R")
  build_injection_pressure_plot(con)
})

run_step(RUN_INGEST$historical_sorey1992, "COLLAR 1990 MAPPED STATIONS (TABLE 4)", {
  # S10 = SBRR (crosswalk, high confidence); other stations wait for Plate 4 georeferencing
  source("scripts/ingest/ingest_collar1990_mapped_stations.R")
  ingest_collar1990_mapped_stations(con)
})

run_step(RUN_INGEST$historical_sorey1992, "SOREY & COLVARD 1992 HISTORICAL CHEMISTRY", {
  # Ingests the ~10 dated 1950-1991 major-ion chemistry analyses from
  # Table 1 of Sorey & Colvard (1992), USGS Administrative Report for
  # the BLM (docs/literature/Sorey_StmbtSprgsHSActivity_1992.pdf) --
  # this project's earliest and most detailed pre-Ormat-era chemistry
  # record (well GS-5, 1950; hot spring 6, 1977; CPI/SB GEO wells,
  # 1981-1990). Resolved-well rows (21-5, PW-1/2/3, and as of
  # 2026-09-12 also 83A-6, Cox 1-1, and the OCR-artifact "GS-58"/"GS-59"
  # -- both really well GS-5) attach to real Wells rows; "hot spring 6"
  # remains a genuinely unresolved, coordinate-less provisional
  # Locations row rather than being dropped. See
  # scripts/ingest/ingest_historical_sorey1992.R and
  # notebooks/07_historical_context_sorey1992.qmd.
  source("scripts/ingest/ingest_historical_sorey1992.R")
  register_sorey1992_resolved_wells(con)
  register_sorey1992_perforation_data(con)
  ingest_historical_sorey1992(con)
})

run_step(RUN_INGEST$mariner_janik_1995, "MARINER & JANIK 1995 HISTORICAL CHEMISTRY", {
  # Ingests the raw (non-reconstituted) 1991-1994 chemistry analyses
  # from Table 1 of Mariner & Janik (1995), GRC Transactions v.19 --
  # read directly from the rendered page images (pdftotext -layout
  # badly scrambles this table). Densifies the pre-2000 Cl/B/Li record
  # for wells 23-5, 83A-6, 21-5R, 13-5R, Cox I-1, GS-5, PW-1/2/3, the
  # PW2-x/PW3-x Far West field, IW-3, IW-5 (=46-28), plus several
  # domestic/background comparison wells and creeks (some tentatively
  # matched, several genuinely unresolved -- see the CSV's own
  # match_type column). See
  # scripts/ingest/ingest_mariner_janik_1995.R and
  # notebooks/07_historical_context_sorey1992.qmd.
  source("scripts/ingest/ingest_mariner_janik_1995.R")
  ingest_mariner_janik_1995(con)
})

run_step(RUN_INGEST$fischer_gas, "FISCHER/RUPRECHT UCSB FISSURE GAS SAMPLES (APRIL 2026)", {
  # Ingests the 3 real free-gas analyses (NV26-1/2/3) collected
  # 2026-04-29/04-30 at the Lower Sinter Terrace fissure by T. Fischer
  # and K. Mtili with P. Ruprecht (UCSB), from the hand-transcribed
  # data/raw/gas(new)/fischer_gas_2026_clean.csv (see that file and
  # ingest_fischer_gas_data.R's own header for full provenance/caveats,
  # including NV26-2's flagged air-contamination/possible-leak and the
  # NV26-1-to-SBF_0001 location alias). Also runs the air correction +
  # D'Amore-Panichi geothermometry (scripts/analysis/
  # gas_air_correction.R) and the historical comparison against
  # Mariner & Janik (1995) well 23-5 (scripts/analysis/
  # gas_historical_comparison.R) as part of the same step, writing
  # derived CSVs + figures under data/derived/gas_analysis/ and
  # output/figures/gas_analysis/.
  source("scripts/ingest/ingest_fischer_gas_data.R")
  ingest_fischer_gas_data(con)
  source("scripts/analysis/gas_air_correction.R")
  analyze_fischer_gas_samples(con)
  source("scripts/analysis/gas_historical_comparison.R")
  build_gas_historical_comparison(con)
  build_gas_water_fissure_comparison(con)

run_step(RUN_INGEST$white_geyser_features, "WHITE 1964/1968 + GEYSER SOCIETY + MARINER & JANIK GIS FEATURES", {
  # Ingests a user-digitized GIS feature inventory of wells, springs,
  # auger holes, fissures, and sinter/steaming-ground features from
  # White et al. (1964, PP 458-B) and White (1968, PP 458-C), plus a
  # few Mariner & Janik (1995) locations and Geyser Society notes --
  # most sit within the Lower Sinter Terrace. Fills coordinates on
  # already-registered but coordinate-less Locations (GS-1, Herz 1/2,
  # Peigh, Stmgid 4, Stuart), logs (never auto-applies) coordinate
  # discrepancies against already-coordinated similarly-named Locations
  # (Curti, Brown School, Cox I-1) to
  # data/derived/white_geyser_coordinate_discrepancies.csv, and
  # registers real new Locations for the rest. See
  # scripts/ingest/ingest_white_geyser_features.R.
  source("scripts/ingest/ingest_white_geyser_features.R")
  ingest_white_geyser_features(con)
})
})

run_step(RUN_INGEST$skalbeck2001, "SKALBECK (2001) HYDROGEOLOGIC DISSERTATION", {
  # Ingests real data mined from Skalbeck (2001), a major UNR PhD
  # dissertation on hydraulic conductivity/confining-layer behavior at
  # Steamboat Hills, flagged 2026-09-26. Table A-2 (p.191-199) gives 240
  # real model-derived alluvium/volcanics/altered-granodiorite thickness
  # + depth-to-bedrock points along the dissertation's own 2.75-D
  # gravity/aeromagnetic forward-model profile -- a genuinely new,
  # directly Leapfrog-relevant point dataset (Geophysical_Depth_Model_
  # Points, deliberately NOT Well_Lithology, since these are forward-
  # model estimates, not real well logs). Table 1 (p.150) gives real
  # well-completion detail for 15 named wells, several already known in
  # this project (fills real construction data only where currently
  # NULL) and 8 genuinely new/unmapped wells (Herz Geothermal, Flame,
  # Peigh Pool Geothermal, SBG-PW1, SBG-TH1/2/3, TranSierra 4) registered
  # as coordinate-less provisional Wells rows, logged to
  # data/derived/skalbeck2001_unmapped_locations.csv for human review.
  # See scripts/ingest/ingest_historical_skalbeck2001.R and
  # database/schema/16_geophysical_depth_points_schema.R.
  source("database/schema/16_geophysical_depth_points_schema.R")
  create_geophysical_depth_points_schema(con)
  source("scripts/ingest/ingest_historical_skalbeck2001.R")
  ingest_skalbeck2001_depth_points(con)
  ingest_skalbeck2001_well_completions(con)
  ingest_skalbeck2001_table_b1(con)
  ingest_skalbeck2001_table_b2_brownschool(con)
  ingest_skalbeck2001_table_b2_curtigeothermal(con)
  ingest_skalbeck2001_table_b2_curtidomestic(con)
  ingest_skalbeck2001_table_b2_herzgeothermal(con)
  ingest_skalbeck2001_table_b2_herzdomestic(con)
  ingest_skalbeck2001_table_b2_peighdomestic(con)
  ingest_skalbeck2001_table_b2_pinetreeranch1(con)
  ingest_skalbeck2001_table_b2_flame(con)
  ingest_skalbeck2001_table_b2_steinhardt(con)
  source("database/schema/17_formation_unit_schema.R")
  migrate_well_lithology_formation_unit(con)
  classify_existing_well_lithology(con)
  ingest_skalbeck2001_table3_well_control(con)
  ingest_skalbeck2001_table_b2_th_wells(con)
  source("scripts/ingest/ingest_historical_nehring1980.R")
  ingest_nehring1980_table7(con)
  # Real ground-surface elevation (USGS 3DEP, via its public point-query
  # API) at each depth-model point, added 2026-09-26 so Leapfrog horizon
  # exports can report true Z instead of only depth-below-surface.
  # Idempotent -- only queries points still missing an elevation.
  fetch_skalbeck2001_point_elevations(con)
})

run_step(RUN_INGEST$white_gs_logs, "WHITE (1964) GS HOLE CORRECTIONS (STATED DEPTH, ALTITUDE, POSITION)", {
  # Must follow the Skalbeck ingest: it attaches its own GS-5/6/7 values and GS-6 interval by well name, which these stated values replace
  source("scripts/ingest/apply_white_gs_hole_corrections.R")
  apply_white_gs_hole_corrections(con)
})

run_step(RUN_INGEST$white_geyser_features, "WHITE/GEYSER FEATURES (SECOND PASS)", {
  # The first pass runs before Skalbeck (2001), the Collar tables and the well-log ingest create some of the Locations it is meant to fill (GS-1, Herz 1/2, ...). In a clean
  # rebuild those rows do not exist yet at the first pass, so their sheet coordinates and chemistry would be skipped. The ingest is idempotent, so running it again here fills them.
  source("scripts/ingest/ingest_white_geyser_features.R")
  ingest_white_geyser_features(con)
})

# ============================================================
# PROCESSING STAGE (PHASE 1: CORE SQL VIEWS)
# ============================================================

section_banner("PROCESSING STAGE (CORE)")

message("\n[PROCESS] Updating geometry")
update_location_geometry(con)

# ------------------------------------------------------------
# ✅ Build ONLY core, dependency-free views first
# ------------------------------------------------------------
message("\n[PROCESS] Creating base analysis views")

create_analysis_views(con)   # safe: builds core + placeholders

section_banner("PHREEQC GEOCHEMICAL MODELING")
.phreeqc_stage_start <- Sys.time()

if (isTRUE(RUN_ANALYSIS$phreeqc)) {
  message("[PHREEQC] Building PHREEQC_Solutions from Lab_Analyses + Field_Measurements + Isotope_Analyses")
  build_phreeqc_solutions(con)

  # 2026-09-06: auto-detects whether anything actually changed since
  # the last run (should_rerun_phreeqc(), compares the eligible sample
  # set to PHREEQC_Pipeline_State) instead of unconditionally
  # re-speciating every sample on every pipeline run. Set
  # RUN_ANALYSIS$phreeqc_force_rerun = TRUE to re-run regardless.
  .check <- should_rerun_phreeqc(con)
  if (.check$should_rerun || isTRUE(RUN_ANALYSIS$phreeqc_force_rerun)) {
    if (!.check$should_rerun) {
      message("[PHREEQC] ", .check$reason, " Running anyway (RUN_ANALYSIS$phreeqc_force_rerun = TRUE).")
    } else {
      message("[PHREEQC] ", .check$reason, " Running speciation + saturation index pipeline.")
    }
    tryCatch({
      run_phreeqc_pipeline(con)
      record_phreeqc_run_state(con, .check$current_count, .check$current_max_id)
      .log_stage("PHREEQC: speciation", .phreeqc_stage_start)
    }, error = function(e) {
      message("[ERROR] [PHREEQC] speciation run failed: ", conditionMessage(e))
      .log_stage("PHREEQC: speciation", .phreeqc_stage_start, status = "FAILED", note = conditionMessage(e))
    })
  } else {
    message("[PHREEQC] ", .check$reason, " Skipping (set RUN_ANALYSIS$phreeqc_force_rerun = TRUE to force).")
    .log_stage("PHREEQC: speciation", .phreeqc_stage_start, status = "SKIPPED (no new data)")
  }

  # Mixing/inverse/gas-phase modeling: still require real, human-named
  # end-member sample_ids (never inferred automatically), but are now
  # toggled with a single flag + a plain config CSV instead of editing
  # R code -- see scripts/phreeqc/run_phreeqc_analysis.R's
  # "USER-FRIENDLY AUTOMATION LAYER" and data/raw/phreeqc/*.csv (each
  # created automatically, header-only, on first use).
  if (isTRUE(RUN_ANALYSIS$phreeqc_mixing)) {
    .st <- Sys.time()
    tryCatch({ run_phreeqc_mixing_from_config(con); .log_stage("PHREEQC: mixing (config)", .st) },
             error = function(e) { message("[ERROR] [PHREEQC] mixing config run failed: ", conditionMessage(e)); .log_stage("PHREEQC: mixing (config)", .st, "FAILED", conditionMessage(e)) })
  } else {
    message("[PHREEQC] Mixing config skipped (RUN_ANALYSIS$phreeqc_mixing = FALSE). Define runs in data/raw/phreeqc/mixing_config.csv.")
  }

  if (isTRUE(RUN_ANALYSIS$phreeqc_inverse)) {
    .st <- Sys.time()
    tryCatch({ run_phreeqc_inverse_from_config(con); .log_stage("PHREEQC: inverse (config)", .st) },
             error = function(e) { message("[ERROR] [PHREEQC] inverse config run failed: ", conditionMessage(e)); .log_stage("PHREEQC: inverse (config)", .st, "FAILED", conditionMessage(e)) })
  } else {
    message("[PHREEQC] Inverse-model config skipped (RUN_ANALYSIS$phreeqc_inverse = FALSE). Define runs in data/raw/phreeqc/inverse_config.csv.")
  }

  if (isTRUE(RUN_ANALYSIS$phreeqc_reaction_path)) {
    .st <- Sys.time()
    tryCatch({ run_phreeqc_reaction_path_from_config(con); .log_stage("PHREEQC: reaction path (config)", .st) },
             error = function(e) { message("[ERROR] [PHREEQC] reaction-path config run failed: ", conditionMessage(e)); .log_stage("PHREEQC: reaction path (config)", .st, "FAILED", conditionMessage(e)) })
  } else {
    message("[PHREEQC] Reaction-path config skipped (RUN_ANALYSIS$phreeqc_reaction_path = FALSE). Define runs in data/raw/phreeqc/reaction_path_config.csv.")
  }

  if (isTRUE(RUN_ANALYSIS$phreeqc_gas_phase)) {
    .st <- Sys.time()
    tryCatch({ run_phreeqc_gas_phase_from_config(con); .log_stage("PHREEQC: gas phase (config)", .st) },
             error = function(e) { message("[ERROR] [PHREEQC] gas-phase config run failed: ", conditionMessage(e)); .log_stage("PHREEQC: gas phase (config)", .st, "FAILED", conditionMessage(e)) })
  } else {
    message("[PHREEQC] Gas-phase config skipped (RUN_ANALYSIS$phreeqc_gas_phase = FALSE). Define runs in data/raw/phreeqc/gas_phase_config.csv.")
  }

} else {
  message("[PHREEQC] Skipping entirely (RUN_ANALYSIS$phreeqc = FALSE).")
  message("  To enable: RUN_ANALYSIS <- list(phreeqc = TRUE, phreeqc_mixing = TRUE, phreeqc_inverse = TRUE, phreeqc_gas_phase = TRUE)")
  message("  before sourcing this file. Mixing/inverse/gas-phase runs are defined in data/raw/phreeqc/*.csv (auto-created, header-only, on first use) -- toggle individual rows with their own 'enabled' column, no code editing needed.")
  .log_stage("PHREEQC", .phreeqc_stage_start, status = "SKIPPED (RUN_ANALYSIS$phreeqc = FALSE)")
}

run_step(RUN_ANALYSIS$facies_clusters, "HYDROCHEMICAL FACIES CLUSTERING (PERSISTED)", {
  # Persists cluster_hydrochemical_facies.R's result (previously
  # in-memory/console-only) into Facies_Cluster_Runs /
  # Facies_Cluster_Assignments, so a run's method/k/agreement
  # metadata and per-sample labels survive between sessions and can
  # be exported to the GeoPackage (facies_clusters layer) for ArcGIS
  # overlay against digitized fault traces once those exist. Opt-in
  # (not run by default) since clustering choices are meant to be
  # reviewed, not silently regenerated on every pipeline run.
  source("scripts/analysis/cluster_hydrochemical_facies.R")
  source("scripts/analysis/register_facies_clusters.R")
  .fc <- run_facies_clustering(con)
  register_facies_clusters(con, .fc)
})

run_step(RUN_ANALYSIS$aquifer_classification, "AQUIFER TYPE CLASSIFICATION (BAROMETRIC EFFICIENCY)", {
  # Labels Wells.aquifer_type (confined/unconfined/semi-confined_leaky)
  # from each well's own real barometric-efficiency result -- never
  # guessed for a well with no real BE evidence. Thresholds grounded
  # in White (1968)'s own real BE range for confined vents at this
  # site (0.2-1.18). See scripts/analysis/barometric_efficiency.R.
  source("scripts/analysis/barometric_efficiency.R")
  .be <- run_barometric_efficiency(con, min_days = 60)
  classify_aquifer_type(con, .be)
})

run_step(RUN_ANALYSIS$diagnostic_figures, "STATISTICAL DIAGNOSTIC FIGURES (FACIES/MIXING/SI, RE-SAVED FROM CURRENT DATA)", {
  # Regenerates every figure built in the facies-diagnostics and
  # mixing/SI-distribution workstreams directly from whatever the
  # database currently contains -- no manual console steps required.
  # Each PNG is overwritten in place under output/figures/{facies,
  # phreeqc,statistics}/. Opt-in (not run by default) since these are
  # exploratory/poster figures, not a required pipeline product.
  source("scripts/analysis/cluster_hydrochemical_facies.R")
  source("scripts/analysis/build_facies_diagnostic_plots.R")
  .fc_diag <- run_facies_clustering(con)
  plot_facies_dendrogram(.fc_diag)
  plot_facies_silhouette_diagnostic(.fc_diag)
  plot_facies_agreement_heatmap(.fc_diag)
  plot_facies_alluvial(.fc_diag)
  plot_facies_ion_raincloud(.fc_diag)

  source("scripts/analysis/build_mixing_and_distribution_plots.R")
  plot_mixing_fraction_distribution(con)
  plot_si_distribution_by_group(con)
})

run_step(RUN_ANALYSIS$facies_rf_importance, "RANDOM-FOREST FACIES VARIABLE IMPORTANCE", {
  # Which of the 7 core major ions (Na/K/Ca/Mg/Cl/SO4/Alkalinity) most
  # separates the already-persisted facies clusters -- an independent,
  # non-distance-based cross-check on the PCA-loading-based reading
  # already given in prose. Uses `ranger` (already installed/used
  # elsewhere in this project's sampling-frequency workstream).
  source("scripts/analysis/cluster_hydrochemical_facies.R")
  source("scripts/analysis/facies_random_forest.R")
  .fc_rf <- run_facies_clustering(con)
  run_facies_random_forest(.fc_rf)
})

run_step(RUN_ANALYSIS$well_production_history, "WELL PRODUCTION/INJECTION HISTORY (FROM WELLS.NOTES)", {
  # Extracts structured production/injection-well operating snapshots
  # (flow, enthalpy/wellhead temperature, wellhead pressure) from the
  # NDEP TFT Compliance Report "Table 2: Well Summary During Tracer
  # Flow Testing" entries already transcribed as free text into
  # Wells.notes (AGENTS.md Session 42/43 addenda) -- no new document is
  # read here, this is a structured distillation of existing data.
  # Mirrors Injection_Operating_History's long-format shape. See
  # scripts/ingest/extract_well_production_history.R and
  # database/schema/21_well_production_history_schema.R.
  source("scripts/ingest/extract_well_production_history.R")
  extract_well_production_history(con)
})


# ============================================================
# TIMESERIES ALIGNMENT (R-BASED)
# ============================================================

section_banner("TIMESERIES ALIGNMENT (R)")

message("\n[ALIGN] Building temperature-flow relationships")

start_time <- Sys.time()
build_temp_flow(con)
message("[ALIGN] temp_flow completed in ",
        round(difftime(Sys.time(), start_time, units = "secs"), 1), " sec")

message("\n[ALIGN] Building sample-flow relationships")

start_time <- Sys.time()
build_sample_flow(con)
message("[ALIGN] sample_flow completed in ",
        round(difftime(Sys.time(), start_time, units = "secs"), 1), " sec")

message("\n[ALIGN] Building sample hydrochem flux")

start_time <- Sys.time()
build_sample_flux(con)
message("[ALIGN] sample_flux completed in ",
        round(difftime(Sys.time(), start_time, units = "secs"), 1), " sec")


# ============================================================
# ✅ PROCESSING STAGE (PHASE 2: FLOW-DEPENDENT VIEWS)
# ============================================================

section_banner("PROCESSING STAGE (FLOW-DEPENDENT)")

# ------------------------------------------------------------
# ✅ NOW rebuild ONLY the view(s) that depend on alignment
# ------------------------------------------------------------

if (dbExistsTable(con, "sample_flow")) {
  
  message("[PROCESS] Creating vw_sample_with_flow (post-alignment)")
  
  dbExecute(con, "DROP VIEW IF EXISTS vw_sample_with_flow")
  
  dbExecute(con, "
    CREATE VIEW vw_sample_with_flow AS
    SELECT * FROM sample_flow
  ")
  
  message("✅ vw_sample_with_flow ready")
  
} else {
  stop("sample_flow missing — cannot build vw_sample_with_flow")
}

# ============================================================
# HYDRAULIC GRADIENTS
# ============================================================

message("\n[PROCESS] Computing hydraulic gradients")
obs_count <- dbGetQuery(con, "
  SELECT COUNT(*) n FROM Water_Level_Observations
")$n

grad_count <- if (dbExistsTable(con, "Hydraulic_Gradients")) {
  dbGetQuery(con, "SELECT COUNT(*) n FROM Hydraulic_Gradients")$n
} else {
  0
}

if (grad_count == 0 || grad_count < obs_count) {
  
  message("[PROCESS] Recomputing gradients (new data detected)")
  
  grad <- calc_gradients(con)
  
  dbWriteTable(
    con,
    "Hydraulic_Gradients",
    grad,
    overwrite = TRUE
  )
  
  dbExecute(con, "
CREATE INDEX IF NOT EXISTS idx_grad_time
ON Hydraulic_Gradients(timestamp)
")
  
  dbExecute(con, "
CREATE INDEX IF NOT EXISTS idx_grad_wells
ON Hydraulic_Gradients(well_id_1, well_id_2)
")
  
  dbExecute(con, "
CREATE VIEW IF NOT EXISTS vw_hydraulic_gradients AS
SELECT * FROM Hydraulic_Gradients
")
  
} else {
  
  message("[PROCESS] Gradients up-to-date — skipping")
  
  grad <- dbReadTable(con, "Hydraulic_Gradients")
}

dbExecute(con, "
CREATE VIEW IF NOT EXISTS vw_hydraulic_gradients AS
SELECT * FROM Hydraulic_Gradients
")

message("  → Stored ", nrow(grad), " gradient vectors")

# ============================================================
# ADVANCED ANALYSIS PRODUCTS
# ============================================================

section_banner("ADVANCED ANALYSIS PRODUCTS")

#' Mirrors run_step()'s warning/error handling for the derived-analysis
#' stage: clear [WARNING]/[ERROR] tags, continues on failure, and
#' records outcome + elapsed time into .STAGE_LOG for the end-of-run
#' PIPELINE SUMMARY.
run_analysis_step <- function(name, expr) {
  message("\n[ANALYSIS] ---- ", name, " ----")
  start_time <- Sys.time()
  stage_label <- paste0("ANALYSIS: ", name)
  n_warnings <- 0L

  result <- tryCatch({
    withCallingHandlers({
      force(expr)
      NULL
    }, warning = function(w) {
      n_warnings <<- n_warnings + 1L
      message("  [WARNING] ", name, ": ", conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  }, error = function(e) e)

  elapsed <- round(as.numeric(difftime(Sys.time(), start_time, units = "secs")), 1)

  if (inherits(result, "error")) {
    message("[ERROR] ", name, " failed after ", elapsed, " sec: ", conditionMessage(result))
    .log_stage(stage_label, start_time, status = "FAILED", note = conditionMessage(result))
  } else {
    warn_note <- if (n_warnings > 0) paste0(n_warnings, " warning(s)") else NA_character_
    message("[ANALYSIS] Completed ", name, " (", elapsed, " sec)",
            if (n_warnings > 0) paste0(" -- ", n_warnings, " warning(s), see above") else "")
    .log_stage(stage_label, start_time, status = "OK", note = warn_note)
  }
}

run_analysis_step("Gradient Vector Products", {
  build_gradient_products(con)
})

run_analysis_step("Temperature + Gradient Link", {
  build_temp_gradient_links(con)
})

run_analysis_step("Isotope Pairs", {
  build_isotope_pairs(con)
})

run_analysis_step("Integrated Analysis Products", {
  build_analysis_products(con)
})

# ============================================================
# QA / QC STAGE
# ============================================================

section_banner("QA / QC STAGE")

message("\n[QC] Validating database relationships")
validate_database(con)

message("\n[QC] Running integrity checks")
run_qc_checks(con)

message("\n[QC] Running conductivity-specific checks")
run_conductivity_qc_checks(con)

message("\n[QC] Building QC views")
create_qc_views(con)

message("\n[QC] Auditing duplicate samples")
audit_sample_duplicates(con)

dbExecute(con, "
CREATE INDEX IF NOT EXISTS idx_qc_created_at
ON QC_Issues(created_at)
")

dbExecute(con, "
CREATE INDEX IF NOT EXISTS idx_qc_time_type
ON QC_Issues(created_at, issue_type)
")

# ============================================================
# QC REPORT GENERATION STAGE
# ============================================================

section_banner("REPORT GENERATION")

# ------------------------------------------------------------
# ✅ Define root-relative output (pipeline is in scripts/)
# ------------------------------------------------------------
report_dir <- file.path("output", "reports", MODE)
dir.create(report_dir, recursive = TRUE, showWarnings = FALSE)

# ------------------------------------------------------------
# ✅ Create timestamp for versioning
# ------------------------------------------------------------
timestamp <- format(Sys.time(), "%Y%m%d_%H%M%S")

# ------------------------------------------------------------
# ✅ Build versioned filename
# ------------------------------------------------------------
report_filename <- paste0("pipeline_report_", MODE, "_", timestamp, ".html")
# rmarkdown::render() intermittently reports the output directory as
# missing when output_file itself contains a directory path, even
# right after dir.create() succeeds -- pass output_dir + a bare
# filename separately instead. report_output (full path) is kept
# for the later file.copy() to pipeline_report_latest.html.
report_output <- file.path(report_dir, report_filename)

message("[REPORT] Rendering pipeline report")

# ------------------------------------------------------------
# ✅ Render report
# ------------------------------------------------------------
tryCatch({
  
  rmarkdown::render(
    input = file.path("scripts", "pipeline_report.Rmd"),  # relative to project root, where the whole script runs from after the top-of-file wd fixup -- was "../reports/pipeline_report.Rmd", which (a) escaped the project root entirely (blocked by the sandbox) and (b) pointed at a nonexistent top-level reports/ dir
    output_file = report_filename,
    output_dir = normalizePath(report_dir),
    params = list(
      db_path = DB_PATH,
      run_time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
      mode = MODE
    ),
    envir = new.env(parent = globalenv()),   # ✅ clean environment
    quiet = TRUE
  )
  
  # ----------------------------------------------------------
  # ✅ Also create "latest" symlink / copy
  # ----------------------------------------------------------
  latest_path <- file.path(report_dir, "pipeline_report_latest.html")
  file.copy(report_output, latest_path, overwrite = TRUE)
  
  message("✅ Report generated: ", normalizePath(report_output))
  
}, error = function(e) {
  warning("[REPORT] Failed to render report: ", e$message)
})


# ============================================================
# EXPORT STAGE
# ============================================================

section_banner("EXPORT STAGE")

message("\n[EXPORT] Computing data availability across all sources")
# Read-only reporting: which sources have data, over what date range.
# Always runs (not gated by RUN_INGEST) since it just reflects whatever
# is currently in the database. See scripts/analysis/data_availability.R.
source("scripts/analysis/data_availability.R")
build_data_availability_outputs(con)

# 2026-09-27: folds the GRC 2026 poster's own chloride mass-balance
# calculation (Q_TW = (Cl-flux_SBBV - Cl-flux_SBRR) / 820 mg/L) into a
# real, reproducible pipeline step, per website/results.Rmd's own
# explicit note that this had never been re-run as a script against
# the live database. Read-only reporting (like data_availability
# above) -- always runs, not gated by RUN_INGEST/RUN_ANALYSIS, since
# it just reflects whatever real paired sample_flow+Lab_Analyses rows
# currently exist. See scripts/analysis/chloride_mass_balance.R.
source("scripts/analysis/chloride_mass_balance.R")
build_chloride_mass_balance_report(con)

# 2026-09-30: real chemistry-by-sampling-port summary (Galena 1/2/3,
# SB2/3, SBHR), same always-on read-only reporting posture as the two
# steps above -- see scripts/analysis/port_chemistry_summary.R.
source("scripts/analysis/port_chemistry_summary.R")
build_port_chemistry_report(con)

# Real field calibration/reference checks for the conductivity and
# temperature loggers (e.g. a handheld thermometer or lab conductivity
# reading taken during a data-pull field visit), auto-detected from
# Field_Measurements -- always-on, no RUN_INGEST/RUN_ANALYSIS flag,
# same posture as the data-availability report above (pure
# derivation from already-ingested data, not new raw ingestion).
# See scripts/analysis/logger_calibration_checks.R. Added 2026-09-26.
source("scripts/analysis/logger_calibration_checks.R")
build_logger_calibration_checks(con)

message("\n[EXPORT] Creating GIS views")
create_gis_views(con)

message("\n[EXPORT] Writing GeoPackage")
export_geopackage(con, mode = MODE)

run_step(RUN_ANALYSIS$tir_polygons, "THERMAL-INFRARED THRESHOLD POLYGONS", {
  source("scripts/analysis/thermal_threshold_polygons.R")
  run_tir_polygons(con)
})

run_step(RUN_ANALYSIS$leapfrog_export, "LEAPFROG WELL EXPORT", {
  # Optional, separate export of well collar/survey/completion-interval
  # data in Leapfrog's standard CSV format (UTM Zone 11N meters) --
  # never replaces or slows down the GeoPackage export above. See
  # scripts/leapfrog/export_leapfrog.R and README.md's "Planned: Leapfrog
  # 3D geologic model export" section for the full design and open
  # items (Fault_Traces/Alteration_Zones still structure-only, no real
  # digitized data yet).
  source("scripts/ingest/ingest_collar_plate3_locations.R")
  ingest_collar_plate3_locations(con)
  source("scripts/ingest/register_sbw0003_and_boyd_fix.R")
  register_sbw0003_and_boyd_fix(con)
  source("scripts/ingest/link_collar_logs_to_wells.R")
  link_collar_logs_to_wells(con)
  source("scripts/ingest/fill_well_collar_from_locations_3dep.R")
  fill_well_collar_from_locations_3dep(con)
  # 2026-11-08: USGS GS holes reconciled with White (1964, 1968): stated depths/altitudes, GS-6 position, Skalbeck GS-6 split
  source("scripts/ingest/apply_white_gs_hole_corrections.R")
  apply_white_gs_hole_corrections(con)
  # 2026-11-08: Trans Sierra Water logs (Sec 27) as unconfirmed candidates for the Bianco well
  source("scripts/ingest/register_trans_sierra_leads.R")
  register_trans_sierra_leads(con)
  source("scripts/leapfrog/dem_helpers.R")
  refresh_dem_elevations(con)
  source("scripts/leapfrog/export_leapfrog.R")
  export_leapfrog_wells(con)
  export_leapfrog_geophysical_horizons(con)
  export_leapfrog_geophysical_lithology(con)
  export_leapfrog_geophysical_grid_surfaces(con)
  # 2026-10-29: chemistry (Cl, Na, SO4, B, temperature) at screen depth and water levels as Leapfrog interval/point tables
  source("scripts/leapfrog/export_leapfrog_chemistry.R")
  export_leapfrog_chemistry_intervals(con)
  source("scripts/leapfrog/export_leapfrog_structure.R")
  export_leapfrog_structure_all(con)
  # 2026-11-08: drill holes drawn on White (1968) Plate 2 (collar/bottom elevations from the section, stated depths as checks)
  source("scripts/leapfrog/export_leapfrog_white_plate2.R")
  export_leapfrog_white_plate2(con)
})

# ============================================================
# WEBSITE EXPORT
# ============================================================

# 2026-09-06: docs/data/*.csv (read by the Rmd chunks below at render
# time) live inside the same output_dir that rmarkdown::render_site()
# actively cleans on every call -- any file under docs/ with no
# corresponding source in website/ gets deleted as "orphaned" the
# moment render_site() runs, even mid-pipeline. Wrapped in a function
# and called both immediately before AND immediately after
# build_website() below so the charts render against real data *and*
# the CSVs still exist afterward for direct download / the next run.
export_website_data_files <- function(con) {
  # output/ is gitignored (rebuildable scratch space), but docs/ is
  # the published GitHub Pages root -- any figure a website page
  # embeds has to live under docs/, or it 404s on the live site even
  # though it renders fine locally. Copy figures referenced by the
  # website out of output/figures/ into docs/figures/ here.
  dir.create("docs/figures", recursive = TRUE, showWarnings = FALSE)
  if (file.exists("output/figures/data_availability_timeline.png")) {
    file.copy("output/figures/data_availability_timeline.png",
               "docs/figures/data_availability_timeline.png", overwrite = TRUE)
  }
  message("\n[EXPORT] Writing website CSV outputs")
  
  dir.create("docs/data", recursive = TRUE, showWarnings = FALSE)
  
  write.csv(
    dbGetQuery(con, "
      SELECT timestamp, data_source, measurements_inserted
      FROM Ingest_Run_Log
      ORDER BY timestamp
    "),
    "docs/data/ingest_log.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT logger_id, timestamp, temperature
      FROM Temperature_Observations
    "),
    "docs/data/temp_sample.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT 
        w.well_id,
        w.well_name,
        w.ndwr_site_id,
        w.well_role,
        w.latitude,
        w.longitude,
        w.mid_screen_depth,
        w.total_depth,
        w.basin_name,
        CASE WHEN EXISTS (
          SELECT 1 FROM Well_Work_Events e WHERE e.well_id = w.well_id AND e.work_type = 'abandonment'
        ) THEN 'plugged_abandoned' ELSE w.well_role END AS display_status
      FROM Wells w
      WHERE w.latitude IS NOT NULL AND w.longitude IS NOT NULL
    "),
    "docs/data/well_sample.csv",
    row.names = FALSE
  )

  # Session 25 (2026-09-12): per-sample major-ion chemistry and
  # PHREEQC-derived geothermometer estimates, joined to site_type --
  # previously nothing beyond aggregate counts (chem_summary.csv) was
  # exported for the website, so no per-sample chemistry/geothermometer
  # plot was possible. Long format (one row per sample x analyte) so
  # a website chart can facet/group freely without a fixed column set.
  write.csv(
    dbGetQuery(con, "
      SELECT mi.sample_id, l.name AS location_name, l.site_type, mi.analyte, mi.value, mi.units
      FROM vw_major_ions mi
      LEFT JOIN Locations l ON mi.location_id = l.location_id
    "),
    "docs/data/chem_by_site.csv",
    row.names = FALSE
  )

  # Na/K (activity-based) and quartz/chalcedony (temperature-sweep,
  # zero-SI-crossing) geothermometer estimates, restricted to samples
  # with a measured discharge temperature > 50C -- this method is only
  # physically meaningful for genuinely thermal water (see AGENTS.md
  # session 15: applying it to dilute, cold background samples gives
  # nonsensical 300+C results). Currently ~8 real thermal samples.
  if (exists("calculate_activity_geothermometers")) {
    geo_temps <- dbGetQuery(con, "SELECT sample_id, value AS measured_temp_c FROM PHREEQC_Results WHERE parameter = 'temp'")
    nak <- tryCatch(calculate_activity_geothermometers(con), error = function(e) NULL)
    if (!is.null(nak) && nrow(nak) > 0) {
      nak_thermal <- nak |>
        dplyr::left_join(geo_temps, by = "sample_id") |>
        dplyr::filter(!is.na(measured_temp_c), measured_temp_c > 50)

      sweep <- dbGetQuery(con, "SELECT sample_id, temperature_C, parameter, value FROM PHREEQC_Temp_Sweep WHERE parameter IN ('SI_Quartz','SI_Chalcedony')")
      .interp_zero_crossing <- function(temps, sis) {
        # 2026-09-27: guard against length(temps) < 2 -- seq_len(length(temps)-1)
        # is seq_len(-1) for a single-row/empty group (e.g. a sample with
        # only one PHREEQC_Temp_Sweep step recorded), which errors outright
        # ("argument must be coercible to non-negative integer") instead of
        # just reporting no zero-crossing found. Confirmed this happens on
        # a freshly-rebuilt DEMO database's smaller sample set.
        if (length(temps) < 2) return(NA_real_)
        ord <- order(temps); temps <- temps[ord]; sis <- sis[ord]
        for (i in seq_len(length(temps) - 1)) {
          if (!is.na(sis[i]) && !is.na(sis[i + 1]) && sign(sis[i]) != sign(sis[i + 1])) {
            frac <- sis[i] / (sis[i] - sis[i + 1])
            return(temps[i] + frac * (temps[i + 1] - temps[i]))
          }
        }
        NA_real_
      }
      quartz_t <- sweep |> dplyr::filter(parameter == "SI_Quartz") |>
        dplyr::group_by(sample_id) |>
        dplyr::summarise(T_quartz_C = .interp_zero_crossing(temperature_C, value), .groups = "drop")
      chalcedony_t <- sweep |> dplyr::filter(parameter == "SI_Chalcedony") |>
        dplyr::group_by(sample_id) |>
        dplyr::summarise(T_chalcedony_C = .interp_zero_crossing(temperature_C, value), .groups = "drop")

      geothermo <- nak_thermal |>
        dplyr::left_join(quartz_t, by = "sample_id") |>
        dplyr::left_join(chalcedony_t, by = "sample_id")

      write.csv(geothermo, "docs/data/geothermometer_by_site.csv", row.names = FALSE)
    }
  }

  # Production well -> port -> injection well link tables, for the
  # website's ggalluvial diagram (link counts only -- see that chunk's
  # own caption for why real kg/s flow values aren't shown).
  if (dbExistsTable(con, "vw_production_to_port")) {
    write.csv(dbGetQuery(con, "SELECT * FROM vw_production_to_port"), "docs/data/production_to_port.csv", row.names = FALSE)
  }
  if (dbExistsTable(con, "vw_port_to_injection")) {
    write.csv(dbGetQuery(con, "SELECT * FROM vw_port_to_injection"), "docs/data/port_to_injection.csv", row.names = FALSE)
  }

  
  # 2026-09-05 (session 11): the website leaflet maps previously showed
  # only Wells with a bare "Well: <id>" popup, and had no springs/seeps/
  # other Locations layer at all. This adds real names + site types for
  # both, so data.Rmd/results.Rmd can render meaningful labels.
  write.csv(
    dbGetQuery(con, "
      SELECT
        location_id,
        name,
        external_station_code,
        site_type,
        latitude,
        longitude
      FROM Locations
      WHERE latitude IS NOT NULL AND longitude IS NOT NULL
    "),
    "docs/data/locations_sample.csv",
    row.names = FALSE
  )
  
  # 2026-09-06: leaflet maps on data.Rmd/results.Rmd previously showed only
  # Wells and springs/seeps Locations -- no way to see where the temperature
  # or conductivity loggers themselves physically sit, including whether any
  # are co-located (e.g. SBRR has both a temperature and a conductivity
  # logger at the same coordinate). These two exports make that visible.
  write.csv(
    dbGetQuery(con, "
      SELECT t.logger_id, t.logger_name, t.status, l.latitude, l.longitude, l.name AS location_name
      FROM Temperature_Loggers t
      JOIN Locations l ON t.location_id = l.location_id
      WHERE l.latitude IS NOT NULL AND l.longitude IS NOT NULL
    "),
    "docs/data/temp_logger_locations.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT c.logger_id, c.logger_name, c.role, c.status, l.latitude, l.longitude, l.name AS location_name
      FROM Conductivity_Loggers c
      JOIN Locations l ON c.location_id = l.location_id
      WHERE l.latitude IS NOT NULL AND l.longitude IS NOT NULL
    "),
    "docs/data/cond_logger_locations.csv",
    row.names = FALSE
  )
  
  tables <- dbListTables(con)
  
  table_counts <- lapply(tables, function(t) {
    n <- tryCatch(
      dbGetQuery(con, paste0("SELECT COUNT(*) n FROM ", t))$n,
      error = function(e) NA
    )
    
    data.frame(
      table = t,
      n_rows = n
    )
  }) %>%
    bind_rows()
  
  write.csv(
    table_counts,
    "docs/data/table_counts.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT data_source as source,
             SUM(measurements_inserted) as n
      FROM Ingest_Run_Log
      GROUP BY data_source
    "),
    "docs/data/source_summary.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT 
        DATE(timestamp, 'unixepoch') as date,
        COUNT(*) as n
      FROM Temperature_Observations
      GROUP BY date
    "),
    "docs/data/temp_density.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT 
        COUNT(DISTINCT sample_id) as samples,
        COUNT(*) as analyses
      FROM Lab_Analyses
    "),
    "docs/data/chem_summary.csv",
    row.names = FALSE
  )
  
  write.csv(
    dbGetQuery(con, "
      SELECT 
        logger_id,
        COUNT(*) as observations,
        MIN(timestamp) as start_time,
        MAX(timestamp) as end_time
      FROM Temperature_Observations
      GROUP BY logger_id
    "),
    "docs/data/logger_summary.csv",
    row.names = FALSE
  )
  
  dir.create("output/qc", recursive = TRUE, showWarnings = FALSE)
  
  write.csv(
    dbReadTable(con, "QC_Issues"),
    "output/qc/qc_issues_full.csv",
    row.names = FALSE
  )

  # 2026-09-27: qc_summary.csv used to be written directly into
  # docs/data/ by scripts/qc/qc_data_integrity_checks.R, one-shot,
  # during the earlier QC stage -- so it never got the same
  # before-AND-after-build_website() protection every other file in
  # this function has, and render_site()'s cleanup deleted it with
  # nothing to rewrite it afterward (flagged since Session 12,
  # confirmed still true as of Session 35). qc_data_integrity_checks.R
  # now writes it to a stable canonical location instead
  # (data/derived/qc/qc_summary.csv); this just copies it into
  # docs/data/ on both of this function's own call sites, same as
  # everything else here.
  if (file.exists("data/derived/qc/qc_summary.csv")) {
    file.copy("data/derived/qc/qc_summary.csv", "docs/data/qc_summary.csv", overwrite = TRUE)
  } else {
    message("[EXPORT] data/derived/qc/qc_summary.csv not found yet -- skipping qc_summary.csv (run the QC stage first).")
  }

  # 2026-09-27: same before/after protection for the new chloride
  # mass-balance report (scripts/analysis/chloride_mass_balance.R) --
  # website/results.Rmd reads this to report the poster's own
  # calculation live instead of a hardcoded snapshot.
  if (file.exists("data/derived/chloride_mass_balance/chloride_mass_balance.csv")) {
    file.copy("data/derived/chloride_mass_balance/chloride_mass_balance.csv",
              "docs/data/chloride_mass_balance.csv", overwrite = TRUE)
  } else {
    message("[EXPORT] chloride_mass_balance.csv not found yet -- skipping (run the EXPORT stage first).")
  }
}

export_website_data_files(con)

# ============================================================
# WEBSITE BUILD STAGE
# ============================================================

section_banner("WEBSITE BUILD")

build_website <- function() {
  
  if (!dir.exists("website")) {
    stop("[WEBSITE] website directory not found")
  }
  
  dir.create("docs", showWarnings = FALSE)
  
  # 2026-09-06: docs/literature/ (user-maintained source PDFs, never
  # regenerated from anything) suffered the exact same render_site()
  # cleanup bug already documented above for docs/data/ and docs/figures/
  # -- since it has no counterpart file in website/'s own input tree,
  # render_site() deleted the whole folder mid-render, permanently losing
  # ~15 untracked reference PDFs the one time this ran without this
  # guard. Unlike data/figures, there is no database or output/ copy to
  # regenerate literature PDFs from, so this backs the folder up to a
  # temp directory beforehand and restores it verbatim afterward --
  # deliberately living inside build_website() itself (not just in the
  # RUN_INGEST-gated caller below) so this protection applies no matter
  # how/where this function gets called from.
  lit_dir <- "docs/literature"
  lit_backup <- NULL
  if (dir.exists(lit_dir)) {
    lit_backup_parent <- file.path(tempdir(), paste0("docs_literature_backup_", format(Sys.time(), "%Y%m%d%H%M%S")))
    dir.create(lit_backup_parent, recursive = TRUE, showWarnings = FALSE)
    file.copy(lit_dir, lit_backup_parent, recursive = TRUE)
    lit_backup <- file.path(lit_backup_parent, "literature")
  }

  # 2026-09-27: docs/literature/ was the only render_site()-cleanup
  # casualty this project protected against with a full backup/restore
  # -- but a real incident this session (a bare rmarkdown::render_site()
  # call, made while testing outside this wrapper) deleted 47 OTHER
  # tracked docs/ files render_site() has no counterpart for in
  # website's own input tree: docs/site_libs/ (leaflet/plotly/
  # crosstalk JS bundles rmarkdown normally re-bundles itself, but did
  # not that time), several docs/figures/*.png (reference figures
  # embedded by notebooks, not the website pages themselves),
  # docs/outreach/, docs/action_items_for_user.md, and the knitr
  # *_files/figure-html/ folders. All 47 were tracked in git and
  # recoverable via `git checkout --`; an UNtracked file (like
  # docs/literature/ itself) would have been lost for good. Rather
  # than keep enumerating individually-protected subpaths one at a
  # time as each new gap gets discovered, this backs up everything
  # under docs/ EXCEPT docs/literature/ (already handled above, and
  # excluded here purely to avoid a second ~500MB copy every call) and
  # restores any file render_site() removed but did not itself
  # regenerate. This is a "fill the gaps" restore only -- anything
  # render_site() DOES correctly rebuild (the page .html files,
  # styles.css, the site_libs/ bundles it re-copies fresh every
  # render) is left as the newly-rendered version, never overwritten
  # by the stale backup.
  docs_rest_backup <- NULL
  if (dir.exists("docs")) {
    docs_rest_backup_parent <- file.path(tempdir(), paste0("docs_rest_backup_", format(Sys.time(), "%Y%m%d%H%M%S")))
    docs_rest_backup <- file.path(docs_rest_backup_parent, "docs_rest")
    dir.create(docs_rest_backup, recursive = TRUE, showWarnings = FALSE)
    docs_rest_entries <- setdiff(list.files("docs", full.names = FALSE), "literature")
    for (docs_rest_entry in docs_rest_entries) {
      file.copy(file.path("docs", docs_rest_entry), docs_rest_backup, recursive = TRUE)
    }
  }
  
  message("[WEBSITE] Rendering site from 'website/' -> 'docs/'")
  
  start_time <- Sys.time()
  
  tryCatch({
    
    rmarkdown::render_site("website")
    
    elapsed <- round(difftime(Sys.time(), start_time, units = "secs"), 1)
    
    message("Website built successfully (", elapsed, " sec)")
    
  }, error = function(e) {
    warning("[WEBSITE] Build failed: ", e$message)
  })
  
  # Restore docs/literature/ if render_site() swept it (it always does,
  # since nothing in website/ references it) -- see comment above.
  if (!is.null(lit_backup)) {
    dir.create(lit_dir, recursive = TRUE, showWarnings = FALSE)
    file.copy(list.files(lit_backup, full.names = TRUE), lit_dir, recursive = TRUE, overwrite = TRUE)
  }

  # Fill any docs/ gap render_site() left behind (see backup comment
  # above) -- only restores a file if it is currently MISSING, never
  # overwrites something render_site() successfully rebuilt fresh.
  if (!is.null(docs_rest_backup)) {
    docs_rest_backup_files <- list.files(docs_rest_backup, recursive = TRUE, full.names = FALSE)
    n_docs_restored <- 0L
    for (docs_rel in docs_rest_backup_files) {
      docs_dest <- file.path("docs", docs_rel)
      if (!file.exists(docs_dest)) {
        dir.create(dirname(docs_dest), recursive = TRUE, showWarnings = FALSE)
        file.copy(file.path(docs_rest_backup, docs_rel), docs_dest, overwrite = FALSE)
        n_docs_restored <- n_docs_restored + 1L
      }
    }
    if (n_docs_restored > 0) {
      message("[WEBSITE] Restored ", n_docs_restored, " file(s) under docs/ that render_site() removed but did not regenerate.")
    }
  }

  # 2026-09-27: website/project.Rmd, references.Rmd, and results.Rmd all
  # link to notebooks/<name>.html (e.g. notebooks/06_phreeqc_
  # geochemical_modeling.html, notebooks/07_historical_context_
  # sorey1992.html), but nothing has ever copied the real rendered
  # notebook HTML (output/reports/notebooks/, gitignored) into
  # docs/notebooks/ -- those links have very likely been 404ing on the
  # live GitHub Pages site since they were first added. Same root cause
  # as the docs/literature/ and docs/data/ cleanup bugs above (render_
  # site() deletes anything under docs/ with no counterpart in
  # website/'s own input tree), so this has to run every time, after
  # render_site(), not just once.
  copy_notebook_html_to_docs()
}

#' Copy every rendered notebook HTML (and its PDF sibling, if any) from
#' output/reports/notebooks/ into docs/notebooks/, so website pages that
#' link to notebooks/<name>.html actually resolve on the published
#' GitHub Pages site. Skips gracefully (with a message) if no notebooks
#' have been rendered yet -- never errors the whole website build over
#' this.
copy_notebook_html_to_docs <- function() {
  src_dir <- "output/reports/notebooks"
  dest_dir <- "docs/notebooks"
  if (!dir.exists(src_dir)) {
    message("[WEBSITE] ", src_dir, " does not exist yet -- skipping notebooks/ copy (render a notebook first).")
    return(invisible(NULL))
  }
  files <- list.files(src_dir, pattern = "\\.(html|pdf)$", full.names = TRUE)
  if (length(files) == 0) {
    message("[WEBSITE] No rendered .html/.pdf files found in ", src_dir, " -- skipping notebooks/ copy.")
    return(invisible(NULL))
  }
  dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)
  file.copy(files, dest_dir, overwrite = TRUE)
  message("[WEBSITE] Copied ", length(files), " notebook file(s) into ", dest_dir, ".")
  invisible(NULL)
}

if (BUILD_WEBSITE) {
  build_website()
  # See export_website_data_files()'s definition above for why this
  # runs a second time here: render_site() deletes docs/data/*.csv
  # as part of its own cleanup, so the CSVs need rewriting once more
  # after the build completes, not just before it.
  export_website_data_files(con)
} else {
  message("[WEBSITE] Skipping build")
}

# ============================================================
# CLEANUP
# ============================================================

dbDisconnect(con)


# ============================================================
# PIPELINE SUMMARY
# ============================================================
section_banner("PIPELINE SUMMARY")

if (length(.STAGE_LOG) > 0) {
  .stage_df <- dplyr::bind_rows(.STAGE_LOG)
  for (.i in seq_len(nrow(.stage_df))) {
    .r <- .stage_df[.i, ]
    .flag <- if (identical(.r$status, "FAILED")) " ⚠" else ""
    message(sprintf("  %-45s %8.1fs  [%s]%s", .r$stage, .r$seconds, .r$status, .flag))
  }
  .failed <- .stage_df[.stage_df$status == "FAILED", ]
  if (nrow(.failed) > 0) {
    message("\n[WARNING] ", nrow(.failed), " stage(s) failed this run -- see [ERROR] lines above for details:")
    for (.i in seq_len(nrow(.failed))) message("  - ", .failed$stage[.i], ": ", .failed$note[.i])
  } else {
    message("\nNo stage failures this run.")
  }
} else {
  message("(No stage timing recorded.)")
}

.total_elapsed <- round(as.numeric(difftime(Sys.time(), PIPELINE_START_TIME, units = "secs")), 1)
message(sprintf("\nTotal pipeline runtime: %.1f sec (%.1f min)", .total_elapsed, .total_elapsed / 60))

section_banner("PIPELINE COMPLETE ✅")
