# Calibrated drone thermal-infrared orthomosaics (Lindsey, Callahan; July and October 2025, single band, deg C,
# WGS84, ~6.6 cm) -> 3 m grids in EPSG:26911 for the 3D viewer, plus an October-minus-July difference.
#
#   source("scripts/analysis/thermal_tir_grids.R"); build_tir_grids()
#
# Each date is reduced by block MEAN (45 x 45 native cells, ~3 m, NA ignored) and projected to a common 3 m UTM grid
# (bilinear). The difference is October minus July on that grid, so it carries any georegistration offset between
# the two flights and any difference in ambient conditions; it is not a calibrated change in ground temperature.
library(terra)

build_tir_grids <- function(dir = "data/raw/IR/Callahan_2025/",
                            july = "Steamboat_TIR_ortho_July_clp.tif", october = "Steamboat_S_TIR_OCT_ortho_clp.tif",
                            out_dir = "data/derived/thermal_areas/", fact = 45, cell_m = 3) {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  agg <- function(f) aggregate(rast(file.path(dir, f)), fact = fact, fun = "mean", na.rm = TRUE)
  rj <- agg(july); ro <- agg(october)
  e <- ext(project(ext(rj), "EPSG:4326", "EPSG:26911"))
  tmpl <- rast(ext(floor(e$xmin / cell_m) * cell_m, ceiling(e$xmax / cell_m) * cell_m, floor(e$ymin / cell_m) * cell_m, ceiling(e$ymax / cell_m) * cell_m),
               resolution = cell_m, crs = "EPSG:26911")
  pj <- project(rj, tmpl, method = "bilinear"); po <- project(ro, tmpl, method = "bilinear")
  names(pj) <- "july_c"; names(po) <- "october_c"
  df <- po - pj; names(df) <- "oct_minus_july_c"
  writeRaster(pj, file.path(out_dir, "tir_july2025_3m_epsg26911.tif"), overwrite = TRUE)
  writeRaster(po, file.path(out_dir, "tir_october2025_3m_epsg26911.tif"), overwrite = TRUE)
  writeRaster(df, file.path(out_dir, "tir_oct_minus_july_3m_epsg26911.tif"), overwrite = TRUE)
  v <- values(c(pj, po), na.rm = TRUE)
  message("Grid ", nrow(pj), " x ", ncol(pj), "; cells with both dates ", nrow(v), "; correlation July vs October ", round(cor(v[, 1], v[, 2]), 3),
          "; median difference ", round(median(v[, 2] - v[, 1]), 2), " C")
  invisible(list(july = pj, october = po, diff = df))
}
