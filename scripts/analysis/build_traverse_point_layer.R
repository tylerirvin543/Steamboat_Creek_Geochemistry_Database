# Build one Z-enabled point layer from digitized traverse curves and the hand-drawn traverse lines.
# lines_sf: sf lines with trav_id, from_sta, to_sta (EPSG:26911, from white_traverses in Steamboat.gdb)
# long: data.frame(trav_id, curve, station, value, flag); curve in a100, a200, gravity
# Stations are placed linearly along each line by distance, the same way Create Routes does.
# Z = DEM surface elevation (bilinear). Nominal depths assume a Wenner array (a/2); not verified.

build_traverse_points <- function(lines_sf, long, dem_file, out_gpkg, layer = "white1964_traverse_points_z") {
  suppressPackageStartupMessages({ library(sf); library(terra) })
  dem <- rast(dem_file); ft <- 0.3048; out <- list()
  for (tid in unique(long$trav_id)) {
    ln <- lines_sf[lines_sf$trav_id == tid, ]
    if (nrow(ln) != 1) { warning("no single line for ", tid); next }
    geom <- st_sfc(st_cast(st_zm(st_geometry(ln))[[1]], "LINESTRING"), crs = 26911)
    d <- long[long$trav_id == tid, ]
    frac <- (d$station - ln$from_sta) / (ln$to_sta - ln$from_sta)
    ok <- frac >= 0 & frac <= 1
    if (any(!ok)) message(tid, ": ", sum(!ok), " point(s) outside the line's station range dropped")
    d <- d[ok, ]; frac <- frac[ok]
    pts <- st_cast(st_line_sample(geom, sample = frac), "POINT")
    out[[tid]] <- st_sf(d, geometry = pts)
  }
  o <- do.call(rbind, out)
  o$z_surface_m <- round(terra::extract(dem, vect(o), method = "bilinear")[, 2], 2)
  o$depth_nominal_m <- round(ifelse(o$curve == "a100", 0.5 * 100 * ft, ifelse(o$curve == "a200", 0.5 * 200 * ft, NA)), 1)
  o$z_plot_m <- round(o$z_surface_m - ifelse(is.na(o$depth_nominal_m), 0, o$depth_nominal_m), 2)
  xy <- st_coordinates(o)
  o3 <- st_sf(st_drop_geometry(o), geometry = st_sfc(lapply(seq_len(nrow(o)), function(i)
    st_point(c(xy[i, 1], xy[i, 2], o$z_surface_m[i]))), crs = 26911))
  st_write(o3, out_gpkg, layer = layer, delete_dsn = TRUE, quiet = TRUE)
  o3
}

# One file per traverse: wide resistivity layer (res_100ft, res_200ft) and, if present, a gravity layer.
# Writes <out_dir>/<trav_id>_resistivity_z.gpkg and <trav_id>_gravity_z.gpkg. Other traverses' files are never touched.
write_traverse_files <- function(lines_sf, long, dem_file, out_dir) {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  for (tid in unique(long$trav_id)) {
    d <- long[long$trav_id == tid, ]
    tmp <- tempfile(fileext = '.gpkg')
    pts <- build_traverse_points(lines_sf, d, dem_file, tmp, layer = 'p')
    ps <- st_drop_geometry(pts); xy <- st_coordinates(pts)
    ps$X <- xy[, 1]; ps$Y <- xy[, 2]
    res <- ps[ps$curve %in% c('a100', 'a200'), ]
    if (nrow(res)) {
      key <- paste(res$station)
      st <- sort(unique(res$station))
      w <- data.frame(trav_id = tid, station = st)
      w$res_100ft <- res$value[res$curve == 'a100'][match(st, res$station[res$curve == 'a100'])]
      w$res_200ft <- res$value[res$curve == 'a200'][match(st, res$station[res$curve == 'a200'])]
      w$flag <- vapply(st, function(s) paste(unique(res$flag[res$station == s & res$flag != '']), collapse = '; '), '')
      m <- match(st, res$station)
      w$z_surface_m <- res$z_surface_m[m]; X <- res$X[m]; Y <- res$Y[m]
      w$z_100ft_m <- round(w$z_surface_m - 15.2, 2); w$z_200ft_m <- round(w$z_surface_m - 30.5, 2)
      g <- st_sfc(lapply(seq_along(st), function(i) st_point(c(X[i], Y[i], w$z_surface_m[i]))), crs = 26911)
      st_write(st_sf(w, geometry = g), file.path(out_dir, paste0(tid, '_resistivity_z.gpkg')),
               layer = paste0(tid, '_resistivity_z'), delete_dsn = TRUE, quiet = TRUE)
    }
    gr <- ps[grepl('^gravity', ps$curve), ]
    if (nrow(gr)) {
      gs <- sort(unique(gr$station)); one <- function(cv) gr$value[gr$curve == cv][match(gs, gr$station[gr$curve == cv])]
      m <- match(gs, gr$station)
      w <- data.frame(trav_id = tid, station = gs, gravity_observed_mgal = one('gravity_observed'),
                      gravity_corrected_mgal = one('gravity_corrected'), flag = gr$flag[m], z_surface_m = gr$z_surface_m[m])
      g <- st_sfc(lapply(seq_along(gs), function(i) st_point(c(gr$X[m[i]], gr$Y[m[i]], gr$z_surface_m[m[i]]))), crs = 26911)
      st_write(st_sf(w, geometry = g), file.path(out_dir, paste0(tid, '_gravity_z.gpkg')),
               layer = paste0(tid, '_gravity_z'), delete_dsn = TRUE, quiet = TRUE)
    }
  }
  invisible(list.files(out_dir, pattern = '_z\\.gpkg$'))
}
