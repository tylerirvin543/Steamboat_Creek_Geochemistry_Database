# Refine the georeference of White (1968) PP 458-C Plate 3 (Low Terrace map) and write an axis-aligned warped copy for the 3D viewer.
#
#   source("scripts/analysis/plate3_georef_refine.R"); r <- refine_plate3_georef()
#
# Why: the ArcGIS georeference stored with the PNG is a first-order (affine) fit to 16 ground control points. Its residuals are 4 to 26 m, and at the
# south end the database position of GS-1 (and the user's own GCP 7) sits 25 to 32 m north of the plate's symbols. The plate is a folded, hand-drawn sheet, so the
# distortion is not affine. This script keeps the delivered affine as the base and adds a local Gaussian radial-basis shift that honors the control points marked
# use = yes in data/raw/arcgis/white_plate3/plate3_added_control_points.csv (hand-maintained: id, col, row, lon, lat, uncertainty_m, use, source, note) and the user
# GCPs named in honor_gcps exactly, fading to zero within about 2 radii. Rows with use = validation are only checked (the north-end spring 44e and east-side spring
# 50n, tied to field GPS points, are checks of the delivered georeference). Points that are NOT trustworthy controls are deliberately absent: the current resort-tank well
# SBW_0002 is the tank and logger site, not the 1950s Steamboat well, and the NBMG Steamboat well coordinates are coarse (the wells follow the plate instead, see
# data/raw/wells/well_coordinate_corrections.csv). The result is applied by resampling the plate onto a regular UTM grid.
# Pixel convention is the ArcGIS one used in the .aux.xml (col = source x, row = minus source y, continuous edge coordinates).
library(sf); library(terra); library(mgcv)

refine_plate3_georef <- function(png_file = "docs/literature/White papers and plates/Lower_Sinter_Terrace_map_Whiteplate3_458-c.png",
                                 added_csv = "data/raw/arcgis/white_plate3/plate3_added_control_points.csv",
                                 out_dir = "data/derived/white_plate3", crop_px = c(14, 446, 0, 1042), cell_m = 0.6, radius_px = 60, honor_gcps = "GCP7") {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  ax <- paste(readLines(paste0(png_file, ".aux.xml"), warn = FALSE), collapse = "\n")
  dbl <- function(tag) { m <- regmatches(ax, regexpr(sprintf("<%s[^>]*>.*?</%s>", tag, tag), ax)); as.numeric(regmatches(m, gregexpr("(?<=<Double>)[^<]+", m, perl = TRUE))[[1]]) }
  sg <- dbl("SourceGCPs"); tg <- dbl("TargetGCPs")
  user <- data.frame(id = paste0("GCP", seq_len(length(sg) / 2)), col = sg[c(TRUE, FALSE)], row = -sg[c(FALSE, TRUE)], lon = tg[c(TRUE, FALSE)], lat = tg[c(FALSE, TRUE)], use = "user GCP", stringsAsFactors = FALSE)
  add <- utils::read.csv(added_csv, stringsAsFactors = FALSE)
  pts <- rbind(user, add[, c("id", "col", "row", "lon", "lat", "use")])
  mlon <- 111320 * cos(39.38 * pi / 180); mlat <- 110574
  fl <- stats::lm(lon ~ col + row, user); fa <- stats::lm(lat ~ col + row, user)   # the georeference as delivered (affine on the 16 user GCPs)
  base_ll <- function(d) cbind(as.numeric(stats::predict(fl, d)), as.numeric(stats::predict(fa, d)))
  b0 <- base_ll(pts); pts$dE <- (pts$lon - b0[, 1]) * mlon; pts$dN <- (pts$lat - b0[, 2]) * mlat; pts$before_m <- sqrt(pts$dE^2 + pts$dN^2)
  cen <- pts[pts$use == "yes" | pts$id %in% honor_gcps, ]
  phi <- function(d) exp(-(d / radius_px)^2)
  Dm <- as.matrix(stats::dist(cen[, c("col", "row")])); alpha <- solve(phi(Dm) + diag(1e-6, nrow(cen)), as.matrix(cen[, c("dE", "dN")]))
  shift_m <- function(col, row) { dd <- sqrt(outer(col, cen$col, "-")^2 + outer(row, cen$row, "-")^2); phi(dd) %*% alpha }
  fwd <- function(col, row) { d <- data.frame(col = col, row = row); b <- base_ll(d); s <- shift_m(col, row); cbind(lon = b[, 1] + s[, 1] / mlon, lat = b[, 2] + s[, 2] / mlat) }
  p1 <- fwd(pts$col, pts$row); pts$after_m <- sqrt(((p1[, 1] - pts$lon) * mlon)^2 + ((p1[, 2] - pts$lat) * mlat)^2)
  pts$shift_E_m <- round(shift_m(pts$col, pts$row)[, 1], 1); pts$shift_N_m <- round(shift_m(pts$col, pts$row)[, 2], 1)
  utils::write.csv(pts, file.path(out_dir, "plate3_control_points_used.csv"), row.names = FALSE)
  chg <- pts[pts$use == "user GCP" & !(pts$id %in% honor_gcps), ]
  summ <- data.frame(group = c("added points fitted (use = yes)", "honored user GCPs", "validation points (not fitted)", "other user GCPs (not fitted), before", "other user GCPs (not fitted), after"),
                     n = c(sum(pts$use == "yes"), sum(pts$id %in% honor_gcps), sum(pts$use == "validation"), nrow(chg), nrow(chg)),
                     rms_m = round(c(sqrt(mean(pts$after_m[pts$use == "yes"]^2)), sqrt(mean(pts$after_m[pts$id %in% honor_gcps]^2)), sqrt(mean(pts$after_m[pts$use == "validation"]^2)), sqrt(mean(chg$before_m^2)), sqrt(mean(chg$after_m^2))), 1),
                     max_m = round(c(max(pts$after_m[pts$use == "yes"]), max(pts$after_m[pts$id %in% honor_gcps]), max(pts$after_m[pts$use == "validation"]), max(chg$before_m), max(chg$after_m)), 1))
  utils::write.csv(summ, file.path(out_dir, "plate3_georef_summary.csv"), row.names = FALSE)
  # ---- warp the plate onto a regular UTM grid ----
  im <- png::readPNG(png_file); nr <- dim(im)[1]; nc <- dim(im)[2]
  gray <- (if (length(dim(im)) == 3) (im[, , 1] + im[, , 2] + im[, , 3]) / 3 else im) * 255
  cn <- expand.grid(col = crop_px[1:2], row = crop_px[3:4]); cu <- sf::sf_project("EPSG:4326", "EPSG:26911", fwd(cn$col, cn$row))
  xr <- range(cu[, 1]); yr <- range(cu[, 2]); gx <- seq(floor(xr[1]), ceiling(xr[2]), by = cell_m); gy <- seq(ceiling(yr[2]), floor(yr[1]), by = -cell_m)
  G <- cbind(rep(gx, times = length(gy)), rep(gy, each = length(gx))); ll <- sf::sf_project("EPSG:26911", "EPSG:4326", G)
  Jm <- matrix(c(coef(fl)["col"] * mlon, coef(fl)["row"] * mlon, coef(fa)["col"] * mlat, coef(fa)["row"] * mlat), 2, byrow = TRUE); Ji <- solve(Jm)
  tm <- cbind((ll[, 1] - coef(fl)[1]) * mlon, (ll[, 2] - coef(fa)[1]) * mlat)   # target in metres relative to the affine intercept
  px <- t(Ji %*% t(tm))   # first guess: inverse of the affine alone
  for (it in 1:4) { f <- fwd(px[, 1], px[, 2]); err <- cbind((ll[, 1] - f[, 1]) * mlon, (ll[, 2] - f[, 2]) * mlat); px <- px + t(Ji %*% t(err)) }
  ci <- round(px[, 1] - 0.5); ri <- round(px[, 2] - 0.5)   # continuous edge coords -> 0-based pixel index
  ok <- ci >= crop_px[1] & ci <= crop_px[2] & ri >= crop_px[3] & ri <= crop_px[4] & ci >= 0 & ci < nc & ri >= 0 & ri < nr
  v <- rep(NA_real_, nrow(G)); v[ok] <- gray[cbind(ri[ok] + 1, ci[ok] + 1)]
  r <- terra::rast(nrows = length(gy), ncols = length(gx), xmin = min(gx) - cell_m / 2, xmax = max(gx) + cell_m / 2, ymin = min(gy) - cell_m / 2, ymax = max(gy) + cell_m / 2, crs = "EPSG:26911")
  terra::values(r) <- v; names(r) <- "gray"
  out_tif <- file.path(out_dir, "plate3_refined_epsg26911.tif"); terra::writeRaster(r, out_tif, overwrite = TRUE)
  message("Wrote ", out_tif, " (", length(gx), " x ", length(gy), " cells)")
  list(points = pts, summary = summ, tif = out_tif, fwd = fwd)
}
