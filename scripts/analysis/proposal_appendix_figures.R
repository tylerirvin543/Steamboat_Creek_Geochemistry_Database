# Figures and tables added to the short thesis proposal (cost-benefit figure and appendix).
# Read-only on the database. Usage:
#   source("scripts/analysis/proposal_appendix_figures.R"); build_proposal_appendix(con)

suppressPackageStartupMessages({library(DBI); library(dplyr); library(ggplot2); library(tidyr)})
source("scripts/analysis/plot_theme.R")
source("scripts/analysis/sampling_cost_model.R")
source("scripts/analysis/historical_well_spring_comparison.R")   # .HIST_SITES, parsers

.out <- "output/figures/manuscript"

# ---- cost versus error ------------------------------------------------------
# Error = mean reconstruction RMSE of the logger conductance record (percent of mean), averaged
# over SBRR and SBGG, from the Monte Carlo with the air-exposure days removed.
build_cost_benefit_figure <- function(con, out = file.path(.out, "cost_benefit_options.png")) {
  source("scripts/analysis/sampling_frequency/06_monte_carlo_air_exclusion.R")
  raw <- get_sc_record(con)
  d <- raw |> filter(is.na(qc_flag))
  LA <- "America/Los_Angeles"; d <- d |> filter(!(site == "SBGG" & timestamp >= as.POSIXct("2026-09-29 00:00", tz = LA) & timestamp < as.POSIXct("2026-10-10 15:54", tz = LA)))
  mc <- bind_rows(run_mc_site(d, "SBRR", freqs = c(7, 14, 30)), run_mc_site(d, "SBGG", freqs = c(7, 14, 30)))
  err <- summ(mc, "final") |> group_by(frequency_days) |>
    summarise(err = mean(pct_mean), err_p95 = mean(pct_p95), .groups = "drop")
  write.csv(err, "data/derived/sampling_frequency/mc_interval_error_7_14_30.csv", row.names = FALSE)
  e <- function(f) err$err[err$frequency_days == f]; p <- function(f) err$err_p95[err$frequency_days == f]

old <- getOption("steamboat.qa_frac"); options(steamboat.qa_frac = 0, steamboat.storm_events = 0); on.exit(options(steamboat.qa_frac = old, steamboat.storm_events = NULL))
  so <- with_sbbv(sampling_options(), 4)
  u <- unit_costs(); weekly <- design_cost(43, 0)$total + 4 * u$sample; weekly_iso <- design_cost(43, 86)$total + 4 * (u$sample + u$isotope)
  pts <- data.frame(
    option = c("A1 monthly", "A2 monthly + isotopes", "B1 biweekly", "B2 biweekly + isotopes", "Weekly", "Weekly + isotopes"),
    cost = c(so$total[1:4], weekly, weekly_iso),
    err = c(e(30), e(30), e(14), e(14), e(7), e(7)),
    err_p95 = c(p(30), p(30), p(14), p(14), p(7), p(7)),
    iso = c("no", "yes", "no", "yes", "no", "yes"),
    role = c("other", "fallback", "other", "proposed", "reference", "reference"))
  write.csv(pts, "data/derived/sampling_frequency/cost_benefit_options.csv", row.names = FALSE)
  g <- ggplot(pts, aes(cost, err)) +
    geom_hline(yintercept = 10, linetype = "dashed", colour = "grey40") +
    annotate("text", x = min(pts$cost), y = 10.4, label = "10 percent target", hjust = 0, size = 3, colour = "grey30") +
    geom_linerange(aes(ymin = err, ymax = err_p95), colour = "grey70") +
    geom_point(aes(shape = iso, fill = role), size = 3.5, colour = "black") +
    ggrepel::geom_text_repel(aes(label = option), size = 3, min.segment.length = 0, nudge_y = -0.6) +
    scale_shape_manual("Isotopes", values = c(no = 21, yes = 24)) +
    scale_fill_manual("Role", values = c(proposed = "#D55E00", fallback = "#E69F00", other = "white", reference = "grey80")) +
    guides(fill = guide_legend(override.aes = list(shape = 21))) +
    labs(x = "Laboratory cost, central estimate (US$)", y = "Reconstruction error (% of mean conductance)",
         title = "Sampling options: cost against error",
         caption = "Points: mean error across SBRR and SBGG, 200 random campaigns; bars extend to the mean 95th percentile. Error is for the conductance\nreconstruction and does not include the chloride calibration. Monthly error rests on about four samples per campaign. Costs include the 7-day window.") +
    theme_steamboat(base_size = 10) + theme(plot.caption = element_text(hjust = 0, size = 7.5))
  ggsave(out, g, width = 7.5, height = 5, dpi = 200, bg = "white"); invisible(pts)
}

# ---- barometric pressure ----------------------------------------------------
build_barometric_figure <- function(con, out = file.path(.out, "barometric_pressure.png")) {
  p <- dbGetQuery(con, "SELECT date, value FROM Weather_Observations WHERE parameter='MSLP' AND station_id='USW00023185'")
  p$t <- as.POSIXct(p$date, tz = "UTC"); p$day <- as.Date(p$t)
  dd <- p |> group_by(day) |> summarise(mslp = mean(value), lo = min(value), hi = max(value), .groups = "drop")
  g <- ggplot(dd, aes(day)) +
    annotate("rect", xmin = as.Date("2026-07-15"), xmax = max(dd$day), ymin = -Inf, ymax = Inf, fill = "#56B4E9", alpha = 0.18) +
    geom_ribbon(aes(ymin = lo, ymax = hi), fill = "grey80") + geom_line(aes(y = mslp), linewidth = 0.3) +
    annotate("text", x = as.Date("2026-07-20"), y = max(dd$hi), label = "conductivity loggers", hjust = 0, vjust = 1, size = 3) +
    labs(x = NULL, y = "Sea-level pressure (hPa)", title = "Barometric pressure, Reno-Tahoe airport, 2025 to 2026",
         caption = "Daily mean (line) and range (band) of hourly values; blue band is the conductivity-logger period. Source: Iowa Environmental Mesonet ASOS archive.") +
    theme_steamboat(base_size = 10) + theme(plot.caption = element_text(hjust = 0, size = 7.5))
  ggsave(out, g, width = 8, height = 3.8, dpi = 200, bg = "white")
}

# ---- earthquakes ------------------------------------------------------------
build_earthquake_figure <- function(con, out = file.path(.out, "earthquake_timeline.png")) {
  q <- dbGetQuery(con, "SELECT event_time, magnitude, dist_to_steamboat_km AS dist FROM Earthquake_Events WHERE magnitude IS NOT NULL")
  q$t <- as.Date(substr(q$event_time, 1, 10))
  g <- ggplot(q, aes(t, dist)) +
    annotate("rect", xmin = as.Date("2026-07-15"), xmax = max(q$t), ymin = -Inf, ymax = Inf, fill = "#56B4E9", alpha = 0.18) +
    geom_point(aes(size = magnitude, colour = magnitude), alpha = 0.7) +
    scale_colour_viridis_c(option = "C", end = 0.9) + scale_size_continuous(range = c(1, 6)) + guides(size = "none") +
    labs(x = NULL, y = "Distance from the field (km)", colour = "Magnitude",
         title = "Earthquakes near Steamboat, 2025 to 2026",
         caption = "USGS catalog (M 1.5 and larger, greater Reno region). Blue band: conductivity-logger period. Few events fall near the field;\nthe nearest occurred before the loggers were installed.") +
    theme_steamboat(base_size = 10) + theme(plot.caption = element_text(hjust = 0, size = 7.5))
  ggsave(out, g, width = 8, height = 3.8, dpi = 200, bg = "white")
}

# ---- chloride/boron by well -------------------------------------------------
build_clb_by_well_figure <- function(con, out = file.path(.out, "clb_by_well.png")) {
  q <- function(a) dbGetQuery(con, sprintf("
    SELECT l.name, COALESCE(se.date, s.collection_time) AS date_raw, la.value AS v
    FROM Lab_Analyses la JOIN Samples s ON la.sample_id=s.sample_id
    LEFT JOIN Sampling_Events se ON s.event_id=se.event_id
    JOIN Locations l ON s.location_id=l.location_id
    WHERE la.analyte='%s' AND l.name IN (%s)", a, .sql_in(.HIST_SITES)))
  cl <- q("Cl") |> rename(cl = v); b <- q("B") |> rename(b = v)
  d <- inner_join(cl, b, by = c("name", "date_raw"), relationship = "many-to-many")
  d$date <- .parse_any_date_hist(d$date_raw); d$site <- .HIST_SHORT_NAMES[d$name]
  d <- d |> filter(!is.na(date), !is.na(cl), !is.na(b), b > 0.2) |> mutate(r = cl / b) |>
    group_by(site) |> filter(n() >= 3) |> ungroup()
  g <- ggplot(d, aes(date, r)) + geom_point(size = 1.1, alpha = 0.7, colour = "#009E73") +
    facet_wrap(~site, scales = "free_y", ncol = 4) +
    labs(x = NULL, y = "Cl/B (mass ratio)", title = "Chloride to boron ratio through time, monitoring wells and springs",
         caption = "Samples with boron above 0.2 mg/L and at least three paired values per site. The ratio is useful only where boron is well above detection.") +
    theme_steamboat(base_size = 9) + theme(plot.caption = element_text(hjust = 0, size = 7.5))
  ggsave(out, g, width = 10, height = 7, dpi = 200, bg = "white")
}

# ---- monitoring-network summary table --------------------------------------
build_network_summary <- function(con, out = "data/derived/proposal_tables/network_summary.csv") {
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  one <- function(sql, par) {
    d <- dbGetQuery(con, sql); d$date <- .parse_any_date_hist(d$date_raw); d <- d[!is.na(d$date), ]
    d |> group_by(name) |> summarise(n = n(), first = min(date), last = max(date), .groups = "drop") |> mutate(parameter = par)
  }
  s <- sprintf("(%s)", .sql_in(.HIST_SITES))
  cl <- one(sprintf("SELECT l.name, COALESCE(se.date,s.collection_time) date_raw FROM Lab_Analyses la JOIN Samples s ON la.sample_id=s.sample_id LEFT JOIN Sampling_Events se ON s.event_id=se.event_id JOIN Locations l ON s.location_id=l.location_id WHERE la.analyte='Cl' AND l.name IN %s", s), "Chloride")
  wl <- one(sprintf("SELECT l.name, wl.timestamp date_raw FROM Water_Level_Observations wl JOIN Wells w ON wl.well_id=w.well_id JOIN Locations l ON w.location_id=l.location_id WHERE l.name IN %s", s), "Water level")
  tp <- one(sprintf("SELECT l.name, COALESCE(se.date,s.collection_time) date_raw FROM Field_Measurements fm JOIN Samples s ON fm.sample_id=s.sample_id LEFT JOIN Sampling_Events se ON s.event_id=se.event_id JOIN Locations l ON s.location_id=l.location_id WHERE fm.parameter='temperature' AND l.name IN %s", s), "Temperature")
  t <- bind_rows(cl, wl, tp) |> mutate(site = .HIST_SHORT_NAMES[name], range = paste0(format(first, "%Y"), "-", format(last, "%Y"))) |>
    transmute(site, parameter, n, range) |> arrange(site, parameter)
  write.csv(t, out, row.names = FALSE); t
}

build_proposal_appendix <- function(con) {
  build_cost_benefit_figure(con); build_barometric_figure(con); build_earthquake_figure(con)
  build_clb_by_well_figure(con); invisible(build_network_summary(con))
}
