# How well do the July and October 2025 drone mosaics line up? Phase-correlation shift between the two flights,
# measured patch by patch (32 m patches) on (1) the DSMs (geometry only, independent of temperature) and (2) the
# thermal orthomosaics themselves (high-passed so broad warm/cold areas do not dominate).
#
#   source("scripts/analysis/tir_alignment_check.R"); r <- check_tir_alignment(con = NULL)
#
# Shift convention: (dx, dy) is how far October features sit east and north of the same July features, in metres
# (checked on a synthetic shifted image). Patches need >= 90 percent valid cells and a clear correlation peak.
library(terra)

.hp <- function(r, w = 9) r - focal(r, w = w, fun = "mean", na.rm = TRUE)
.phase_shift <- function(a, b) {
  n <- nrow(a); ok <- is.finite(a) & is.finite(b)
  if (mean(ok) < 0.9) return(c(NA, NA, NA))
  a[!ok] <- mean(a[ok]); b[!ok] <- mean(b[ok]); a <- a - mean(a); b <- b - mean(b)
  w <- outer(0.5 - 0.5 * cos(2 * pi * (0:(n - 1)) / (n - 1)), 0.5 - 0.5 * cos(2 * pi * (0:(n - 1)) / (n - 1)))
  if (sd(a) < 1e-6 || sd(b) < 1e-6) return(c(NA, NA, NA))
  fa <- fft(a * w); fb <- fft(b * w); cp <- fa * Conj(fb); cp <- cp / pmax(Mod(cp), 1e-12)
  cc <- Re(fft(cp, inverse = TRUE)) / length(cp)
  pk <- which(cc == max(cc), arr.ind = TRUE)[1, ]; peak <- max(cc)
  sub <- function(i, j) { # parabolic refinement along rows (i) and columns (j)
    f <- function(m1, m0, p1) { d <- m1 - 2 * m0 + p1; if (abs(d) < 1e-12) 0 else 0.5 * (m1 - p1) / d * -1 * -1 }
    im <- (pk[1] - 2) %% n + 1; ip <- pk[1] %% n + 1; jm <- (pk[2] - 2) %% n + 1; jp <- pk[2] %% n + 1
    c(0.5 * (cc[im, pk[2]] - cc[ip, pk[2]]) / (cc[im, pk[2]] - 2 * cc[pk[1], pk[2]] + cc[ip, pk[2]]),
      0.5 * (cc[pk[1], jm] - cc[pk[1], jp]) / (cc[pk[1], jm] - 2 * cc[pk[1], pk[2]] + cc[pk[1], jp])) }
  sb <- sub(); sb[!is.finite(sb)] <- 0
  r <- pk[1] - 1 + sb[1]; cidx <- pk[2] - 1 + sb[2]
  if (r > n / 2) r <- r - n; if (cidx > n / 2) cidx <- cidx - n
  c(cidx, r, peak)   # shift in columns (x) and rows (y, increasing downward = southward)
}

check_tir_alignment <- function(dir = "data/raw/IR/Callahan_2025/", cell_m = 0.5, patch = 64, stride = 64,
                                out_dir = "data/derived/thermal_areas/alignment/", fig_dir = "output/figures/thermal_work/",
                                anchor = c(263790, 4362640)) {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE); dir.create(fig_dir, showWarnings = FALSE, recursive = TRUE)
  fact <- 8
  load1 <- function(f) aggregate(rast(file.path(dir, f)), fact = fact, fun = "mean", na.rm = TRUE)
  jt <- load1("Steamboat_TIR_ortho_July_clp.tif"); ot <- load1("Steamboat_S_TIR_OCT_ortho_clp.tif")
  jd <- load1("Steamboat_TIR_DSM_July_clp.tif"); od <- load1("Steamboat_S_TIR_OCT_DSM_clp.tif")
  e <- ext(project(ext(jt), "EPSG:4326", "EPSG:26911"))
  tmpl <- rast(ext(ceiling(e$xmin), floor(e$xmax), ceiling(e$ymin), floor(e$ymax)), resolution = cell_m, crs = "EPSG:26911")
  pr <- function(r) project(r, tmpl, method = "bilinear")
  J <- list(tir = .hp(pr(jt)), dsm = .hp(pr(jd), 7)); O <- list(tir = .hp(pr(ot)), dsm = .hp(pr(od), 7))
  nr <- nrow(tmpl); nc <- ncol(tmpl); res <- list()
  for (k in names(J)) {
    a <- as.matrix(J[[k]], wide = TRUE); b <- as.matrix(O[[k]], wide = TRUE)
    for (r0 in seq(1, nr - patch + 1, by = stride)) for (c0 in seq(1, nc - patch + 1, by = stride)) {
      pa <- a[r0:(r0 + patch - 1), c0:(c0 + patch - 1)]; pb <- b[r0:(r0 + patch - 1), c0:(c0 + patch - 1)]
      s <- .phase_shift(pa, pb); if (is.na(s[1])) next
      cx <- xFromCol(tmpl, c0 + patch / 2); cy <- yFromRow(tmpl, r0 + patch / 2)
      res[[length(res) + 1]] <- data.frame(layer = k, x = cx, y = cy, dx_m = -s[1] * cell_m, dy_m = s[2] * cell_m, peak = s[3])
    }
  }
  d <- do.call(rbind, res); d$shift_m <- sqrt(d$dx_m^2 + d$dy_m^2)
  write.csv(d, file.path(out_dir, "tir_patch_shifts.csv"), row.names = FALSE)
  good <- d[d$peak > 0.1, ]
  summ <- do.call(rbind, lapply(split(good, good$layer), function(g) data.frame(layer = g$layer[1], patches = nrow(g),
            median_dx = median(g$dx_m), median_dy = median(g$dy_m), median_shift = median(g$shift_m), p90_shift = quantile(g$shift_m, .9), max_shift = max(g$shift_m))))
  write.csv(summ, file.path(out_dir, "tir_alignment_summary.csv"), row.names = FALSE)
  near <- good[sqrt((good$x - anchor[1])^2 + (good$y - anchor[2])^2) < 120, ]
  list(patches = d, summary = summ, near_anchor = near, tmpl = tmpl)
}
