# ============================================================
# apply_well_coordinate_corrections.R
#
# Applies human-reviewed coordinate corrections to existing Wells rows (the Wells counterpart of apply_location_coordinate_corrections.R).
# Input: data/raw/wells/well_coordinate_corrections.csv
#   well_name, latitude, longitude, coordinate_source, coordinate_uncertainty_m, old_latitude, old_longitude, reason
# Guard: a row is applied only while the stored coordinate still equals the recorded old coordinate (within 1 m), so a later manual
# fix is never overwritten; once applied the stored coordinate equals the new one and nothing changes. A rebuild restores the source
# coordinate (for example NBMG's) and this puts the correction back. The old coordinate and the reason stay in Wells.notes.
# Elevations that were themselves taken from the DEM follow the move through refresh_dem_elevations().
# ============================================================
library(DBI)

apply_well_coordinate_corrections <- function(con, csv = "data/raw/wells/well_coordinate_corrections.csv") {
  if (!file.exists(csv)) { message("[WELL CORRECTIONS] no corrections file; nothing to do"); return(invisible(0L)) }
  cr <- utils::read.csv(csv, stringsAsFactors = FALSE)
  hav <- function(la1, lo1, la2, lo2) { r <- 6371000; p <- pi / 180; a <- sin((la2 - la1) * p / 2)^2 + cos(la1 * p) * cos(la2 * p) * sin((lo2 - lo1) * p / 2)^2; 2 * r * asin(sqrt(a)) }
  n <- 0L
  for (i in seq_len(nrow(cr))) {
    x <- cr[i, ]
    cur <- dbGetQuery(con, "SELECT well_id, latitude, longitude FROM Wells WHERE well_name = ?", params = list(x$well_name))
    if (!nrow(cur)) { warning("Well ", x$well_name, " not found; correction skipped"); next }
    if (nrow(cur) > 1) { warning("Well name ", x$well_name, " is not unique; correction skipped"); next }
    if (is.na(cur$latitude) || hav(cur$latitude, cur$longitude, x$latitude, x$longitude) < 1) next
    if (hav(cur$latitude, cur$longitude, x$old_latitude, x$old_longitude) > 1) { warning(x$well_name, ": stored coordinate no longer matches the recorded old value; correction not applied"); next }
    note <- sprintf("[Coordinate corrected: old %.6f, %.6f -> new %.6f, %.6f. %s]", x$old_latitude, x$old_longitude, x$latitude, x$longitude, x$reason)
    dbExecute(con, "UPDATE Wells SET latitude = ?, longitude = ?, coord_key = ?, coordinate_source = ?, coordinate_uncertainty_m = ?, notes = TRIM(COALESCE(notes, '') || ' ' || ?) WHERE well_id = ?",
              params = list(x$latitude, x$longitude, paste0(x$latitude, "_", x$longitude), x$coordinate_source, x$coordinate_uncertainty_m, note, cur$well_id))
    n <- n + 1L
    message(sprintf("[WELL CORRECTIONS] %s moved %.0f m (source: %s, +/-%g m)", x$well_name, hav(x$old_latitude, x$old_longitude, x$latitude, x$longitude), x$coordinate_source, x$coordinate_uncertainty_m))
  }
  # elevations that were taken from the DEM must follow the move, even in a run that does not reach the Leapfrog step
  if (n > 0) { if (!exists("refresh_dem_elevations")) source("scripts/leapfrog/dem_helpers.R"); refresh_dem_elevations(con) }
  invisible(n)
}
