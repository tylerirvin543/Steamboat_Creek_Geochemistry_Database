# Candidate ERT lines for the Lower Sinter Terrace, drawn over the existing
# thermal, fissure, fault and well layers. Read-only on the database.
# Proposed lines are planning geometry only (bearings and lengths are choices
# to be revised with Dr. Kratt and after access is known), not surveyed positions.
#
# Usage: source(this file); build_ert_feasibility_outputs(con)

suppressPackageStartupMessages({
  library(DBI); library(dplyr); library(sf); library(ggplot2)
})

.ert_crs <- 26911

.ert_make_line <- function(x, y, bearing_deg, length_m) {
  # bearing measured clockwise from north; line centred on (x, y)
  b <- bearing_deg * pi / 180
  dx <- sin(b) * length_m / 2; dy <- cos(b) * length_m / 2
  st_linestring(matrix(c(x - dx, x + dx, y - dy, y + dy), ncol = 2))
}

.ert_read_wkt <- function(x) {
  x <- as.data.frame(x)
  x <- x[!is.na(x$geom_wkt), , drop = FALSE]
  if (nrow(x) == 0) return(NULL)
  x$.id <- seq_len(nrow(x))
  g <- st_as_sfc(x$geom_wkt, crs = 4326)
  x$geom_wkt <- NULL
  st_transform(st_sf(x, geometry = g), .ert_crs)
}

build_ert_candidate_lines <- function(con) {
  pts <- dbGetQuery(con, "SELECT name, latitude, longitude FROM Locations
                          WHERE name IN ('SBF_0001','SBW_0001','SBW_0002','SBW_0003','GS-1','South Steamboat Well')
                          AND latitude IS NOT NULL") |>
    st_as_sf(coords = c("longitude", "latitude"), crs = 4326) |>
    st_transform(.ert_crs)
  cm <- st_coordinates(pts)
  xy <- setNames(lapply(seq_len(nrow(cm)), function(i) cm[i, 1:2]), pts$name)
  p <- function(n) xy[[n]]

  faults <- .ert_read_wkt(dbGetQuery(con, "SELECT fault_name, geom_wkt FROM Fault_Traces"))
  # bearing of the nearest fault segment to the fissure zone, used to orient line B
  fb <- NA_real_
  if (!is.null(faults)) {
    sw3 <- st_sfc(st_point(p("SBW_0003")), crs = .ert_crs)
    nf <- faults[which.min(as.numeric(st_distance(faults, sw3))), ]
    seg <- st_coordinates(st_nearest_points(sw3, nf))
    near <- seg[2, 1:2]
    cc <- st_coordinates(nf)[, 1:2, drop = FALSE]
    i <- which.min((cc[, 1] - near[1])^2 + (cc[, 2] - near[2])^2)
    j <- if (i < nrow(cc)) i + 1 else i - 1
    fb <- (atan2(cc[j, 1] - cc[i, 1], cc[j, 2] - cc[i, 2]) * 180 / pi) %% 180
  }
  if (is.na(fb)) fb <- 20
  sw_bearing <- (atan2(p("South Steamboat Well")[1] - p("GS-1")[1],
                       p("South Steamboat Well")[2] - p("GS-1")[2]) * 180 / pi) %% 180

  d <- tibble::tribble(
    ~line_id, ~purpose, ~cx, ~cy, ~bearing_deg, ~length_m, ~spacing_m, ~priority,
    "A", "Repeat of White traverse 19 across GS-1 (direct comparison with 1964 values)",
      p("GS-1")[1], p("GS-1")[2], 90, 320, 5, "high",
    "B", "Cross-strike line over the fissure zone and capped pipe (SBW_0003, SBF_0001/2)",
      p("SBW_0003")[1], p("SBW_0003")[2], (fb + 90) %% 180, 320, 5, "high",
    "C", "Along White's southwest resistivity axis, GS-1 to South Steamboat well",
      mean(c(p("GS-1")[1], p("South Steamboat Well")[1])),
      mean(c(p("GS-1")[2], p("South Steamboat Well")[2])), sw_bearing, 420, 5, "medium",
    "D", "Across the creek corridor at SBW_0001 (seepage to Steamboat Creek)",
      p("SBW_0001")[1], p("SBW_0001")[2], 90, 240, 4, "medium",
    "E", "Resort tank area along the fault trend (separate resort warm ground from geothermal)",
      p("SBW_0002")[1], p("SBW_0002")[2], fb, 240, 4, "low"
  ) |>
    mutate(electrodes = floor(length_m / spacing_m) + 1,
           approx_depth_m = round(length_m / 5),
           bearing_deg = round(bearing_deg))
  geom <- Map(.ert_make_line, d$cx, d$cy, d$bearing_deg, d$length_m)
  st_sf(d, geometry = st_sfc(geom, crs = .ert_crs))
}

build_ert_feasibility_outputs <- function(con,
    out_dir = "output/figures/ert_feasibility",
    data_dir = "data/derived/ert_feasibility") {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  dir.create(data_dir, recursive = TRUE, showWarnings = FALSE)

  lines <- build_ert_candidate_lines(con)
  thermal <- .ert_read_wkt(dbGetQuery(con, "SELECT geom_wkt FROM Thermal_Areas"))
  fiss <- .ert_read_wkt(dbGetQuery(con, "SELECT geom_wkt FROM Fissure_Traces"))
  fault <- .ert_read_wkt(dbGetQuery(con, "SELECT fault_name, geom_wkt FROM Fault_Traces"))
  wells <- dbGetQuery(con, "SELECT name, latitude, longitude FROM Locations
                      WHERE latitude IS NOT NULL AND (name IN ('GS-1','GS-3','GS-4','GS-5','GS-8','GS-2','South Steamboat Well') OR name LIKE 'SBW_%')") |>
    st_as_sf(coords = c("longitude", "latitude"), crs = 4326) |> st_transform(.ert_crs)
  sites <- dbGetQuery(con, "SELECT name, latitude, longitude FROM Locations
                      WHERE name IN ('SBF_0001','SBF_0002','SBS_0001','SBS_0002','SBS_0003','SBRR')") |>
    st_as_sf(coords = c("longitude", "latitude"), crs = 4326) |> st_transform(.ert_crs)

  bb <- st_bbox(st_union(st_buffer(st_union(lines), 120), st_buffer(st_union(wells[wells$name %in% c("GS-1", "South Steamboat Well"), ]), 150)))

  tab <- lines |> st_drop_geometry() |>
    transmute(line_id, purpose, centre_utm_e = round(cx), centre_utm_n = round(cy),
              bearing_deg, length_m, spacing_m, electrodes, approx_depth_m, priority)
  write.csv(tab, file.path(data_dir, "ert_candidate_lines.csv"), row.names = FALSE)
  st_write(lines, file.path(data_dir, "ert_candidate_lines.gpkg"), delete_dsn = TRUE, quiet = TRUE)

  lab <- cbind(lines, st_coordinates(st_centroid(st_geometry(lines)))) |> st_drop_geometry()
  g <- ggplot() +
    {if (!is.null(thermal)) geom_sf(data = thermal, fill = "#d95f02", colour = NA, alpha = 0.55)} +
    {if (!is.null(fiss)) geom_sf(data = fiss, colour = "grey30", linewidth = 0.3)} +
    {if (!is.null(fault)) geom_sf(data = fault, colour = "#7570b3", linewidth = 0.6, linetype = "dashed")} +
    geom_sf(data = lines, colour = "#1b9e77", linewidth = 1.2) +
    geom_sf(data = wells, shape = 21, fill = "white", size = 2) +
    geom_sf(data = sites, shape = 24, fill = "#e7298a", size = 2) +
    geom_text(data = lab, aes(X, Y, label = line_id), nudge_y = 12, fontface = "bold") +
    ggrepel::geom_text_repel(data = cbind(wells, st_coordinates(wells)) |> st_drop_geometry(),
                             aes(X, Y, label = name), size = 2.6, max.overlaps = 30,
                             segment.colour = "grey60") +
    coord_sf(xlim = bb[c("xmin", "xmax")], ylim = bb[c("ymin", "ymax")], datum = .ert_crs) +
    labs(x = "UTM Easting (m, NAD83 zone 11N)", y = "UTM Northing (m)",
         title = "Candidate ERT lines, Lower Sinter Terrace",
         subtitle = "Orange: surface at 30 C or warmer (thermal map). Dashed: mapped faults. Grey: mapped fissures.",
         caption = "Green lines are planning geometry (A-E). Bearings and lengths are placeholders to be set with the survey team and landowner access.") +
    theme_minimal(base_size = 10) +
    theme(plot.caption = element_text(hjust = 0), plot.title.position = "plot")
  ggsave(file.path(out_dir, "ert_candidate_lines_map.png"), g, width = 7.5, height = 8, dpi = 200, bg = "white")
  message("Wrote ", file.path(out_dir, "ert_candidate_lines_map.png"))
  invisible(list(lines = lines, table = tab, plot = g))
}
