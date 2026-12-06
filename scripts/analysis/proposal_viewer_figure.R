# Proposal figure from the 3D viewer: terrain, October 2025 thermal-infrared surface, Dhakal faults (red), White's
# fault trace (blue), White traverses T5, T18, T19 and T23 (lines + labels), and the proposed ERT lines P1-P5.
# Nothing else (no wells, sites, sections, geologic map, water table or creek).
#
# build_proposal_viewer_figure() builds the viewer, copies it with a small script that sets the scene through
# window.svApi, captures it with headless Microsoft Edge and trims the result with magick.
# Needs: Edge (checked below), the viewer inputs, data/derived/ert_feasibility/proposed_ert_lines_2026-12.csv.
# View coordinates are metres east/north of the viewer's south-west corner (E 261200, N 4361900).

build_proposal_viewer_figure <- function(out_png = "output/figures/manuscript/viewer_proposed_lines.png",
                                         rebuild_viewer = TRUE, bearing = 200, elev = 38, zoom = 1.6,
                                         box = c(2150, 3100, 150, 1250, 1380, 1480), width = 1800, height = 1200, scale = 2) {
  source("scripts/analysis/build_3d_viewer.R")
  viewer <- "output/viewer/steamboat_3d_viewer.html"
  if (rebuild_viewer || !file.exists(viewer)) build_3d_viewer(out_html = viewer)
  edge <- c("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", "C:/Program Files/Microsoft/Edge/Application/msedge.exe")
  edge <- edge[file.exists(edge)][1]
  if (is.na(edge)) stop("Microsoft Edge not found; install it or capture the viewer manually.")
  html <- readChar(viewer, file.size(viewer), useBytes = TRUE)
  js <- sprintf('<script>(function w(){ if (!window.svApi) { return setTimeout(w, 300); }
    setTimeout(function(){ svApi.setLayers(["dem","faults","wfaults","tir_oct","tlines","ert"]); svApi.showTraverses(["T5","T18","T19","T23"]);
      svApi.hideNames(["fault labels","Proposed ERT line (optional)"]); svApi.axesOff(); svApi.hidePanel(); svApi.view([%s], %s, %s, %s); }, 1500); })();</script>',
    paste(box, collapse = ","), bearing, elev, zoom)
  html <- sub("</body>", paste0(js, "</body>"), html, fixed = TRUE, useBytes = TRUE)
  tmp_dir <- file.path(tempdir(), "viewer_fig"); dir.create(tmp_dir, showWarnings = FALSE)
  page <- file.path(tmp_dir, "scene.html"); writeBin(charToRaw(html), page)
  raw_png <- file.path(tmp_dir, "raw.png"); unlink(raw_png)
  Sys.setenv(CHROMOTE_CHROME = edge)
  b <- chromote::ChromoteSession$new(width = width, height = height, wait_ = TRUE)
  on.exit(try(b$close(), silent = TRUE), add = TRUE)
  b$Emulation$setDeviceMetricsOverride(width = width, height = height, deviceScaleFactor = scale, mobile = FALSE)
  b$Page$navigate(paste0("file:///", gsub("\\\\", "/", normalizePath(page))), wait_ = FALSE)
  ready <- FALSE; t0 <- Sys.time()
  while (!ready && as.numeric(difftime(Sys.time(), t0, units = "secs")) < 240) {
    Sys.sleep(2)
    ready <- isTRUE(tryCatch(b$Runtime$evaluate("!!(window.svApi && document.querySelector('.gl-container canvas') && document.querySelector('.sp') && document.querySelector('.sp').style.display === 'none')")$result$value, error = function(e) FALSE))
  }
  if (!ready) stop("Viewer did not finish loading in 240 s")
  Sys.sleep(8)
  shot <- b$Page$captureScreenshot(format = "png")
  writeBin(jsonlite::base64_dec(shot$data), raw_png)
  img <- magick::image_read(raw_png) |> magick::image_trim(fuzz = 4)
  dir.create(dirname(out_png), recursive = TRUE, showWarnings = FALSE)
  magick::image_write(img, out_png)
  message("Wrote ", out_png, " (", paste(dim(magick::image_info(img)[c("width", "height")]), collapse = " x "), " px)")
  invisible(out_png)
}
