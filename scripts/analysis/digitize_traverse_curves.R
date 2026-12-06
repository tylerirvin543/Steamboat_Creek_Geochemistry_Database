# Digitize open-circle marker curves from a cropped White et al. (1964) traverse panel.
# Method: ring-template correlation (FFT) finds the markers, plate gridlines and axis ticks give
# the pixel-to-station and pixel-to-value mapping, and segment darkness separates the solid
# (a = 100 ft) curve from the dashed (a = 200 ft) curve.
# Returns a list(table, solid, dashed, detections). Results are read from a scan: check the
# overlay written by write_trace_overlay() before using any values.

suppressPackageStartupMessages(library(png))

load_gray <- function(png_file, tmp = tempfile(fileext = ".png")) {
  magick::image_write(magick::image_convert(magick::image_read(png_file), colorspace = "Gray"), tmp)
  G <- readPNG(tmp); if (length(dim(G)) == 3) G <- G[, , 1]; G
}

detect_markers <- function(G, rows, cols, score_min = 0.22) {
  S <- 1 - G[rows[1]:rows[2], cols[1]:cols[2]]; S[S < 0.15] <- 0
  nr <- nrow(S); nc <- ncol(S)
  mk <- function(f) { K <- matrix(0, nr, nc)
    for (i in -8:8) for (j in -8:8) K[(i %% nr) + 1, (j %% nc) + 1] <- f(sqrt(i^2 + j^2)); K }
  ring <- mk(function(d) as.numeric(d >= 3.8 & d <= 5.8)); ring <- ring / sum(ring)
  inner <- mk(function(d) as.numeric(d <= 2.6)); inner <- inner / sum(inner)
  corr <- function(K) Re(fft(fft(S) * Conj(fft(K)), inverse = TRUE)) / (nr * nc)
  sc <- corr(ring) - 1.3 * corr(inner)
  idx <- which(sc > score_min, arr.ind = TRUE); idx <- idx[order(-sc[idx]), , drop = FALSE]
  keep <- matrix(numeric(0), 0, 2)
  for (k in seq_len(nrow(idx))) { p <- idx[k, ]
    if (!nrow(keep) || !any(abs(keep[, 1] - p[1]) < 11 & abs(keep[, 2] - p[2]) < 11)) keep <- rbind(keep, p) }
  data.frame(row = keep[, 1] + rows[1] - 1, col = keep[, 2] + cols[1] - 1,
             score = sc[cbind(keep[, 1], keep[, 2])])
}

solidness <- function(G, p, q) {
  d <- sqrt((q$col - p$col)^2 + (q$row - p$row)^2); if (d < 16) return(0.5)
  t <- seq(7 / d, 1 - 7 / d, length.out = 40)
  xs <- round(p$col + t * (q$col - p$col)); ys <- round(p$row + t * (q$row - p$row))
  mean(mapply(function(x, y) min(G[(y - 1):(y + 1), (x - 1):(x + 1)]) < 0.78, xs, ys))
}

# grid: data.frame(st, x) station vs pixel x of gridlines; yticks: data.frame(v, y)
# log_y = TRUE interpolates log10(value) between ticks (for log axes)
digitize_traverse <- function(png_file, rows, cols, grid, yticks, exclude = list(),
                              solid_step = 0.5, log_y = FALSE, score_min = 0.22) {
  G <- load_gray(png_file)
  pk <- detect_markers(G, rows, cols, score_min)
  for (b in exclude) pk <- pk[!(pk$col >= b[1] & pk$col <= b[2] & pk$row >= b[3] & pk$row <= b[4]), ]
  x2st <- function(x) approx(grid$x, grid$st, x, rule = 2)$y
  y2v <- function(y) { if (log_y) 10^approx(yticks$y, log10(yticks$v), y, rule = 2)$y
                       else approx(yticks$y, yticks$v, y, rule = 2)$y }
  pk$st <- x2st(pk$col); pk$v <- y2v(pk$row)
  pk$slot <- round(pk$st / solid_step) * solid_step
  slots <- sort(unique(pk$slot))
  cands <- lapply(slots, function(s) pk[pk$slot == s, ])
  best <- vector("list", length(slots)); prev <- NULL
  for (i in seq_along(slots)) {
    ci <- cands[[i]]; cost <- numeric(nrow(ci)); from <- integer(nrow(ci))
    if (i > 1) for (a in seq_len(nrow(ci))) {
      sc <- sapply(seq_len(nrow(cands[[i - 1]])), function(b) prev[b] + solidness(G, cands[[i - 1]][b, ], ci[a, ]))
      from[a] <- which.max(sc); cost[a] <- max(sc) }
    best[[i]] <- list(cost = cost, from = from); prev <- cost }
  sel <- integer(length(slots)); sel[length(slots)] <- which.max(best[[length(slots)]]$cost)
  for (i in rev(seq_len(length(slots) - 1))) sel[i] <- best[[i + 1]]$from[sel[i + 1]]
  solid <- do.call(rbind, lapply(seq_along(slots), function(i) cands[[i]][sel[i], ]))
  rest <- do.call(rbind, lapply(seq_along(slots), function(i) cands[[i]][-sel[i], ]))
  list(G = G, detections = pk, solid = solid[order(solid$st), ], dashed = rest[order(rest$st), ],
       x2st = x2st, y2v = y2v)
}

write_trace_overlay <- function(res, rows, cols, file, extra_dashed = NULL) {
  G <- res$G; R <- array(G[rows[1]:rows[2], cols[1]:cols[2]], c(rows[2] - rows[1] + 1, cols[2] - cols[1] + 1, 3))
  seg <- function(p, q, col) { n <- ceiling(sqrt(sum((q - p)^2))); for (t in seq(0, 1, length.out = n + 1)) {
    y <- round(p[2] + t * (q[2] - p[2])); x <- round(p[1] + t * (q[1] - p[1]))
    if (y >= 1 && x >= 1 && y < dim(R)[1] && x < dim(R)[2]) for (k in 1:3) R[y:(y + 1), x:(x + 1), k] <<- col[k] } }
  tr <- function(df, col) if (nrow(df) > 1) for (i in seq_len(nrow(df) - 1))
    seg(c(df$col[i] - cols[1] + 1, df$row[i] - rows[1] + 1), c(df$col[i + 1] - cols[1] + 1, df$row[i + 1] - rows[1] + 1), col)
  tr(res$solid, c(1, 0, 0)); tr(res$dashed, c(0, 0.3, 1))
  writePNG(R, file)
}
