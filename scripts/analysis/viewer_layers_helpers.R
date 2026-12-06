# Helpers for the 3D viewer (build_3d_viewer.R): georeferenced map images draped on the DEM, and White (1968) Plate 2
# cross-section images placed as vertical planes. Both return plain lists that the viewer turns into plotly mesh3d traces.
library(sf); library(terra)

# ---- a georeferenced map image (PNG + world file with skew) draped on the DEM ------------------------------------
# crop_px = c(col_min, col_max, row_min, row_max) in image pixels (0-based) to keep only the map frame, not margins/legend.
plate_drape_mesh <- function(png_file, wf_file, crop_px, demfull, bbox, cell_m = 4, z_off = 1, drop_above = 225) {
  im <- png::readPNG(png_file); nr <- dim(im)[1]; nc <- dim(im)[2]   # terra cannot read values from skewed (rotated) rasters
  gray <- (if (length(dim(im)) == 3) (im[, , 1] + im[, , min(2, dim(im)[3])] + im[, , min(3, dim(im)[3])]) / 3 else im) * 255
  alpha <- if (length(dim(im)) == 3 && dim(im)[3] == 4) im[, , 4] * 255 else matrix(255, nr, nc)
  wf <- as.numeric(readLines(wf_file, warn = FALSE)[1:6]); A <- wf[1]; D <- wf[2]; B <- wf[3]; E <- wf[4]; C <- wf[5]; F <- wf[6]
  px2ll <- function(cc, rr) cbind(A * cc + B * rr + C, D * cc + E * rr + F)
  corn <- px2ll(c(crop_px[1], crop_px[2], crop_px[2], crop_px[1]), c(crop_px[3], crop_px[3], crop_px[4], crop_px[4]))
  cu <- sf::sf_project("EPSG:4326", "EPSG:26911", corn)
  xr <- c(max(min(cu[, 1]), bbox[1]), min(max(cu[, 1]), bbox[3])); yr <- c(max(min(cu[, 2]), bbox[2]), min(max(cu[, 2]), bbox[4]))
  gx <- seq(ceiling(xr[1] / cell_m) * cell_m, xr[2], by = cell_m); gy <- seq(ceiling(yr[1] / cell_m) * cell_m, yr[2], by = cell_m)
  nx <- length(gx); ny <- length(gy)
  pts <- cbind(rep(gx, times = ny), rep(gy, each = nx))
  ll <- sf::sf_project("EPSG:26911", "EPSG:4326", pts)
  det <- A * E - B * D
  cc <- (E * (ll[, 1] - C) - B * (ll[, 2] - F)) / det; rr <- (-D * (ll[, 1] - C) + A * (ll[, 2] - F)) / det
  ci <- round(cc); ri <- round(rr)
  ok <- ci >= crop_px[1] & ci <= crop_px[2] & ri >= crop_px[3] & ri <= crop_px[4] & ci >= 0 & ci < nc & ri >= 0 & ri < nr
  rad <- max(0, round(cell_m / 0.64 / 2))   # each cell takes the darkest pixel in its footprint so thin map lines survive
  if (rad > 0) { gr <- terra::rast(gray, extent = terra::ext(0, nc, 0, nr)); gray <- matrix(terra::values(terra::focal(gr, w = 2 * rad + 1, fun = "min", na.rm = TRUE), mat = FALSE), nr, nc, byrow = TRUE) }
  g <- rep(NA_real_, nrow(pts)); a <- rep(0, nrow(pts))
  g[ok] <- gray[cbind(ri[ok] + 1, ci[ok] + 1)]; a[ok] <- alpha[cbind(ri[ok] + 1, ci[ok] + 1)]
  ok <- ok & a > 0 & is.finite(g)
  if (!is.null(drop_above)) {   # make the paper white transparent: keep dark cells plus a one-cell margin so quads still form
    dm <- matrix(ok & g < drop_above, nx, ny); dl <- dm; dl[-1, ] <- dl[-1, ] | dm[-nx, ]; dl[-nx, ] <- dl[-nx, ] | dm[-1, ]; dl[, -1] <- dl[, -1] | dm[, -ny]; dl[, -ny] <- dl[, -ny] | dm[, -1]
    dl[-1, -1] <- dl[-1, -1] | dm[-nx, -ny]; dl[-nx, -ny] <- dl[-nx, -ny] | dm[-1, -1]; dl[-1, -ny] <- dl[-1, -ny] | dm[-nx, -1]; dl[-nx, -1] <- dl[-nx, -1] | dm[-1, -ny]
    ok <- ok & as.vector(dl) }
  z <- terra::extract(demfull, pts, method = "bilinear")[, 1] + z_off; ok <- ok & is.finite(z)
  id <- matrix(NA_integer_, nx, ny); id[ok] <- seq_len(sum(ok)) - 1L    # 0-based vertex ids for plotly
  q <- which(!is.na(id[-nx, -ny]) & !is.na(id[-1, -ny]) & !is.na(id[-nx, -1]) & !is.na(id[-1, -1]), arr.ind = TRUE)
  a1 <- id[cbind(q[, 1], q[, 2])]; a2 <- id[cbind(q[, 1] + 1, q[, 2])]; a3 <- id[cbind(q[, 1], q[, 2] + 1)]; a4 <- id[cbind(q[, 1] + 1, q[, 2] + 1)]
  list(x = pts[ok, 1], y = pts[ok, 2], z = z[ok], intensity = g[ok], tri_i = c(a1, a2), tri_j = c(a2, a4), tri_k = c(a3, a3), n_vertices = sum(ok))
}

# ---- White (1968) Plate 2 section boxes as vertical planes -------------------------------------------------------
# One box = one section. Elevation comes from the printed ticks (white_plate2_box_scales.csv, tilt-corrected); horizontal
# scale from the plate's bar scale; position from a hole whose coordinates are known. The section's azimuth on the ground is
# NOT printed on the plate, so it is an assumption (default 90 = east-west).
plate2_section_mesh <- function(gray, cols, rows, hole_col, hole_xy, group, ft_per_px_h = 2.70, azimuth_deg = 90, block = 2,
                                scales_csv = "data/raw/arcgis/white_plate2/white_plate2_box_scales.csv", slope = -0.0085584) {
  sc <- utils::read.csv(scales_csv, stringsAsFactors = FALSE); sc <- sc[sc$scale_group == group, ]
  sc$yn <- sc$tick_y_px - slope * sc$tick_x_px; fit <- stats::lm(elev_ft ~ yn, data = sc)
  cs <- seq(cols[1], cols[2] - block + 1, by = block); rs <- seq(rows[1], rows[2] - block + 1, by = block)
  inten <- outer(rs, cs, Vectorize(function(r, c) min(gray[r:(r + block - 1), c:(c + block - 1)])))   # block minimum keeps thin dark lines
  cc <- cs + (block - 1) / 2; rr <- rs + (block - 1) / 2
  az <- azimuth_deg * pi / 180
  s_m <- (cc - hole_col) * ft_per_px_h * 0.3048
  X <- hole_xy[1] + s_m * sin(az); Y <- hole_xy[2] + s_m * cos(az)
  nr <- length(rr); nc <- length(cc)
  xm <- matrix(rep(X, each = nr), nr); ym <- matrix(rep(Y, each = nr), nr)
  em <- matrix(stats::predict(fit, data.frame(yn = as.vector(outer(rr, cc, function(r, c) r - slope * c)))) * 0.3048, nr)
  id <- matrix(seq_len(nr * nc) - 1L, nr, nc)
  a1 <- as.vector(id[-nr, -nc]); a2 <- as.vector(id[-1, -nc]); a3 <- as.vector(id[-nr, -1]); a4 <- as.vector(id[-1, -1])
  xyz <- function(xpx, ypx) { s <- (xpx - hole_col) * ft_per_px_h * 0.3048
    list(x = hole_xy[1] + s * sin(az), y = hole_xy[2] + s * cos(az), z = stats::predict(fit, data.frame(yn = ypx - slope * xpx)) * 0.3048) }
  list(x = as.vector(xm), y = as.vector(ym), z = as.vector(em), intensity = as.vector(inten), tri_i = c(a1, a2), tri_j = c(a2, a4), tri_k = c(a3, a3),
       fit = fit, xyz = xyz, hole_elev_note = "elevation from printed ticks")
}
# ---- USGS NHD flowlines (creek and ditches), cached after the first download ----------------------------------------
# Source: USGS National Hydrography Dataset, https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer/6 (public). NHD line work
# is schematic (ditch routes and some creek reaches may be generalized); it is not a survey of the channel.
fetch_nhd_flowlines <- function(cache = "data/raw/hydro/nhd_steamboat_flowlines.gpkg", bbox_ll = c(-119.785, 39.365, -119.715, 39.415)) {
  if (file.exists(cache)) return(sf::st_read(cache, quiet = TRUE))
  u <- sprintf("https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer/6/query?where=1%%3D1&geometry=%s&geometryType=esriGeometryEnvelope&inSR=4326&spatialRel=esriSpatialRelIntersects&outFields=gnis_name%%2Cfcode%%2Cftype&returnGeometry=true&outSR=4326&f=geojson",
               paste(bbox_ll, collapse = "%2C"))
  x <- sf::st_read(paste(readLines(u, warn = FALSE), collapse = ""), quiet = TRUE)
  dir.create(dirname(cache), showWarnings = FALSE, recursive = TRUE); sf::st_write(x, cache, quiet = TRUE, delete_dsn = TRUE); x
}

# ---- an already-warped, axis-aligned map raster (single gray band, UTM 11N) draped on the DEM ----------------------
# Used for White's Plate 3 after the georeference refinement (scripts/analysis/plate3_georef_refine.R).
raster_drape_mesh <- function(tif, demfull, bbox, cell_m = 2, z_off = 1, drop_above = 225) {
  r <- terra::rast(tif); r <- terra::crop(r, terra::ext(max(bbox[1], terra::xmin(r)), min(bbox[3], terra::xmax(r)), max(bbox[2], terra::ymin(r)), min(bbox[4], terra::ymax(r))))
  fct <- max(1, round(cell_m / terra::res(r)[1])); if (fct > 1) r <- terra::aggregate(r, fact = fct, fun = "min", na.rm = TRUE)   # darkest pixel per cell keeps thin map lines
  nx <- terra::ncol(r); ny <- terra::nrow(r); gx <- terra::xFromCol(r, seq_len(nx)); gy <- rev(terra::yFromRow(r, seq_len(ny)))   # ascending northing
  g <- terra::values(r, mat = FALSE); gm <- matrix(g, ny, nx, byrow = TRUE); gm <- gm[ny:1, , drop = FALSE]
  pts <- cbind(rep(gx, times = ny), rep(gy, each = nx)); gv <- as.vector(t(gm))
  z <- terra::extract(demfull, pts, method = "bilinear")[, 1] + z_off
  ok <- is.finite(gv) & is.finite(z)
  if (!is.null(drop_above)) { dm <- matrix(ok & gv < drop_above, nx, ny); dl <- dm
    dl[-1, ] <- dl[-1, ] | dm[-nx, ]; dl[-nx, ] <- dl[-nx, ] | dm[-1, ]; dl[, -1] <- dl[, -1] | dm[, -ny]; dl[, -ny] <- dl[, -ny] | dm[, -1]
    dl[-1, -1] <- dl[-1, -1] | dm[-nx, -ny]; dl[-nx, -ny] <- dl[-nx, -ny] | dm[-1, -1]; dl[-1, -ny] <- dl[-1, -ny] | dm[-nx, -1]; dl[-nx, -1] <- dl[-nx, -1] | dm[-1, -ny]
    ok <- ok & as.vector(dl) }
  id <- matrix(NA_integer_, nx, ny); id[ok] <- seq_len(sum(ok)) - 1L
  q <- which(!is.na(id[-nx, -ny]) & !is.na(id[-1, -ny]) & !is.na(id[-nx, -1]) & !is.na(id[-1, -1]), arr.ind = TRUE)
  a1 <- id[cbind(q[, 1], q[, 2])]; a2 <- id[cbind(q[, 1] + 1, q[, 2])]; a3 <- id[cbind(q[, 1], q[, 2] + 1)]; a4 <- id[cbind(q[, 1] + 1, q[, 2] + 1)]
  list(x = pts[ok, 1], y = pts[ok, 2], z = z[ok], intensity = gv[ok], tri_i = c(a1, a2), tri_j = c(a2, a4), tri_k = c(a3, a3), n_vertices = sum(ok))
}
