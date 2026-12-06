# Batch digitizing of White et al. (1964) traverse panels (T23, T3, T4).
# Everything large stays inside functions; only small data frames are returned.
# Marker-to-curve assignment is automatic (segment darkness) except where noted; check the overlays.

source("scripts/analysis/digitize_traverse_curves.R")
suppressPackageStartupMessages(library(magick))

.numbered_overlay <- function(fp, det, rows, cols, out) {
  im <- image_crop(image_read(fp), sprintf("%dx%d+%d+%d", cols[2] - cols[1] + 1, rows[2] - rows[1] + 1, cols[1], rows[1]))
  for (i in seq_len(nrow(det))) im <- image_annotate(im, as.character(det$id[i]),
    location = sprintf("+%d+%d", det$col[i] - cols[1] - 4, det$row[i] - rows[1] - 26), size = 14, color = "red", boxcolor = "white")
  image_write(im, out)
}

split_curves <- function(G, pk, step = 0.5) {
  pk$slot <- round(pk$st / step) * step; slots <- sort(unique(pk$slot))
  cands <- lapply(slots, function(s) pk[pk$slot == s, ]); best <- vector("list", length(slots)); prev <- NULL
  for (i in seq_along(slots)) { ci <- cands[[i]]; cost <- numeric(nrow(ci)); from <- integer(nrow(ci))
    if (i > 1) for (a in seq_len(nrow(ci))) {
      sc <- sapply(seq_len(nrow(cands[[i - 1]])), function(b) prev[b] + solidness(G, cands[[i - 1]][b, ], ci[a, ]))
      from[a] <- which.max(sc); cost[a] <- max(sc) }
    best[[i]] <- list(cost = cost, from = from); prev <- cost }
  sel <- integer(length(slots)); sel[length(slots)] <- which.max(best[[length(slots)]]$cost)
  for (i in rev(seq_len(length(slots) - 1))) sel[i] <- best[[i + 1]]$from[sel[i + 1]]
  list(solid = do.call(rbind, lapply(seq_along(slots), function(i) cands[[i]][sel[i], ])),
       rest = do.call(rbind, lapply(seq_along(slots), function(i) cands[[i]][-sel[i], ])))
}

# Detect markers and number them (ids ordered by column). Returns detections only.
panel_detect <- function(fp, grid, yt, rows, cols, exclude = list(), score = 0.22, ids_png = NULL) {
  r <- digitize_traverse(fp, rows = rows, cols = cols, grid = grid, yticks = yt, exclude = exclude, score_min = score)
  d <- r$detections[order(r$detections$col), ]; d$id <- seq_len(nrow(d))
  if (!is.null(ids_png)) .numbered_overlay(fp, d, rows, cols, ids_png)
  d
}

# Split cleaned detections into solid / dashed and draw an overlay. Returns small data frames.
panel_split <- function(fp, d, rows, cols, step = 0.5, overlay = NULL, dedupe_dashed = TRUE, despike = TRUE) {
  G <- load_gray(fp); sp <- split_curves(G, d, step)
  S <- sp$solid[order(sp$solid$st), ]; D <- sp$rest[order(sp$rest$st), ]
  if (dedupe_dashed && nrow(D)) D <- D[!sapply(seq_len(nrow(D)), function(i) any(abs(S$col - D$col[i]) <= 8 & abs(S$row - D$row[i]) <= 8)), ]
  if (despike && nrow(D) > 2) { ok <- rep(TRUE, nrow(D))
    for (i in 2:(nrow(D) - 1)) if (D$v[i] > 2.2 * mean(c(D$v[i - 1], D$v[i + 1])) && D$v[i] > 3500) ok[i] <- FALSE
    D <- D[ok, ] }
  if (!is.null(overlay)) write_trace_overlay(list(G = G, solid = S, dashed = D), rows, cols, overlay)
  list(solid = S[, c("st", "v", "col", "row")], dashed = D[, c("st", "v", "col", "row")])
}
