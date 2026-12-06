# How far apart are the White (1964) fault traces (traced in ArcGIS) and the Dhakal et al. (2025) fault traces?
#
#   source("scripts/analysis/fault_trace_offset.R"); r <- measure_fault_trace_offsets()
#
# Method: sample each White trace every 10 m; for each sample find the nearest Dhakal trace and the horizontal distance
# to it, and the signed east-west offset to the nearest point on that trace (positive = Dhakal trace lies east of the
# White trace). The same is done from the Dhakal side. Distances are metres in EPSG:26911. Only the part of a trace
# that actually runs beside the other set is summarised (samples within `max_pair_m` of a trace); beyond that the
# traces are not the same feature. Tracing error (hand digitizing from a figure or plate) is not known for either set.
library(sf)

measure_fault_trace_offsets <- function(gdb = "C:/Projects/Steamboat/Steamboat_ArcGIS/Steamboat/Steamboat.gdb",
                                        white_layers = c("White_Faulttraces_concealed", "White_Faulttraces_concealed3", "White_Faulttraces_concealed5"),
                                        dhakal_layer = "Fault_Traces_Dhakal", step_m = 10, max_pair_m = 300,
                                        out_dir = "data/derived/fault_offsets/", fig = "output/figures/thermal_work/fault_trace_offsets.png") {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE); dir.create(dirname(fig), showWarnings = FALSE, recursive = TRUE)
  rd <- function(n) { x <- st_transform(st_zm(st_read(gdb, n, quiet = TRUE)), 26911); x[!st_is_empty(x), ] }
  w <- do.call(rbind, lapply(white_layers, function(n) { x <- rd(n); if (!nrow(x)) NULL else x[, "Name"] }))
  w <- w[order(-as.numeric(st_length(w))), ]; w <- w[1, ]            # the long Steamboat Springs fault zone trace (the other lines are short re-traces)
  w$trace <- ifelse(is.na(w$Name), "White trace", w$Name)
  dk <- rd(dhakal_layer); dk <- dk[!is.na(dk$fault_name), c("fault_name")]; names(dk)[1] <- "trace"
  samp <- function(x) { do.call(rbind, lapply(seq_len(nrow(x)), function(i) { g <- st_cast(st_geometry(x)[i], "MULTILINESTRING"); len <- as.numeric(st_length(g))
    p <- st_line_sample(st_cast(g, "LINESTRING"), density = 1 / step_m); p <- st_cast(p, "POINT"); st_sf(from = x$trace[i], along_m = seq(0, by = step_m, length.out = length(p)), geometry = p) })) }
  nearest <- function(pts, lines) { d <- st_distance(pts, lines); k <- apply(d, 1, which.min); dm <- d[cbind(seq_len(nrow(d)), k)]
    np <- st_nearest_points(pts, st_geometry(lines)[k], pairwise = TRUE); ends <- do.call(rbind, lapply(np, function(l) st_coordinates(l)[2, 1:2]))
    data.frame(nearest = lines$trace[k], dist_m = as.numeric(dm), dx_east_m = ends[, 1] - st_coordinates(pts)[, 1], dy_north_m = ends[, 2] - st_coordinates(pts)[, 2]) }
  sw <- samp(w); a <- cbind(st_drop_geometry(sw), nearest(sw, dk)); a$direction <- "White to Dhakal"
  sd_ <- samp(dk); b <- cbind(st_drop_geometry(sd_), nearest(sd_, w)); b$direction <- "Dhakal to White"
  xy <- st_coordinates(sw); a$easting <- xy[, 1]; a$northing <- xy[, 2]
  write.csv(a, file.path(out_dir, "white_to_dhakal_offsets.csv"), row.names = FALSE); write.csv(b, file.path(out_dir, "dhakal_to_white_offsets.csv"), row.names = FALSE)
  pair <- a[a$dist_m <= max_pair_m, ]
  by_tr <- do.call(rbind, lapply(split(pair, pair$nearest), function(g) data.frame(dhakal_trace = g$nearest[1], white_length_alongside_m = nrow(g) * step_m,
            share_of_white_trace = round(nrow(g) * step_m / as.numeric(st_length(w)), 2), median_dist_m = median(g$dist_m), mean_dist_m = mean(g$dist_m),
            p10_m = unname(quantile(g$dist_m, .1)), p90_m = unname(quantile(g$dist_m, .9)), max_m = max(g$dist_m), median_east_offset_m = median(g$dx_east_m))))
  by_tr <- by_tr[order(-by_tr$white_length_alongside_m), ]
  write.csv(by_tr, file.path(out_dir, "white_vs_dhakal_by_trace.csv"), row.names = FALSE)
  overall <- data.frame(white_length_m = as.numeric(st_length(w)), alongside_length_m = nrow(pair) * step_m, median_dist_m = median(pair$dist_m), mean_dist_m = mean(pair$dist_m),
                        p90_m = unname(quantile(pair$dist_m, .9)), max_m = max(pair$dist_m), median_east_offset_m = median(pair$dx_east_m))
  write.csv(overall, file.path(out_dir, "white_vs_dhakal_overall.csv"), row.names = FALSE)
  library(ggplot2)
  p <- ggplot(a, aes(along_m, dist_m, color = nearest)) + geom_point(size = 1.2) + geom_hline(yintercept = max_pair_m, linetype = 3) +
    labs(x = "Distance along the White Steamboat Springs fault zone trace, south to north as digitized (m)", y = "Distance to nearest Dhakal trace (m)", color = "Nearest Dhakal trace",
         title = "White (1964) fault trace vs Dhakal et al. (2025) fault traces", subtitle = "Both hand-traced in ArcGIS; dotted line = 300 m, beyond which traces are not treated as the same feature") + theme_minimal(base_size = 10)
  ggsave(fig, p, width = 9, height = 4.5, dpi = 130)
  list(overall = overall, by_trace = by_tr, white_to_dhakal = a, dhakal_to_white = b)
}
