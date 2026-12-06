# Interactive 3D viewer (plotly + a small JavaScript control panel): DEM, faults, fissures, wells, our sampling
# sites, White (1964) traverse lines, a vertical resistivity "curtain" under each traverse, and every digitized
# traverse layer (resistivity points at two nominal depths, gravity, magnetics, self-potential).
#
#   source("scripts/analysis/build_3d_viewer.R"); build_3d_viewer()
#
# The HTML file is self-contained. A side panel (not plotly menus) controls: which traverse is shown (and zooms
# to it), which layers are on, DEM opacity, vertical exaggeration, and preset views. Color bars appear only for
# layers that are switched on. The panel also explains how to read each layer and what the curtain is NOT.
#
# Reads the GeoPackages written by the traverse digitizing scripts (EPSG:26911), so re-running after adding a
# traverse picks it up automatically. Coordinates are metres east/north of the south-west corner of the
# clipped area (origin in the title, UTM 11N).
#
# CURTAIN: only two apparent-resistivity depths exist per station (a = 100 ft and a = 200 ft). The curtain is
# therefore two blocks, not an interpolated section: the a = 100 ft value from the surface to 22.9 m and the
# a = 200 ft value from 22.9 m to 38.1 m. Depths are NOMINAL (Wenner a/2, unverified), not inverted depths.
# Between stations the colors are interpolated along the line only.

.viewer_js <- r"---(
function(el, x, data) {
  var gd = el, D = data.dims, L = data.layers;
  var on = {}; L.forEach(function(l) { on[l.id] = l.on; });
  var sel = data.initial || "All", ve = data.ve;
  var only = null; var hidName = [];
  el.style.position = "relative";

  function norm(v, mid) { return (v - mid) / D.mx; }
  function camera(b, mode) {
    var cx = norm((b[0] + b[1]) / 2, D.xmid), cy = norm((b[2] + b[3]) / 2, D.ymid), cz = norm((b[4] + b[5]) / 2, D.zmid) * ve;
    var ext = Math.max(norm(b[1], b[0]), norm(b[3], b[2]), 0.05);
    var d = Math.max(0.25, 1.5 * ext);
    if (mode === "top") return {center: {x: cx, y: cy, z: cz}, eye: {x: cx, y: cy - 0.001, z: Math.max(0.5, 1.7 * ext + 0.4)}};
    if (mode === "side") return {center: {x: cx, y: cy, z: cz}, eye: {x: cx + 0.1 * d, y: cy - d, z: cz + 0.12 * d}};
    return {center: {x: cx, y: cy, z: cz}, eye: {x: cx + 0.15 * d, y: cy - 0.75 * d, z: cz + 1.0 * d}};
  }
  function boundsFor(s) { return (s !== "All" && data.bounds[s]) ? data.bounds[s] : data.bounds.All; }
  function view(mode) { Plotly.relayout(gd, {"scene.camera": camera(boundsFor(sel), mode)}); }

  function apply() {
    var vis = [], cax = {};
    for (var i = 0; i < gd.data.length; i++) {
      var m = gd.data[i].meta || {};
      var ok = (on[m.layer] !== false) && (m.tid === "" || (only ? only.indexOf(m.tid) >= 0 : (sel === "All" || m.tid === sel)));
      if (hidName.indexOf(gd.data[i].name) >= 0) ok = false; vis.push(ok); if (ok && m.cax) cax[m.cax] = 1;
    }
    Plotly.restyle(gd, {visible: vis});
    var names = ["coloraxis", "coloraxis2", "coloraxis3", "coloraxis4", "coloraxis5", "coloraxis6"], act = names.filter(function(n) { return cax[n]; }), upd = {};
    names.forEach(function(n) { upd[n + ".showscale"] = !!cax[n]; var k = act.indexOf(n); if (k >= 0) upd[n + ".colorbar.y"] = 0.86 - k * 0.19; });
    Plotly.relayout(gd, upd);
    info.innerHTML = sel === "All" ? data.info.All : data.info[sel];
  }

  // ---- camera helpers: the scroll wheel zooms toward the camera centre, so we let the user move the centre ----
  function getCam() { var c; try { c = gd._fullLayout.scene._scene.getCamera(); } catch (e) { c = (gd.layout.scene || {}).camera; }
    c = c || {eye: {x: 1.25, y: 1.25, z: 1.25}, center: {x: 0, y: 0, z: 0}}; return JSON.parse(JSON.stringify({eye: c.eye, center: c.center, up: c.up || {x: 0, y: 0, z: 1}})); }
  function setCam(c) { Plotly.relayout(gd, {"scene.camera": c}); }
  function V(a, b, k) { return {x: a.x + k * b.x, y: a.y + k * b.y, z: a.z + k * b.z}; }
  function cross(a, b) { return {x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x}; }
  function unit(a) { var l = Math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) || 1; return {x: a.x / l, y: a.y / l, z: a.z / l}; }
  function zoomBy(f) { var c = getCam(), v = V(c.eye, c.center, -1); c.eye = V(c.center, v, f); setCam(c); }
  function panBy(sx, sy) { var c = getCam(), fw = unit(V(c.center, c.eye, -1)), rt = unit(cross(fw, c.up)), up = cross(rt, fw), dist = Math.sqrt(Math.pow(c.eye.x - c.center.x, 2) + Math.pow(c.eye.y - c.center.y, 2) + Math.pow(c.eye.z - c.center.z, 2));
    var d = V(V({x: 0, y: 0, z: 0}, rt, sx * 0.18 * dist), up, sy * 0.18 * dist); c.center = V(c.center, d, 1); c.eye = V(c.eye, d, 1); setCam(c); }
  function recenterAt(x, y, z) { var c = getCam(), n = {x: norm(x, D.xmid), y: norm(y, D.ymid), z: norm(z, D.zmid) * ve}, d = V(n, c.center, -1); c.center = n; c.eye = V(c.eye, d, 1); setCam(c); }

  // ---- shift the Plate 2 sections along east-west so each drawn fault meets the White trace (x only; the arrays are rebuilt from the originals) ----
  var origX = {}, origY = {};
  function setShift(aligned) { for (var i = 0; i < gd.data.length; i++) { var m = gd.data[i].meta || {}; if (m.shift === undefined || m.shift === null) continue;
      if (!origX[i]) { origX[i] = Array.prototype.slice.call(gd.data[i].x); origY[i] = Array.prototype.slice.call(gd.data[i].y); }
      var nx = origX[i].map(function(v, j) { var sft = Array.isArray(m.shift) ? m.shift[j] : m.shift; return v + (aligned ? (sft || 0) : 0); });
      var ny = origY[i].map(function(v, j) { var sft = Array.isArray(m.shifty) ? m.shifty[j] : m.shifty; return v + (aligned ? (sft || 0) : 0); }); Plotly.restyle(gd, {x: [nx], y: [ny]}, [i]); } }

  // ---- panel ----
  var css = document.createElement("style");
  css.textContent = ".sp{position:absolute;top:8px;left:8px;width:292px;max-height:96%;overflow-y:auto;background:rgba(255,255,255,.93);border:1px solid #bbb;border-radius:6px;font:12px/1.4 Segoe UI,Arial,sans-serif;color:#222;z-index:10;padding:8px 10px}" +
    ".sp h4{margin:8px 0 3px;font-size:12px;text-transform:uppercase;letter-spacing:.04em;color:#555}.sp label{display:block;cursor:pointer;margin:1px 0}" +
    ".sp .sw{display:inline-block;width:18px;height:8px;margin:0 6px 0 3px;vertical-align:middle;border-radius:2px}.sp button{margin:2px 3px 2px 0;padding:2px 7px;font-size:11px;cursor:pointer}" +
    ".sp select{width:100%;font-size:12px}.sp .note{background:#f4f4ef;border-left:3px solid #999;padding:4px 6px;margin:4px 0;font-size:11.5px}.sp .info{background:#eef5f2;border-left:3px solid #1b9e77;padding:4px 6px;margin:4px 0}" +
    ".sp .src{font-size:10.5px;color:#666;margin:0 0 2px 2px}.sp details{margin:4px 0}.sp summary{cursor:pointer;font-weight:600}.sp input[type=range]{width:150px;vertical-align:middle}";
  document.head.appendChild(css);
  var p = document.createElement("div"); p.className = "sp";
  var h = "<b style='font-size:13px'>Steamboat Springs 3D viewer</b> <button id='sp_hide' style='float:right'>hide</button><div id='sp_body'>";
  h += "<h4>Traverse</h4><select id='sp_trav'><option>All</option>" + data.ids.map(function(t) { return "<option>" + t + "</option>"; }).join("") + "</select>";
  h += "<button id='sp_side'>Zoom (oblique)</button><button id='sp_top'>Top-down</button><button id='sp_all'>Whole area</button>";
  h += "<div class='info' id='sp_info'></div>";
  h += "<h4>Camera</h4><div><button id='sp_rot'><b>Rotate</b></button><button id='sp_pan'>Pan (drag moves view)</button></div>" +
       "<div><button id='sp_zi'>Zoom +</button><button id='sp_zo'>Zoom -</button><button id='sp_l'>&larr;</button><button id='sp_r'>&rarr;</button><button id='sp_u'>&uarr;</button><button id='sp_d'>&darr;</button></div>" +
       "<label><input type='checkbox' id='sp_click' checked> Click a point to make it the zoom center</label>" +
       "<div class='src'>Scroll zooms toward the center. Click anything (terrain, curtain, fault, well) to move the center there, then scroll. Keys: arrows pan, + / - zoom.</div>";
  var groups = data.groups;
  groups.forEach(function(g) {
    h += "<h4>" + g.title + "</h4><div class='src'>" + g.sub + "</div>";
    g.ids.forEach(function(id) { var l = L.filter(function(z) { return z.id === id; })[0]; if (!l) return;
      h += "<label><input type='checkbox' data-l='" + id + "'" + (l.on ? " checked" : "") + "><span class='sw' style='background:" + l.color + "'></span>" + l.label + "</label>"; });
  });
  h += "<h4>Display</h4><div>Terrain opacity <input type='range' id='sp_op' min='0' max='100' value='60'></div>" +
       "<div>Vertical exaggeration <input type='range' id='sp_ve' min='1' max='8' step='0.5' value='" + ve + "'> <span id='sp_vev'>" + ve + "x</span></div>";
  h += "<details><summary>How to read this</summary>" +
    "<div class='note'><b>Mouse:</b> drag = rotate (or pan, if Pan is selected), scroll = zoom toward the center. Click any point to move the center there, so you can zoom into any spot. Hover for values. Pick a traverse above to zoom to it.</div>" +
    "<div class='note'><b>Resistivity</b> (purple to yellow): purple = low = conductive ground (clay-rich altered rock or hot, salty water). Yellow = high = resistive (dry rock, sinter, or steam). A low value alone cannot say which.</div>" +
    "<div class='note'><b>The colored curtain is not a cross-section.</b> Only two depths were measured per station (electrode spacing 100 and 200 ft), so it is two blocks: top block 0 to 23 m, lower block 23 to 38 m. Depths are nominal, not inverted. Nothing is known below 38 m.</div>" +
    "<div class='note'><b>Profile curves</b> (magnetics, gravity, self-potential): each profile is drawn as a line above its traverse. Height shows how far a station is from that traverse's median, on one scale per data type (hover gives the value and scale), with a thin grey baseline at the median. Anomalies near a fault trace are suggestive only; no geophysical model has been fitted.</div>" +
    "<div class='note'><b>Gravity, magnetics, self-potential</b> are dots just above the ground, red/blue = positive/negative on the color scale (see the color bar).</div>" +
    "<div class='note'><b>Cross sections</b> are scans of White (1968) Plate 2 boxes, placed so the hole (GS-1, South Steamboat well, GS-5, GS-3) sits at its known position. The plate does not print the section direction. For the Main Terrace boxes the direction that best lines the drawn faults up with the White trace is about 80 degrees, which is also perpendicular to the local fault strike (Nevada Thermal No.1 and Steamboat Creek lie at the right-hand end at the expected distances, and the GS-3 to GS-4 spacing matches). The same rule gives about 120 degrees (WNW-ESE) for the Low Terrace boxes, where the trace strikes northeast; that fits at least as well as east-west but is inferred, not confirmed. The ALIGN box moves each section along its line so that the drawn fault closest to the White trace meets it exactly (shifts are listed in section_fault_alignment.csv). Black and blue markers show where the fault drawn on the section meets the ground and where the White-traced fault crosses the same line; diamonds mark where the traced sinter outline (the sinter/alluvium contact) crosses the line. Unit names on the sections are the ones printed on the plate. The colored strip at each hole is the drill log from White's tables (sinter yellow, alluvium tan, granodiorite red, Kate Peak volcanics purple), so the plate's drawn contacts can be compared with logged contact depths.</div>" +
    "<div class='note'><b>Geologic maps</b> are black-and-white scans draped on the terrain, positioned by your ArcGIS georeference (about the same accuracy as the plate).</div>" +
    "<div class='note'><b>Fault planes</b> are a projection, not a mapped surface: each Dhakal trace is extended down-dip at the White (1964) zone-level dip (50 degrees east, a minimum) to a fixed depth, assuming constant dip. Pleasant Valley and Steamboat Knob faults have no dip on record, so only their traces are drawn. Dhakal et al. (2025) call the faults high-angle but give no dip.</div>" +
    "<div class='note'><b>Thermal imagery</b> is calibrated drone infrared surface (skin) temperature from night flights, averaged to 3 m, not water temperature. The change layer is October minus July on a common grid, so it includes any flight-to-flight alignment error and ambient differences; use it to spot where patterns moved, not as a measured change in ground temperature.</div>" +
    "<div class='note'>Positions of White (1964) data were digitized from the plates and are approximate (tens of metres). Terrain is stretched vertically (slider above).</div></details></div>";
  p.innerHTML = h; el.appendChild(p);
  var info = p.querySelector("#sp_info");

  p.querySelector("#sp_hide").onclick = function() { var b = p.querySelector("#sp_body"), hid = b.style.display === "none"; b.style.display = hid ? "" : "none"; this.textContent = hid ? "hide" : "show"; };
  p.querySelectorAll("input[data-l]").forEach(function(cb) { cb.onchange = function() { var id = cb.getAttribute("data-l"), l = L.filter(function(z) { return z.id === id; })[0]; if (l.mode === "align") { setShift(cb.checked); return; } on[id] = cb.checked;
      if (cb.checked && l.radio) L.forEach(function(o) { if (o.radio === l.radio && o.id !== id) { on[o.id] = false; var c2 = p.querySelector("input[data-l=" + o.id + "]"); if (c2) c2.checked = false; } });
      apply(); }; });
  p.querySelector("#sp_trav").onchange = function() { sel = this.value; apply(); view("oblique"); };
  p.querySelector("#sp_rot").onclick = function() { Plotly.relayout(gd, {"scene.dragmode": "orbit"}); };
  p.querySelector("#sp_pan").onclick = function() { Plotly.relayout(gd, {"scene.dragmode": "pan"}); };
  p.querySelector("#sp_zi").onclick = function() { zoomBy(0.7); }; p.querySelector("#sp_zo").onclick = function() { zoomBy(1.4); };
  p.querySelector("#sp_l").onclick = function() { panBy(-1, 0); }; p.querySelector("#sp_r").onclick = function() { panBy(1, 0); };
  p.querySelector("#sp_u").onclick = function() { panBy(0, 1); }; p.querySelector("#sp_d").onclick = function() { panBy(0, -1); };
  gd.on("plotly_click", function(ev) { if (!p.querySelector("#sp_click").checked || !ev || !ev.points || !ev.points.length) return;
    var q = ev.points[0]; if (typeof q.x === "number" && typeof q.y === "number" && typeof q.z === "number") recenterAt(q.x, q.y, q.z); });
  document.addEventListener("keydown", function(e) { var t = (e.target.tagName || "").toLowerCase(); if (t === "select" || t === "input" || t === "textarea") return;
    var k = e.key; if (k === "ArrowLeft") panBy(-1, 0); else if (k === "ArrowRight") panBy(1, 0); else if (k === "ArrowUp") panBy(0, 1); else if (k === "ArrowDown") panBy(0, -1);
    else if (k === "+" || k === "=") zoomBy(0.7); else if (k === "-" || k === "_") zoomBy(1.4); else return; e.preventDefault(); });
  p.querySelector("#sp_side").onclick = function() { view("oblique"); };
  p.querySelector("#sp_top").onclick = function() { view("top"); };
  p.querySelector("#sp_all").onclick = function() { sel = "All"; p.querySelector("#sp_trav").value = "All"; apply(); view("oblique"); };
  p.querySelector("#sp_op").oninput = function() { var idx = []; gd.data.forEach(function(t, i) { if ((t.meta || {}).layer === "dem") idx.push(i); }); Plotly.restyle(gd, {opacity: this.value / 100}, idx); };
  p.querySelector("#sp_ve").oninput = function() { ve = +this.value; p.querySelector("#sp_vev").textContent = ve + "x";
    Plotly.relayout(gd, {"scene.aspectratio": {x: D.dx / D.mx, y: D.dy / D.mx, z: Math.max(0.05, D.dz / D.mx * ve)}}); view("oblique"); };

  p.querySelector("#sp_trav").value = sel;
  // scripting hook so a script can set the scene without clicking (used for the proposal figure)
  window.svApi = {
    setLayers: function(ids) { L.forEach(function(l) { if (l.mode === "align") return; on[l.id] = ids.indexOf(l.id) >= 0; var c = p.querySelector("input[data-l=" + l.id + "]"); if (c) c.checked = on[l.id]; }); apply(); },
    showTraverses: function(a) { only = a; apply(); },
    hideNames: function(a) { hidName = a; apply(); },
    axesOff: function() { Plotly.relayout(gd, {"scene.xaxis.visible": false, "scene.yaxis.visible": false, "scene.zaxis.visible": false}); },
    hidePanel: function() { p.style.display = "none"; Plotly.relayout(gd, {"title.text": ""}); },
    view: function(b, bearing, elev, k) { var cx = norm((b[0] + b[1]) / 2, D.xmid), cy = norm((b[2] + b[3]) / 2, D.ymid), cz = norm((b[4] + b[5]) / 2, D.zmid) * ve;
      var ext = Math.max(norm(b[1], b[0]), norm(b[3], b[2]), 0.05), d = k * ext, r = bearing * Math.PI / 180, e = elev * Math.PI / 180;
      setCam({center: {x: cx, y: cy, z: cz}, eye: {x: cx + d * Math.cos(e) * Math.sin(r), y: cy + d * Math.cos(e) * Math.cos(r), z: cz + d * Math.sin(e)}, up: {x: 0, y: 0, z: 1}}); },
    ready: function() { return true; }
  };
  apply(); if (sel !== "All") view("oblique");
}
)---"

build_3d_viewer <- function(out_html = "output/viewer/steamboat_3d_viewer.html",
                            dem_file = "data/derived/arcgis_export_26911/dem_2m_mosaic_26911.tif",
                            gpkg_layers = "data/derived/arcgis_export_26911/steamboat_arcgis_layers_26911.gpkg",
                            traverse_dir = "data/derived/arcgis_export_26911/traverses",
                            traverse_lines_gdb = "C:/Projects/Steamboat/Steamboat_ArcGIS/Steamboat/Steamboat.gdb",
                            db_path = "database/geochem_operational.sqlite",
                            tir_dir = "data/derived/thermal_areas", fault_plane_depth_m = 250,
                            bbox = c(261200, 4361900, 264450, 4365500), cell_m = 10, ve = 3, initial_traverse = NULL) {
  suppressPackageStartupMessages({ library(sf); library(terra); library(plotly); library(htmlwidgets); library(jsonlite) })
  source("scripts/analysis/viewer_layers_helpers.R")
  x0 <- bbox[1]; y0 <- bbox[2]
  # ---- DEM -----------------------------------------------------------------------------------
  dem <- crop(rast(dem_file), ext(bbox[1], bbox[3], bbox[2], bbox[4]))
  dem <- aggregate(dem, fact = max(1, round(cell_m / res(dem)[1])), fun = "mean", na.rm = TRUE)
  hs <- shade(terrain(dem, "slope", unit = "radians"), terrain(dem, "aspect", unit = "radians"), angle = 40, direction = 315)
  zm <- as.matrix(dem, wide = TRUE)[nrow(dem):1, , drop = FALSE]
  hm <- as.matrix(hs, wide = TRUE)[nrow(hs):1, , drop = FALSE]
  xs <- xFromCol(dem, seq_len(ncol(dem))) - x0; ys <- rev(yFromRow(dem, seq_len(nrow(dem)))) - y0
  zat <- function(xy) terra::extract(dem, xy, method = "bilinear")[, 1]
  # ---- trace bookkeeping: each trace carries meta = list(tid, layer, cax) read by the JS panel ----
  p <- plot_ly(); seen <- character(); first_of <- function(k) { r <- !(k %in% seen); seen <<- union(seen, k); r }
  addt <- function(tid, layer, ..., cax = NULL, shift = NULL, shifty = NULL) {
    m <- list(tid = tid, layer = layer); if (!is.null(cax)) m$cax <- cax; if (!is.null(shift)) m$shift <- shift; if (!is.null(shifty)) m$shifty <- shifty
    p <<- add_trace(p, ..., meta = m); invisible(NULL) }
  drape <- function(geom_sf, offset = 3, seg = 10) {
    g <- st_zm(st_cast(st_segmentize(st_geometry(geom_sf), seg), "MULTILINESTRING", warn = FALSE)); out <- list()
    for (i in seq_along(g)) for (ln in st_cast(g[i], "LINESTRING", warn = FALSE)) {
      xy <- st_coordinates(ln)[, 1:2, drop = FALSE]
      out[[length(out) + 1]] <- data.frame(x = xy[, 1] - x0, y = xy[, 2] - y0, z = zat(xy) + offset, id = i) }
    out }
  add_lines <- function(parts, layer, name, color, width, text, tid = "") {
    for (d in parts) { d <- d[is.finite(d$z), ]; if (nrow(d) < 2) next
      addt(tid, layer, data = d, x = ~x, y = ~y, z = ~z, type = "scatter3d", mode = "lines", line = list(color = color, width = width),
           name = name, showlegend = FALSE, hoverinfo = "text", text = text[d$id[1]]) } }
  addt("", "dem", x = xs, y = ys, z = zm, surfacecolor = hm, type = "surface", name = "DEM (3DEP, hillshade)",
       colorscale = list(c(0, "#3d3d3d"), c(1, "#f2f2f2")), cmin = 0, cmax = 1, showscale = FALSE, opacity = 0.6,
       showlegend = FALSE, lighting = list(ambient = 0.9, diffuse = 0.3), hovertemplate = "E %{x:.0f} m<br>N %{y:.0f} m<br>Elev %{z:.0f} m<extra>terrain</extra>")
  # ---- vector layers -------------------------------------------------------------------------
  add_planes <- function(sfobj, nm, dip, dipdir, layer, color, who) {
    dvec <- list(E = c(1, 0), W = c(-1, 0), N = c(0, 1), S = c(0, -1))
    for (i in which(is.finite(dip) & dipdir %in% names(dvec))) {
      for (ln in st_cast(st_zm(st_segmentize(st_geometry(sfobj)[i], 20)), "LINESTRING", warn = FALSE)) {
        xy <- st_coordinates(ln)[, 1:2, drop = FALSE]; n <- nrow(xy); if (n < 2) next
        tx <- c(xy[2, 1] - xy[1, 1], xy[3:n, 1] - xy[1:(n - 2), 1], xy[n, 1] - xy[n - 1, 1])[seq_len(n)]
        ty <- c(xy[2, 2] - xy[1, 2], xy[3:n, 2] - xy[1:(n - 2), 2], xy[n, 2] - xy[n - 1, 2])[seq_len(n)]
        nl <- sqrt(tx^2 + ty^2); nx <- ty / nl; ny <- -tx / nl; sg <- sign(nx * dvec[[dipdir[i]]][1] + ny * dvec[[dipdir[i]]][2]); sg[sg == 0] <- 1
        off <- fault_plane_depth_m / tan(dip[i] * pi / 180); z0 <- zat(xy) + 6
        xm <- rbind(xy[, 1] - x0, xy[, 1] + sg * nx * off - x0); ym <- rbind(xy[, 2] - y0, xy[, 2] + sg * ny * off - y0)
        zmx <- rbind(z0, z0 - fault_plane_depth_m)
        addt("", layer, x = xm, y = ym, z = zmx, surfacecolor = matrix(0, 2, n), type = "surface", showscale = FALSE, opacity = 0.35,
             colorscale = list(c(0, color), c(1, color)), cmin = 0, cmax = 1, showlegend = FALSE, hoverinfo = "text",
             text = matrix(sprintf("%s: %s, projected plane, dip %g deg %s to %g m below the trace (assumed constant dip)", nm[i], who, dip[i], dipdir[i], fault_plane_depth_m), 2, n),
             lighting = list(ambient = 1, diffuse = 0)) } } }
  add_labels <- function(sfobj, nm, layer, color, dz = 45) {
    ok <- !is.na(nm); if (!any(ok)) return(invisible(NULL))
    pp <- do.call(rbind, lapply(which(ok), function(i) { g <- st_cast(st_zm(st_geometry(sfobj)[i]), "LINESTRING", warn = FALSE); g <- g[which.max(as.numeric(st_length(g)))]
      st_coordinates(st_cast(st_line_sample(g, sample = 0.5), "POINT"))[1, 1:2, drop = FALSE] }))
    addt("", layer, x = pp[, 1] - x0, y = pp[, 2] - y0, z = zat(pp) + dz, type = "scatter3d", mode = "text", text = nm[ok], textfont = list(size = 11, color = color),
         name = "fault labels", showlegend = FALSE, hoverinfo = "none") }
  dips <- NULL
  lay <- st_layers(gpkg_layers)$name
  if ("Fault_Traces_Dhakal" %in% lay) { f <- st_transform(st_read(gpkg_layers, "Fault_Traces_Dhakal", quiet = TRUE), 26911); f <- f[!st_is_empty(f), ]
    lab <- paste0(ifelse(is.na(f$fault_name), "fault", f$fault_name), " (", ifelse(is.na(f$confidence), "confidence n/a", f$confidence), ")")
    dips <- tryCatch({ con <- DBI::dbConnect(RSQLite::SQLite(), db_path, flags = RSQLite::SQLITE_RO)
      d <- DBI::dbGetQuery(con, "select fault_name, dip_direction, dip_angle_deg from Fault_Traces"); DBI::dbDisconnect(con); d }, error = function(e) NULL)
    f$dip <- NA_real_; f$dipdir <- NA_character_
    if (!is.null(dips)) { k <- match(f$fault_name, dips$fault_name); f$dip <- dips$dip_angle_deg[k]; f$dipdir <- dips$dip_direction[k] }
    lab <- paste0("<b>", lab, "</b><br>trace: Dhakal et al. (2025), digitized by this project<br>", ifelse(is.na(f$dip), "no dip on record (trace only)", paste0("dip ", f$dip, " deg ", f$dipdir, " (minimum, zone-level, White et al. 1964)")))
    add_lines(drape(f, 6), "faults", "Faults", "#d7191c", 5, lab)
    add_labels(f, ifelse(f$fault_name %in% "Main Terrace Fault", "Main Terrace Fault (Dhakal)", NA), "faults", "#b30000")
    add_planes(f, f$fault_name, f$dip, f$dipdir, "faultplanes", "#d7191c", "Dhakal trace")
  }
  # White faults traced in ArcGIS (concealed faults, Steamboat.gdb); same zone-level dip as the Dhakal planes, for comparison
  wl <- do.call(rbind, lapply(c("White_Faulttraces_concealed", "White_Faulttraces_concealed3", "White_Faulttraces_concealed5"), function(n) {
    x <- tryCatch(st_read(traverse_lines_gdb, n, quiet = TRUE), error = function(e) NULL); if (is.null(x) || !nrow(x)) return(NULL)
    x <- st_transform(st_zm(x), 26911); x[!st_is_empty(x), c("Name")] }))
  if (!is.null(wl) && nrow(wl)) {
    keep <- rep(TRUE, nrow(wl)); wl <- wl[order(-as.numeric(st_length(wl))), ]   # drop near-duplicate re-traces of a longer line
    for (i in seq_len(nrow(wl))[-1]) for (j in seq_len(i - 1)) if (keep[j]) { pp <- st_cast(st_segmentize(st_geometry(wl)[i], 10), "POINT"); if (max(as.numeric(st_distance(pp, st_geometry(wl)[j]))) < 15) { keep[i] <- FALSE; break } }
    wl <- wl[keep, ]
    wl$fault_name <- ifelse(is.na(wl$Name) | grepl("^Line [0-9]+$", wl$Name), "White-traced fault segment (unnamed)", wl$Name)
    wdip <- if (!is.null(dips)) dips$dip_angle_deg[match("Main Terrace Fault", dips$fault_name)] else NA_real_; if (!is.finite(wdip)) wdip <- 50
    wl$dip <- wdip; wl$dipdir <- "E"
    wlab <- paste0("<b>", wl$fault_name, "</b> (concealed)<br>trace: White et al. (1964), traced in ArcGIS by this project<br>dip ", wdip, " deg E (minimum, zone-level assumption from White et al. 1964)")
    add_lines(drape(wl, 8), "wfaults", "White faults", "#1f4e9c", 5, wlab)
    add_labels(wl, ifelse(grepl("unnamed", wl$fault_name), NA, "Steamboat Springs Fault Zone (White)"), "wfaults", "#1f4e9c", dz = 70)
    add_planes(wl, wl$fault_name, wl$dip, wl$dipdir, "wfaultplanes", "#1f4e9c", "White trace")
    add_planes(wl, wl$fault_name, base::rep(71, nrow(wl)), wl$dipdir, "wfaultplanes71", "#009e9e", "White trace at the dip drawn on White's sections") }
  if ("ClosedFissureGraphics2_G2F2" %in% lay) { fi <- st_transform(st_read(gpkg_layers, "ClosedFissureGraphics2_G2F2", quiet = TRUE), 26911); fi <- fi[!st_is_empty(fi), ]
    add_lines(drape(fi, 4), "fissures", "Mapped fissures", "#ff7f00", 3, paste0("mapped fissure ", seq_len(nrow(fi)), "<br>digitized in ArcGIS; source map not recorded")) }
  if ("Arcgis_wells_dhakal" %in% lay) { w <- st_zm(st_transform(st_read(gpkg_layers, "Arcgis_wells_dhakal", quiet = TRUE), 26911)); wc <- st_coordinates(w)
    addt("", "wells", x = wc[, 1] - x0, y = wc[, 2] - y0, z = zat(wc) + 6, type = "scatter3d", mode = "markers",
         marker = list(color = "#1b9e77", size = 5, symbol = "diamond"), name = "Wells", showlegend = FALSE, hoverinfo = "text", text = paste("well", w$Wellname)) }
  # our sampling sites and loggers (from the database), labeled
  sites <- tryCatch({ con <- DBI::dbConnect(RSQLite::SQLite(), db_path, flags = RSQLite::SQLITE_RO)
    d <- DBI::dbGetQuery(con, "select name, site_type, latitude, longitude from Locations where latitude is not null and longitude is not null and (name glob 'SB[FWS]_*' or name in ('SBRR','SBGG'))"); DBI::dbDisconnect(con); d },
    error = function(e) NULL)
  if (!is.null(sites) && nrow(sites)) { sp <- st_coordinates(st_transform(st_as_sf(sites, coords = c("longitude", "latitude"), crs = 4326), 26911))
    ok <- sp[, 1] >= bbox[1] & sp[, 1] <= bbox[3] & sp[, 2] >= bbox[2] & sp[, 2] <= bbox[4]; sites <- sites[ok, ]; sp <- sp[ok, , drop = FALSE]
    if (nrow(sites)) addt("", "sites", x = sp[, 1] - x0, y = sp[, 2] - y0, z = zat(sp) + 10, type = "scatter3d", mode = "markers+text",
         marker = list(color = "#6a3d9a", size = 4), text = sites$name, textposition = "top center", textfont = list(size = 9, color = "#6a3d9a"),
         name = "Sampling sites", showlegend = FALSE, hoverinfo = "text", hovertext = paste0(sites$name, " (", sites$site_type, ")")) }
  # thermal imagery: calibrated drone TIR (July, October 2025) and their difference, draped 1.5 m above the 2 m DEM
  tirs <- list(tir_jul = c("tir_july2025_3m_epsg26911.tif", "coloraxis5", "July 2025"), tir_oct = c("tir_october2025_3m_epsg26911.tif", "coloraxis5", "October 2025"),
               tir_diff = c("tir_oct_minus_july_3m_epsg26911.tif", "coloraxis6", "October minus July"))
  demfull <- rast(dem_file)
  for (lid in names(tirs)) { fp <- file.path(tir_dir, tirs[[lid]][1]); if (!file.exists(fp)) next
    tg <- crop(rast(fp), ext(bbox[1], bbox[3], bbox[2], bbox[4])); if (ncell(tg) == 0) next
    tx <- xFromCol(tg, seq_len(ncol(tg))); ty <- yFromRow(tg, seq_len(nrow(tg)))
    tz <- matrix(terra::extract(demfull, cbind(base::rep(tx, times = length(ty)), base::rep(ty, each = length(tx))), method = "bilinear")[, 1] + 1.5, nrow = length(ty), ncol = length(tx), byrow = TRUE)
    tv <- as.matrix(tg, wide = TRUE); tz[is.na(tv)] <- NA
    o <- rev(seq_along(ty))   # ascending north
    unit <- if (lid == "tir_diff") "C change" else "C (surface)"
    addt("", lid, cax = tirs[[lid]][2], x = tx - x0, y = ty[o] - y0, z = tz[o, , drop = FALSE], surfacecolor = tv[o, , drop = FALSE], type = "surface", coloraxis = tirs[[lid]][2],
         opacity = 1, name = tirs[[lid]][3], showlegend = FALSE, hovertemplate = paste0(tirs[[lid]][3], ": %{surfacecolor:.1f} ", unit, " (3 m mean)<extra></extra>"),
         lighting = list(ambient = 1, diffuse = 0)) }
  mesh_layer <- function(layer, m, name, text, opacity = 1, tid = "", shift = NULL, shifty = NULL) addt(tid, layer, shift = shift, shifty = shifty, x = m$x - x0, y = m$y - y0, z = m$z, i = m$tri_i, j = m$tri_j, k = m$tri_k, intensity = m$intensity, type = "mesh3d",
      colorscale = list(c(0, "#000000"), c(1, "#ffffff")), cmin = 0, cmax = 255, showscale = FALSE, opacity = opacity, name = name, showlegend = FALSE, hoverinfo = "text", text = text,
      lighting = list(ambient = 1, diffuse = 0, specular = 0))
  # White (1968) geologic maps you georeferenced (PNG + world file), draped on the DEM; crop = map frame only (no margins or legend)
  wd <- "docs/literature/White papers and plates/"
  for (g in list(list("geomap3", "Lower_Sinter_Terrace_map_Whiteplate3_458-c", c(14, 446, 0, 1042), 2, 2.5, "White (1968) PP 458-C Plate 3: geologic map of the Low Terrace"),
                 list("geomap1", "Lower_Sinter_Terrace_mapzoomout_Whiteplate1_458-c", c(22, 1115, 68, 1192), 8, 0.6, "White (1968) PP 458-C Plate 1: generalized geologic map"))) {
    if (!file.exists(paste0(wd, g[[2]], ".png"))) next
    refined <- "data/derived/white_plate3/plate3_refined_epsg26911.tif"   # Plate 3 with the added south-end control points (plate3_georef_refine.R)
    m <- if (g[[1]] == "geomap3" && file.exists(refined)) raster_drape_mesh(refined, demfull, bbox, cell_m = g[[4]], z_off = g[[5]]) else plate_drape_mesh(paste0(wd, g[[2]], ".png"), paste0(wd, g[[2]], ".pgwx"), g[[3]], demfull, bbox, cell_m = g[[4]], z_off = g[[5]])
    if (m$n_vertices > 0) mesh_layer(g[[1]], m, g[[6]], g[[6]], opacity = 0.95) }
  # White (1968) Plate 2 section boxes: placed from a hole of known position; the direction is east-west (checked for the Main Terrace boxes against
  # Nevada Thermal No.1 and Steamboat Creek, which the plate draws at the right-hand end, and against the GS-3 to GS-4 spacing). Each section is built twice:
  # anchored at its hole, and shifted along its azimuth so the drawn fault lands exactly on the White-traced fault (layers "sections" and "sections_fault").
  dbq <- function(q) { con <- DBI::dbConnect(RSQLite::SQLite(), db_path, flags = RSQLite::SQLITE_RO); d <- DBI::dbGetQuery(con, q); DBI::dbDisconnect(con); d }
  sin_outline <- tryCatch({ w_ <- dbq("select geom_wkt from Mapped_Polygons where feature_type = 'sinter_terrace_outline'")$geom_wkt[1]; st_boundary(st_transform(st_make_valid(st_as_sfc(w_, crs = 4326)), 26911)) }, error = function(e) NULL)
  p2 <- tryCatch(readRDS("output/white_plate2_gray.rds"), error = function(e) NULL)
  sec_info <- NULL
  if (!is.null(p2)) {
    hole <- function(q) { d <- dbq(q); st_coordinates(st_transform(st_sfc(st_point(c(d$longitude[1], d$latitude[1])), crs = 4326), 26911))[1, ] }
    holeq <- function(nm) hole(sprintf("select latitude, longitude from Wells where well_name = '%s' and latitude is not null", nm))
    secs <- list(
      list(id = "gs1", az = 120, label = "White (1968) Pl. 2: Low Terrace and drill hole GS-1 (WNW-ESE, inferred)", cols = c(452, 1010), rows = c(1262, 1427), hole_col = 658, group = "gs1_row", ysurf = 1275,
           xy = hole("select latitude, longitude from Locations where name = 'GS-1' and latitude is not null"), logs = list(list(well = "GS-1", col = 658)),
           faults = list(list(top = c(713, 1307), bottom = c(751, 1425))),
           units = list(c("Granodiorite", 490, 1362), c("Andesitic tuff-breccia dike", 640, 1318), c("Alluvium", 850, 1275), c("Older alluvium", 900, 1370), c("Sodic trachyte flows", 925, 1415))),
      list(id = "ss", az = 120, label = "White (1968) Pl. 2: South Steamboat well (WNW-ESE, inferred)", cols = c(1125, 1692), rows = c(1262, 1417), hole_col = 1295, group = "gs1_row", ysurf = 1272,
           xy = hole("select latitude, longitude from Locations where name = 'South Steamboat Well' and latitude is not null and elevation_m is not null order by location_id desc"),
           logs = list(list(well = "South Steamboat Well", col = 1295)), faults = list(list(top = c(1282, 1293), bottom = c(1306, 1419.6)), list(top = c(1364, 1301), bottom = c(1390, 1419.6))),
           units = list(c("Granodiorite", 1170, 1355), c("Arkose", 1335, 1285), c("Older alluvium", 1500, 1345), c("Sodic trachyte flows", 1610, 1405))),
      list(id = "gs5", az = 80, label = "White (1968) Pl. 2: Main Terrace and drill hole GS-5 (80 deg azimuth)", cols = c(265, 958), rows = c(700, 988), hole_col = 513, group = "gs5_row", ysurf = 746,
           xy = holeq("GS-5"), logs = list(list(well = "GS-5", col = 513)), faults = list(list(top = c(559, 750), bottom = c(663, 987)), list(top = c(664, 792), bottom = c(734, 986))),
           units = list(c("Alluvium", 310, 726), c("Sinter", 565, 748), c("Alluvium", 867, 772), c("Andesite flow breccia", 331, 805), c("Older alluvium", 875, 863), c("Sodic trachyte flows", 881, 920), c("Granodiorite", 370, 941), c("Andesite dike", 473, 978))),
      list(id = "gs348", az = 80, label = "White (1968) Pl. 2: Main Terrace and drill holes GS-3, GS-4 and GS-8 (80 deg azimuth)", cols = c(765, 1810), rows = c(703, 985), hole_col = 1171, group = "gs5_row", ysurf = 742,
           xy = holeq("GS-3"), logs = list(list(well = "GS-3", col = 1171), list(well = "GS-4", col = 1283)), faults = list(list(top = c(1414, 798), bottom = c(1483, 985)), list(top = c(1460, 800), bottom = c(1517, 950))),
           units = list(c("Sinter", 1445, 754), c("Alluvium", 1648, 798), c("Older alluvium", 1645, 851), c("Granodiorite", 1103, 890), c("Sodic trachyte flows", 1661, 946))))
    bad_ <- !vapply(secs, function(sc) all(is.finite(sc$xy)), TRUE); if (any(bad_)) message("Plate 2 section(s) skipped, hole position not in this database: ", paste(vapply(secs[bad_], function(sc) sc$id, ""), collapse = ", ")); secs <- secs[!bad_]
    wlong <- tryCatch({ x <- st_transform(st_zm(st_read(traverse_lines_gdb, "White_Faulttraces_concealed", quiet = TRUE)), 26911); x[which.max(st_length(x)), ] }, error = function(e) NULL)
    ucol <- function(d, u) { c1 <- ifelse(grepl("sinter", d, TRUE), "#f4d03f", ifelse(grepl("alluv", d, TRUE), "#d2b48c", ifelse(grepl("granodior", d, TRUE), "#e57373", ifelse(grepl("kate peak|andes|tuff|trachyt", d, TRUE), "#7e57c2", NA))))
      c2 <- ifelse(u %in% "Qal", "#d2b48c", ifelse(u %in% c("Kgd", "AltKgdpKm"), "#e57373", ifelse(u %in% "Tv", "#7e57c2", "#9e9e9e"))); ifelse(is.na(c1), c2, c1) }
    rows_out <- list(); mk <- list(x = numeric(), y = numeric(), z = numeric(), t = character(), col = character())
    add_section <- function(sc, shift_m, layer, with_markers) {
      az_ <- sc$az * pi / 180; uu <- c(sin(az_), cos(az_)); nn <- c(cos(az_), -sin(az_)); shx <- if (is.finite(shift_m)) shift_m * uu[1] else 0; shy <- if (is.finite(shift_m)) shift_m * uu[2] else 0
      m <- plate2_section_mesh(p2, sc$cols, sc$rows, sc$hole_col, sc$xy, sc$group, azimuth_deg = sc$az, block = 3)
      mesh_layer(layer, m, sc$label, paste0(sc$label, "<br>anchored at its hole (the alignment toggle shifts it ", if (is.finite(shift_m)) sprintf("%.0f m east", shift_m) else "not at all", " so the drawn fault meets the White trace)<br>horizontal scale from the plate bar scale; elevation from the printed ticks"), opacity = 1, shift = shx, shifty = shy)
      lp <- do.call(rbind, lapply(sc$units, function(z) { u <- m$xyz(as.numeric(z[2]), as.numeric(z[3])); data.frame(t = z[1], x = u$x + 3 * nn[1], y = u$y + 3 * nn[2], z = u$z) }))
      addt("", layer, shift = shx, shifty = shy, x = lp$x - x0, y = lp$y - y0, z = lp$z, type = "scatter3d", mode = "text", text = lp$t, textfont = list(size = 9, color = "#222222"), name = "section unit labels (as printed on the plate)", showlegend = FALSE, hoverinfo = "none")
      for (lw in sc$logs) {
        lg <- tryCatch(dbq(sprintf("select l.depth_from_ft, l.depth_to_ft, l.description, l.formation_unit, w.elevation_m from Well_Lithology l join Wells w using(well_id) where w.well_name = '%s' order by l.depth_from_ft", lw$well)), error = function(e) NULL)
        if (!is.null(lg) && nrow(lg) && is.finite(lg$elevation_m[1])) { u0 <- m$xyz(lw$col, 0)
          for (r_ in seq_len(nrow(lg))) addt("", layer, shift = shx, shifty = shy, x = base::rep(u0$x + 2 * nn[1] - x0, 2), y = base::rep(u0$y + 2 * nn[2] - y0, 2), z = lg$elevation_m[1] - c(lg$depth_from_ft[r_], lg$depth_to_ft[r_]) * 0.3048, type = "scatter3d", mode = "lines",
                                             line = list(color = ucol(lg$description[r_], lg$formation_unit[r_]), width = 12), name = "drill log", showlegend = FALSE, hoverinfo = "text",
                                             text = sprintf("%s drill log: %s, %g to %g ft below collar<br>source: logs ingested to the database (White tables; GS-5 from Skalbeck 2001 Table 3)", lw$well, lg$description[r_], lg$depth_from_ft[r_], lg$depth_to_ft[r_])) } }
      if (with_markers && !is.null(sin_outline)) { ln2 <- st_sfc(st_linestring(rbind(sc$xy - 800 * uu, sc$xy + 800 * uu)), crs = 26911)
        ix2 <- suppressWarnings(st_intersection(ln2, sin_outline)); if (length(ix2) && !all(st_is_empty(ix2))) { pc2 <- st_coordinates(st_cast(ix2, "POINT"))
          addt("", layer, x = pc2[, 1] - x0, y = pc2[, 2] - y0, z = zat(pc2[, 1:2, drop = FALSE]) + 3, type = "scatter3d", mode = "markers", marker = list(size = 4, color = "#8c6d1f", symbol = "diamond"),
               name = "sinter contact", showlegend = FALSE, hoverinfo = "text", text = paste0("sinter outline crosses the ", sc$id, " section line here (surface contact, traced in ArcGIS)")) } }
      m }
    vfit <- function(group, slope = -0.0085584) { sc_ <- utils::read.csv("data/raw/arcgis/white_plate2/white_plate2_box_scales.csv"); sc_ <- sc_[sc_$scale_group == group, ]; sc_$yn <- sc_$tick_y_px - slope * sc_$tick_x_px; abs(stats::coef(stats::lm(elev_ft ~ yn, data = sc_))[["yn"]]) }
    mk2 <- list(x = numeric(), y = numeric(), z = numeric(), t = character(), col = character(), shift = numeric(), shifty = numeric())
    for (sc in secs) {
      aza <- sc$az * pi / 180; ua <- c(sin(aza), cos(aza)); ftv <- vfit(sc$group); fth <- 2.70; res_f <- list(); px_l <- matrix(numeric(), 0, 2); dip_l <- numeric()
      for (fl in sc$faults) { dxp <- fl$bottom[1] - fl$top[1]; dyp <- fl$bottom[2] - fl$top[2]; dip <- atan2(dyp * ftv, dxp * fth) * 180 / pi
        xs <- fl$top[1] - (fl$top[2] - sc$ysurf) * dxp / dyp; off_m <- (xs - sc$hole_col) * fth * 0.3048; px <- sc$xy + off_m * ua; cross_m <- NA_real_
        if (!is.null(wlong)) { ln <- st_sfc(st_linestring(rbind(sc$xy - 900 * ua, sc$xy + 900 * ua)), crs = 26911); ix <- suppressWarnings(st_intersection(ln, st_geometry(wlong)))
          if (length(ix) && !all(st_is_empty(ix))) { pc <- st_coordinates(st_cast(ix, "POINT"))[, 1:2, drop = FALSE]; dd <- (pc[, 1] - sc$xy[1]) * ua[1] + (pc[, 2] - sc$xy[2]) * ua[2]; cross_m <- dd[which.min(abs(dd - off_m))] } }
        res_f[[length(res_f) + 1]] <- data.frame(section = sc$id, drawn_fault_dip_deg_E = round(dip, 0), drawn_fault_surface_offset_from_hole_m = round(off_m, 0), white_trace_crossing_offset_from_hole_m = round(cross_m, 0), mismatch_m = round(cross_m - off_m, 0))
        px_l <- rbind(px_l, px); dip_l <- c(dip_l, dip) }
      rf <- do.call(rbind, res_f); k <- which.min(ifelse(is.finite(rf$mismatch_m) & abs(rf$mismatch_m) < 150, abs(rf$mismatch_m), Inf)); shift <- if (is.finite(rf$mismatch_m[k]) && abs(rf$mismatch_m[k]) < 150) rf$mismatch_m[k] else NA_real_
      rf$azimuth_deg <- sc$az; rf$aligned_fault <- seq_len(nrow(rf)) == k & is.finite(shift); rf$shift_applied_by_toggle_m <- ifelse(rf$aligned_fault, shift, NA)
      rows_out[[length(rows_out) + 1]] <- rf
      sh <- if (is.finite(shift)) shift else 0
      for (j in seq_len(nrow(px_l))) { mk2$x <- c(mk2$x, px_l[j, 1] - x0); mk2$y <- c(mk2$y, px_l[j, 2] - y0); mk2$z <- c(mk2$z, zat(px_l[j, , drop = FALSE]) + 3); mk2$t <- c(mk2$t, sprintf("drawn fault %.0f deg E", dip_l[j])); mk2$col <- c(mk2$col, "#000000"); mk2$shift <- c(mk2$shift, sh * ua[1]); mk2$shifty <- c(mk2$shifty, sh * ua[2])
        cm <- rf$white_trace_crossing_offset_from_hole_m[j]; if (is.finite(cm)) { cpt <- sc$xy + cm * ua; mk$x <- c(mk$x, cpt[1] - x0); mk$y <- c(mk$y, cpt[2] - y0); mk$z <- c(mk$z, zat(matrix(cpt, 1)) + 3); mk$t <- c(mk$t, "White trace"); mk$col <- c(mk$col, "#1f4e9c") } }
      add_section(sc, shift, "sections", TRUE) }
    if (length(mk2$x)) addt("", "sections", shift = mk2$shift, shifty = mk2$shifty, x = mk2$x, y = mk2$y, z = mk2$z, type = "scatter3d", mode = "markers+text", marker = list(size = 5, color = "#000000"), text = mk2$t, textposition = "top center",
                            textfont = list(size = 10, color = "#000000"), name = "drawn fault markers", showlegend = FALSE, hoverinfo = "text", hovertext = mk2$t)
    mk <- lapply(mk, unique); if (length(mk$x)) addt("", "sections", x = mk$x, y = mk$y, z = mk$z, type = "scatter3d", mode = "markers+text", marker = list(size = 5, color = mk$col), text = mk$t, textposition = "top center",
                           textfont = list(size = 10, color = mk$col), name = "section fault markers", showlegend = FALSE, hoverinfo = "text", hovertext = mk$t)
    sec_info <- do.call(rbind, rows_out); dir.create("data/derived/white_plate2", showWarnings = FALSE, recursive = TRUE)
    utils::write.csv(sec_info, "data/derived/white_plate2/section_fault_alignment.csv", row.names = FALSE) }

  # sinter outlines (ArcGIS tracing), draped
  mp <- tryCatch(dbq("select polygon_name, feature_type, geom_wkt from Mapped_Polygons where feature_type like 'sinter%'"), error = function(e) NULL)
  if (!is.null(mp) && nrow(mp)) { sp_ <- st_transform(st_sfc(lapply(mp$geom_wkt, function(w) st_as_sfc(w, crs = 4326)[[1]]), crs = 4326), 26911)
    bd <- st_cast(st_boundary(st_make_valid(sp_)), "MULTILINESTRING"); add_lines(drape(st_sf(geometry = bd), 3), "sinter", "Sinter outlines", "#8c6d1f", 2, paste("sinter outline:", mp$polygon_name)) }
  # wells and boreholes from the database that fall inside the DEM, and auger holes
  wdb <- tryCatch(dbq("select v.well_name, v.well_role, v.feature_group, v.latitude, v.longitude, v.elevation_m, w.total_depth from vw_wells_gis v join Wells w on w.well_id = v.well_id where v.latitude is not null and v.longitude is not null"), error = function(e) { message("WARNING: database wells not drawn: ", conditionMessage(e)); NULL })
  if (!is.null(wdb) && nrow(wdb)) { wp <- sf_project("EPSG:4326", "EPSG:26911", cbind(wdb$longitude, wdb$latitude)); inb <- wp[, 1] >= bbox[1] & wp[, 1] <= bbox[3] & wp[, 2] >= bbox[2] & wp[, 2] <= bbox[4]
    wdb <- wdb[inb, ]; wp <- wp[inb, , drop = FALSE]; isaug <- grepl("auger", wdb$well_name, ignore.case = TRUE)
    zc <- zat(wp) + 4
    hov <- sprintf("%s<br>role: %s (%s)<br>depth recorded: %s<br>DEM elevation %.0f m", wdb$well_name, wdb$well_role, wdb$feature_group, ifelse(is.na(wdb$total_depth), "n/a", paste0(round(wdb$total_depth), " (feet assumed)")), zc - 4)
    cols <- c(production = "#e31a1c", injection = "#1f78b4", monitoring = "#33a02c", domestic = "#ff7f00", abandoned = "#777777", resort_spa = "#6a3d9a", eruption_pipe = "#b15928", historical_exploration = "#a6761d", unknown = "#999999")
    cc <- unname(cols[wdb$feature_group]); cc[is.na(cc)] <- "#999999"
    if (any(!isaug)) addt("", "wellsdb", x = wp[!isaug, 1] - x0, y = wp[!isaug, 2] - y0, z = zc[!isaug], type = "scatter3d", mode = "markers", marker = list(size = 3.5, color = cc[!isaug], line = list(width = 0)),
                          name = "Wells (database)", showlegend = FALSE, hoverinfo = "text", text = hov[!isaug])
    if (any(isaug)) addt("", "augers", x = wp[isaug, 1] - x0, y = wp[isaug, 2] - y0, z = zc[isaug], type = "scatter3d", mode = "markers", marker = list(size = 5, color = "#00cccc", symbol = "x"),
                         name = "Auger holes", showlegend = FALSE, hoverinfo = "text", text = hov[isaug])
    dd <- !is.na(wdb$total_depth) & wdb$total_depth > 0 & wdb$total_depth < 4000
    for (i in which(dd)) addt("", "welltraces", x = base::rep(wp[i, 1] - x0, 2), y = base::rep(wp[i, 2] - y0, 2), z = c(zc[i] - 4, zc[i] - 4 - wdb$total_depth[i] * 0.3048), type = "scatter3d", mode = "lines",
                              line = list(color = cc[i], width = 2), name = "Hole trace", showlegend = FALSE, hoverinfo = "text", text = paste0(hov[i], "<br>vertical trace, no deviation survey")) }
  # Steamboat Creek, Steamboat Ditch and Crane Ditch (USGS NHD flowlines, draped) and a schematic water table that follows them
  nhd <- tryCatch(st_transform(st_zm(fetch_nhd_flowlines()), 26911), error = function(e) NULL)
  wt_nodes <- NULL
  if (!is.null(nhd)) {
    sty <- list("Steamboat Creek" = list(col = "#26c6da", w = 6, dash = "solid"), "Steamboat Ditch" = list(col = "#80deea", w = 4, dash = "dash"), "Crane Ditch" = list(col = "#00838f", w = 4, dash = "dot"))
    nhd <- nhd[!is.na(nhd$gnis_name) & nhd$gnis_name %in% names(sty), ]; nhd <- nhd[!st_is_empty(nhd), ]
    xyb <- st_bbox(c(xmin = bbox[1], ymin = bbox[2], xmax = bbox[3], ymax = bbox[4]), crs = st_crs(26911)); nhd <- suppressWarnings(st_intersection(nhd, st_as_sfc(xyb)))
    nodes <- list()
    for (nm in names(sty)) { g <- nhd[nhd$gnis_name == nm, ]; if (!nrow(g)) next
      for (i in seq_len(nrow(g))) for (ln in st_cast(st_zm(st_geometry(g)[i]), "LINESTRING", warn = FALSE)) {
        xy <- st_coordinates(st_segmentize(ln, 10))[, 1:2, drop = FALSE]; z <- zat(xy) + 1.5; ok <- is.finite(z); if (sum(ok) < 2) next
        addt("", "streams", x = xy[ok, 1] - x0, y = xy[ok, 2] - y0, z = z[ok], type = "scatter3d", mode = "lines", line = list(color = sty[[nm]]$col, width = sty[[nm]]$w, dash = sty[[nm]]$dash),
             name = nm, showlegend = FALSE, hoverinfo = "text", text = paste0(nm, " (USGS NHD flowline, schematic)"))
        k <- seq(1, nrow(xy), by = 4); nodes[[length(nodes) + 1]] <- data.frame(x = xy[k, 1], y = xy[k, 2], z = z[k] - 1.5 - 0.5, src = nm) } }
    wt_nodes <- do.call(rbind, nodes)
    # label each line once
    for (nm in names(sty)) { g <- nhd[nhd$gnis_name == nm, ]; if (!nrow(g)) next; gl <- st_cast(st_zm(st_geometry(g)), "LINESTRING", warn = FALSE); gl <- gl[which.max(as.numeric(st_length(gl)))]
      pp <- st_coordinates(st_cast(st_line_sample(gl, sample = 0.5), "POINT"))[1, 1:2, drop = FALSE]
      addt("", "streams", x = pp[, 1] - x0, y = pp[, 2] - y0, z = zat(pp) + 25, type = "scatter3d", mode = "text", text = nm, textfont = list(size = 11, color = sty[[nm]]$col), name = "stream labels", showlegend = FALSE, hoverinfo = "none") } }
  # water table: inverse-distance interpolation of (a) the creek and ditch surface elevations and (b) static water levels from wells
  wl <- tryCatch(dbq("select w.well_name, w.latitude, w.longitude, o.depth_to_water, o.method, o.timestamp from Water_Level_Observations o join Wells w using(well_id) where w.latitude is not null and w.longitude is not null and o.depth_to_water is not null and o.method in ('driller_report', 'sounding_tape') order by o.timestamp"), error = function(e) NULL)
  if (!is.null(wt_nodes) && !is.null(wl) && nrow(wl)) {
    wl <- wl[!duplicated(wl$well_name, fromLast = TRUE), ]; wp2 <- sf_project("EPSG:4326", "EPSG:26911", cbind(wl$longitude, wl$latitude))
    inb <- wp2[, 1] >= bbox[1] & wp2[, 1] <= bbox[3] & wp2[, 2] >= bbox[2] & wp2[, 2] <= bbox[4]; wl <- wl[inb, ]; wp2 <- wp2[inb, , drop = FALSE]
    wpts <- data.frame(x = wp2[, 1], y = wp2[, 2], z = zat(wp2) - wl$depth_to_water * 0.3048, src = "well")
    pts_all <- rbind(wt_nodes, wpts); pts_all <- pts_all[is.finite(pts_all$z), ]
    cell <- 40; gxs <- seq(ceiling(bbox[1] / cell) * cell, bbox[3], by = cell); gys <- seq(ceiling(bbox[2] / cell) * cell, bbox[4], by = cell)
    G <- cbind(rep(gxs, times = length(gys)), rep(gys, each = length(gxs))); gz <- zat(G)
    wt <- rep(NA_real_, nrow(G)); dmin <- rep(NA_real_, nrow(G))
    for (i in seq_len(nrow(G))) { d <- sqrt((pts_all$x - G[i, 1])^2 + (pts_all$y - G[i, 2])^2); dmin[i] <- min(d); w_ <- 1 / pmax(d, 20)^2; wt[i] <- sum(w_ * pts_all$z) / sum(w_) }
    wt[!is.finite(gz) | dmin > 700] <- NA; wt <- pmin(wt, gz - 1)   # never above the ground
    WT <- matrix(wt, nrow = length(gys), ncol = length(gxs), byrow = TRUE); GZ <- matrix(gz, nrow = length(gys), ncol = length(gxs), byrow = TRUE)
    addt("", "watertable", x = gxs - x0, y = gys - y0, z = WT, surfacecolor = matrix(0, length(gys), length(gxs)), type = "surface", showscale = FALSE, opacity = 0.45,
         colorscale = list(c(0, "#2b8cbe"), c(1, "#2b8cbe")), cmin = 0, cmax = 1, name = "Water table (schematic)", showlegend = FALSE, hoverinfo = "text",
         text = matrix(ifelse(is.na(WT), "", sprintf("schematic water table about %.0f m below ground (elevation %.0f m)", GZ - WT, WT)), nrow = length(gys)), lighting = list(ambient = 1, diffuse = 0))
    message("Water table from ", sum(pts_all$src != "well"), " creek/ditch nodes and ", sum(pts_all$src == "well"), " wells") }
  # ---- traverse data -------------------------------------------------------------------------
  rd <- function(pat, cols) { fs <- list.files(traverse_dir, pattern = pat, full.names = TRUE); if (!length(fs)) return(NULL)
    do.call(rbind, lapply(fs, function(f) { s <- st_read(f, quiet = TRUE); xy <- st_coordinates(s)[, 1:2, drop = FALSE]
      d <- st_drop_geometry(s)[, intersect(cols, names(s)), drop = FALSE]; d$X <- xy[, 1] - x0; d$Y <- xy[, 2] - y0; d })) }
  R <- rd("_resistivity_z\\.gpkg$", c("trav_id", "station", "res_100ft", "res_200ft", "z_100ft_m", "z_200ft_m", "z_surface_m"))
  G <- rd("_gravity_z\\.gpkg$", c("trav_id", "station", "gravity_observed_mgal", "gravity_corrected_mgal", "z_surface_m"))
  M <- rd("_magnetics_z\\.gpkg$", c("trav_id", "station", "mag_gammas", "z_surface_m"))
  S <- rd("_selfpotential_z\\.gpkg$", c("trav_id", "station", "sp_mv", "z_surface_m"))
  tl <- tryCatch(st_read(traverse_lines_gdb, "white_traverses", quiet = TRUE), error = function(e) NULL)
  ids <- unique(c(R$trav_id, G$trav_id, M$trav_id, S$trav_id)); ids <- ids[order(as.integer(sub("T", "", ids)))]
  sym <- function(v) max(abs(v), na.rm = TRUE)
  rng <- list(g = sym(c(G$gravity_corrected_mgal, G$gravity_observed_mgal)), m = sym(M$mag_gammas), s = sym(S$sp_mv))
  pts <- function(tid, layer, d, z, val, name, axis, size, hov) { ok <- is.finite(val) & is.finite(z); if (!any(ok)) return(invisible(NULL)); d <- d[ok, ]; z <- z[ok]; val <- val[ok]
    addt(tid, layer, cax = axis, x = d$X, y = d$Y, z = z, type = "scatter3d", mode = "markers",
         marker = list(size = size, color = if (axis == "coloraxis") log10(pmax(val, 100)) else val, coloraxis = axis, line = list(width = 0)),
         name = name, showlegend = FALSE, hoverinfo = "text", text = paste0(tid, " station ", d$station, "<br>", hov(d, val))) }
  fmt <- function(v) ifelse(is.na(v), "n/a", format(round(v), big.mark = ","))
  med <- function(v) if (any(is.finite(v))) format(round(stats::median(v, na.rm = TRUE)), big.mark = ",") else "n/a"
  rg <- function(v) if (any(is.finite(v))) paste0(format(round(min(v, na.rm = TRUE)), big.mark = ","), " to ", format(round(max(v, na.rm = TRUE)), big.mark = ",")) else "n/a"
  # profile fences: each geophysical profile drawn as a curve above its traverse (deviation from the traverse median, one shared scale per data type)
  prof_scale <- function(D, col) { m <- max(unlist(tapply(D[[col]], D$trav_id, function(v) max(abs(v - stats::median(v, na.rm = TRUE)), na.rm = TRUE))), na.rm = TRUE); if (is.finite(m) && m > 0) 60 / m else 1 }
  ksc <- list(mag = prof_scale(M, "mag_gammas"), grav = prof_scale(G, "gravity_corrected_mgal"), sp = prof_scale(S, "sp_mv"))
  prof <- function(tid, layer, d, col, k, color, label, unit) { d <- d[is.finite(d[[col]]) & is.finite(d$z_surface_m), ]; if (nrow(d) < 2) return(invisible(NULL)); d <- d[order(d$station), ]
    base <- stats::median(d[[col]]); z0 <- d$z_surface_m + 30
    addt(tid, layer, x = d$X, y = d$Y, z = z0 + (d[[col]] - base) * k, type = "scatter3d", mode = "lines", line = list(color = color, width = 4), name = label, showlegend = FALSE, hoverinfo = "text",
         text = sprintf("%s %s station %s: %s %s (traverse median %s; curve height %.0f m per %s)", tid, label, d$station, round(d[[col]], 1), unit, round(base, 1), 1 / k, unit))
    addt(tid, layer, x = d$X, y = d$Y, z = z0, type = "scatter3d", mode = "lines", line = list(color = "#888888", width = 1), name = paste(label, "baseline"), showlegend = FALSE, hoverinfo = "none") }
  bounds <- list(); info <- list()
  for (tid in ids) {
    bx <- numeric(); by <- numeric(); bz <- numeric()
    if (!is.null(tl) && tid %in% tl$trav_id) { ln <- st_transform(tl[tl$trav_id == tid, ], 26911)
      add_lines(drape(ln, 2), "tlines", "White (1964) traverse lines", "#111111", 3, paste0(tid, " (stations ", ln$from_sta, " to ", ln$to_sta, ")"), tid = tid)
      ctr <- st_coordinates(st_centroid(st_zm(st_geometry(ln))))
      addt(tid, "tlines", x = ctr[, 1] - x0, y = ctr[, 2] - y0, z = zat(ctr) + 25, type = "scatter3d", mode = "text", text = tid, textfont = list(color = "#111111", size = 12),
           name = "Traverse labels", showlegend = FALSE, hoverinfo = "none") }
    r <- R[R$trav_id == tid, ]
    if (nrow(r) >= 2) {
      u <- r[!duplicated(r$station), ]; u <- u[order(u$station), ]
      sa <- sort(unique(r$station)); ip <- function(v) approx(u$station, v, xout = sa, rule = 2)$y
      cx <- ip(u$X); cy <- ip(u$Y); cz <- ip(u$z_surface_m)
      f1 <- is.finite(r$res_100ft); f2 <- is.finite(r$res_200ft)
      c1 <- if (sum(f1) >= 2) approx(r$station[f1], r$res_100ft[f1], xout = sa, rule = 1, ties = "ordered")$y else base::rep(NA_real_, length(sa))
      c2 <- if (sum(f2) >= 2) approx(r$station[f2], r$res_200ft[f2], xout = sa, rule = 1, ties = "ordered")$y else base::rep(NA_real_, length(sa))
      keep <- which(is.finite(c1) | is.finite(c2))
      if (length(keep) >= 2) { sa <- sa[keep]; cx <- cx[keep]; cy <- cy[keep]; cz <- cz[keep]; c1 <- c1[keep]; c2 <- c2[keep]
        d1 <- 22.9; d2 <- 38.1
        zmat <- rbind(cz, cz - d1, cz - d1 - 0.05, cz - d2); xmat <- matrix(base::rep(cx, each = 4), 4); ymat <- matrix(base::rep(cy, each = 4), 4)
        lg <- function(v) ifelse(is.finite(v), log10(pmax(v, 100)), 1)   # 1 = no data (grey end of the color scale)
        cmat <- rbind(lg(c1), lg(c1), lg(c2), lg(c2))
        t1 <- sprintf("%s station %.1f<br>top block (0 to 23 m, a=100 ft): %s ohm-cm", tid, sa, fmt(c1)); t2 <- sprintf("%s station %.1f<br>lower block (23 to 38 m, a=200 ft): %s ohm-cm", tid, sa, fmt(c2))
        tmat <- rbind(t1, t1, t2, t2)
        addt(tid, "curtain", cax = "coloraxis", x = xmat, y = ymat, z = zmat, surfacecolor = cmat, type = "surface", coloraxis = "coloraxis", opacity = 0.95,
             name = "Resistivity curtain (nominal depth)", showlegend = FALSE, hoverinfo = "text", text = tmat, lighting = list(ambient = 1, diffuse = 0))
        bx <- c(bx, cx); by <- c(by, cy); bz <- c(bz, cz, cz - d2) } }
    if (nrow(r)) {
      pts(tid, "res100", r, r$z_100ft_m, r$res_100ft, "Resistivity a=100 ft points", "coloraxis", 3, function(d, v) paste0("a=100 ft: ", round(v), " ohm-cm (plotted 15 m below surface)"))
      pts(tid, "res200", r, r$z_200ft_m, r$res_200ft, "Resistivity a=200 ft points", "coloraxis", 3, function(d, v) paste0("a=200 ft: ", round(v), " ohm-cm (plotted 30 m below surface)"))
      bx <- c(bx, r$X); by <- c(by, r$Y) }
    g <- G[G$trav_id == tid, ]; if (nrow(g)) { pts(tid, "gravity", g, g$z_surface_m + 14, g$gravity_corrected_mgal, "Gravity", "coloraxis2", 4, function(d, v) paste0("corrected: ", round(v, 2), " mGal; observed ", round(d$gravity_observed_mgal, 2))); bx <- c(bx, g$X); by <- c(by, g$Y); bz <- c(bz, g$z_surface_m) }
    m <- M[M$trav_id == tid, ]; if (nrow(m)) { pts(tid, "mag", m, m$z_surface_m + 6, m$mag_gammas, "Magnetics", "coloraxis3", 2.5, function(d, v) paste0(round(v), " gammas")); bx <- c(bx, m$X); by <- c(by, m$Y); bz <- c(bz, m$z_surface_m) }
    s <- S[S$trav_id == tid, ]; if (nrow(s)) { pts(tid, "sp", s, s$z_surface_m + 10, s$sp_mv, "Self-potential", "coloraxis4", 2.5, function(d, v) paste0(round(v), " mV")); bx <- c(bx, s$X); by <- c(by, s$Y); bz <- c(bz, s$z_surface_m) }
    if (nrow(m)) prof(tid, "magprof", m, "mag_gammas", ksc$mag, "#c51b7d", "Magnetics profile", "gammas")
    if (nrow(g)) prof(tid, "gravprof", g, "gravity_corrected_mgal", ksc$grav, "#2166ac", "Gravity profile", "mGal")
    if (nrow(s)) prof(tid, "spprof", s, "sp_mv", ksc$sp, "#8c510a", "Self-potential profile", "mV")
    ok <- is.finite(bx) & is.finite(by); bz <- bz[is.finite(bz)]
    if (sum(ok) >= 1) { pad <- 60; if (!length(bz)) bz <- c(0, 1)
      bounds[[tid]] <- c(min(bx[ok]) - pad, max(bx[ok]) + pad, min(by[ok]) - pad, max(by[ok]) + pad, min(bz) - 10, max(bz) + 10) }
    have <- c(if (nrow(r)) "resistivity", if (nrow(g)) "gravity", if (nrow(m)) "magnetics", if (nrow(s)) "self-potential")
    info[[tid]] <- paste0("<b>", tid, "</b>: ", length(unique(r$station)), " resistivity stations. Top block (a=100 ft) median ", med(r$res_100ft), " ohm-cm (", rg(r$res_100ft),
      "); lower block (a=200 ft) median ", med(r$res_200ft), " (", rg(r$res_200ft), "). Data shown: ", paste(have, collapse = ", "), ".") }
  if (!is.null(tl)) { rest <- st_transform(tl[!(tl$trav_id %in% ids), ], 26911); rest <- rest[!st_is_empty(rest), ]
    if (nrow(rest)) add_lines(drape(rest, 2), "nodata", "Traverse lines without digitized data", "#888888", 2, paste0(rest$trav_id, " (no data digitized yet)")) }
  # ---- proposed ERT survey lines (P1-P5, P3b optional), from the small tracked CSV ----
  ert_csv <- "data/derived/ert_feasibility/proposed_ert_lines_2026-12.csv"
  if (file.exists(ert_csv)) {
    ert <- utils::read.csv(ert_csv, stringsAsFactors = FALSE)
    es <- st_sfc(lapply(seq_len(nrow(ert)), function(i) st_linestring(rbind(c(ert$x0[i], ert$y0[i]), c(ert$x1[i], ert$y1[i])))), crs = 26911)
    et <- sprintf("<b>%s</b> (%s priority)<br>%s m long, %s m electrode spacing, about %s m depth of investigation<br>%s", ert$line_id, ert$priority, ert$length_m, ert$spacing_m, ert$approx_depth_m, ert$purpose)
    for (i in seq_len(nrow(ert))) add_lines(drape(es[i], 4), if (ert$line_id[i] == "P3b") "ert_opt" else "ert", if (ert$line_id[i] == "P3b") "Proposed ERT line (optional)" else "Proposed ERT lines", "#e6007e", 7, et[i])
    em <- cbind((ert$x0 + ert$x1) / 2, (ert$y0 + ert$y1) / 2)
    addt("", "ert", x = em[ert$line_id != "P3b", 1] - x0, y = em[ert$line_id != "P3b", 2] - y0, z = zat(em[ert$line_id != "P3b", , drop = FALSE]) + 40, type = "scatter3d", mode = "text", text = ert$line_id[ert$line_id != "P3b"], textfont = list(size = 15, color = "#e6007e"),
         name = "ERT labels", showlegend = FALSE, hoverinfo = "none")
  }
  # ---- layout: shared color axes; all controls live in the JS panel ----------------------------
  dx <- diff(range(xs)); dy <- diff(range(ys)); dz <- diff(range(zm, na.rm = TRUE)); mx <- max(dx, dy)
  ar <- function(v) list(x = dx / mx, y = dy / mx, z = max(0.05, dz / mx * v))
  cbar <- function(title, y, ticks = NULL) { cb <- list(title = list(text = title, font = list(size = 10)), len = 0.2, thickness = 10, x = 1.0, y = y, yanchor = "middle", tickfont = list(size = 9))
    if (!is.null(ticks)) { cb$tickvals <- log10(ticks); cb$ticktext <- format(ticks, big.mark = ",", scientific = FALSE, trim = TRUE) }; cb }
  p <- layout(p, title = list(text = sprintf("Steamboat Springs 3D (UTM 11N; axes are metres from E %.0f, N %.0f)", x0, y0), font = list(size = 12), x = 0.5, xanchor = "center", y = 0.985),
              showlegend = FALSE,
              scene = list(aspectmode = "manual", aspectratio = ar(ve), xaxis = list(title = "East (m)"), yaxis = list(title = "North (m)"), zaxis = list(title = "Elevation (m)"),
                           camera = list(eye = list(x = 0.1, y = -1.25, z = 0.85))),
              coloraxis = list(colorscale = c(list(list(0, "#b3b3b3"), list(0.2499, "#b3b3b3")), lapply(seq(0, 1, length.out = 11), function(v) list(0.25 + 0.75 * v, viridisLite::viridis(11)[round(v * 10) + 1]))), cmin = 1, cmax = 5,
                         colorbar = cbar("Resistivity (ohm-cm)<br>purple = conductive<br>grey = no data", 0.84, c(100, 1000, 1e4, 1e5))),
              coloraxis2 = list(colorscale = "RdBu", cmin = -rng$g, cmax = rng$g, colorbar = cbar("Gravity (mGal)", 0.6)),
              coloraxis3 = list(colorscale = "RdBu", cmin = -rng$m, cmax = rng$m, colorbar = cbar("Magnetics (gammas)", 0.36)),
              coloraxis4 = list(colorscale = "PuOr", cmin = -rng$s, cmax = rng$s, colorbar = cbar("Self-potential (mV)", 0.12)),
              coloraxis5 = list(colorscale = lapply(seq(0, 1, length.out = 11), function(v) list(v, viridisLite::magma(11)[round(v * 10) + 1])), cmin = 5, cmax = 45, colorbar = cbar("Drone TIR surface<br>temperature (C)", 0.1)),
              coloraxis6 = list(colorscale = "RdBu", reversescale = TRUE, cmin = -10, cmax = 10, colorbar = cbar("Oct minus July (C)<br>blue = cooler in Oct", 0.1)),
              margin = list(r = 90, t = 50)) |> config(displaylogo = FALSE, modeBarButtonsToRemove = c("hoverClosestCartesian", "hoverCompareCartesian"))
  allb <- c(min(xs), max(xs), min(ys), max(ys), min(zm, na.rm = TRUE), max(zm, na.rm = TRUE)); bounds$All <- allb
  info$All <- paste0("<b>All traverses.</b> ", length(ids), " traverses have digitized data (",  paste(ids, collapse = ", "),
                     "). Choose one to zoom in and hide the others; turn off the terrain or lower its opacity to see curtains under steep ground.")
  layers <- list(
    list(id = "dem", label = "Terrain (hillshade)", color = "#bbbbbb", on = TRUE),
    list(id = "faults", label = "Fault traces (11)", color = "#d7191c", on = TRUE),
    list(id = "wells", label = "Wells (Dhakal diagram)", color = "#1b9e77", on = TRUE),
    list(id = "faultplanes", label = "Fault planes, projected down-dip", color = "rgba(215,25,28,.35)", on = FALSE),
    list(id = "wfaults", label = "White fault traces (traced in ArcGIS)", color = "#1f4e9c", on = TRUE),
    list(id = "wfaultplanes", label = "White fault planes at 50 deg E (minimum)", color = "rgba(31,78,156,.35)", on = FALSE),
    list(id = "wfaultplanes71", label = "White fault planes at 71 deg E (median dip drawn on White sections)", color = "rgba(0,158,158,.45)", on = FALSE),
    list(id = "geomap3", label = "Geologic map, Low Terrace (Plate 3, refined georeference)", color = "#d9d9d9", on = FALSE),
    list(id = "geomap1", label = "Geologic map, regional (Plate 1)", color = "#bdbdbd", on = FALSE),
    list(id = "sections", label = "Cross sections anchored at their holes (Plate 2; GS-1, South Steamboat, GS-5, GS-3/4/8)", color = "#f0e68c", on = TRUE),
    list(id = "sections_fault", label = "ALIGN: shift each section so its drawn fault meets the White trace", color = "#a6cee3", on = FALSE, mode = "align"),
    list(id = "sinter", label = "Sinter outlines (ArcGIS tracing)", color = "#8c6d1f", on = TRUE),
    list(id = "streams", label = "Steamboat Creek, Steamboat Ditch, Crane Ditch (USGS NHD)", color = "#26c6da", on = TRUE),
    list(id = "watertable", label = "Water table, schematic (follows creek, ditches and well levels)", color = "rgba(43,140,190,.55)", on = TRUE),
    list(id = "wellsdb", label = "Wells in the database (colored by role)", color = "#e31a1c", on = TRUE),
    list(id = "augers", label = "Auger holes", color = "#00cccc", on = TRUE),
    list(id = "welltraces", label = "Hole traces to recorded depth (vertical)", color = "#555555", on = FALSE),
    list(id = "fissures", label = "Mapped fissures (53)", color = "#ff7f00", on = TRUE),
    list(id = "sites", label = "Our sampling sites and loggers", color = "#6a3d9a", on = TRUE),
    list(id = "ert", label = "Proposed ERT survey lines P1-P5", color = "#e6007e", on = TRUE),
    list(id = "ert_opt", label = "Optional ERT line P3b (repeat of White Traverse 5)", color = "#e6007e", on = TRUE),
    list(id = "tir_jul", label = "Surface temperature, July 2025", color = "linear-gradient(90deg,#000004,#b73779,#fcfdbf)", on = FALSE, radio = "tir"),
    list(id = "tir_oct", label = "Surface temperature, October 2025", color = "linear-gradient(90deg,#000004,#b73779,#fcfdbf)", on = TRUE, radio = "tir"),
    list(id = "tir_diff", label = "Change, October minus July", color = "linear-gradient(90deg,#2166ac,#f7f7f7,#b2182b)", on = FALSE, radio = "tir"),
    list(id = "tlines", label = "Traverse lines and labels", color = "#111111", on = TRUE),
    list(id = "nodata", label = "Traverse lines, no data digitized", color = "#888888", on = FALSE),
    list(id = "curtain", label = "Resistivity curtain (two blocks; grey = no data)", color = "linear-gradient(90deg,#440154,#21908d,#fde725)", on = TRUE),
    list(id = "res100", label = "Resistivity points, a=100 ft (15 m)", color = "#31688e", on = FALSE),
    list(id = "res200", label = "Resistivity points, a=200 ft (30 m)", color = "#35b779", on = FALSE),
    list(id = "gravity", label = "Gravity (Bouguer, regional removed)", color = "linear-gradient(90deg,#2166ac,#f7f7f7,#b2182b)", on = FALSE),
    list(id = "mag", label = "Magnetics (vertical intensity)", color = "linear-gradient(90deg,#2166ac,#f7f7f7,#b2182b)", on = FALSE),
    list(id = "sp", label = "Self-potential", color = "linear-gradient(90deg,#b35806,#f7f7f7,#542788)", on = FALSE),
    list(id = "magprof", label = "Magnetics profile curve (above traverse)", color = "#c51b7d", on = FALSE),
    list(id = "gravprof", label = "Gravity profile curve", color = "#2166ac", on = FALSE),
    list(id = "spprof", label = "Self-potential profile curve", color = "#8c510a", on = FALSE))
  groups <- list(
    list(title = "Base map", sub = "USGS 3DEP elevation model, hillshade", ids = list("dem")),
    list(title = "Dhakal et al. (2025)", sub = "Fault traces and wells digitized from their figures in ArcGIS (no dip given in the paper)", ids = list("faults", "wells")),
    list(title = "Fault planes (projected)", sub = "Dip 50 deg E is a minimum for the Steamboat Springs fault zone (White et al. 1964, PP 458-B pp. B48-B50). White's own Plate 2 sections draw the faults at 67 to 79 deg E, median about 71 (read from the scans, +/- 5). Projection only; constant dip assumed.", ids = list("faultplanes", "wfaultplanes", "wfaultplanes71")),
    list(title = "White (1968) geologic maps and cross sections", sub = "Plate 3 and Plate 1 (PP 458-C) georeferenced by you in ArcGIS and draped on the terrain; Plate 2 sections hang at their hole locations, Main Terrace boxes at 80 degrees, Low Terrace boxes at an inferred 120 degrees (WNW-ESE). Tick the ALIGN box to slide each section along its line until its drawn fault meets the White trace.", ids = list("geomap3", "geomap1", "sections", "sections_fault")),
    list(title = "Surface water and water table", sub = "Creek and ditch lines from the USGS National Hydrography Dataset (schematic routes). The water table is inverse-distance interpolated between the creek and ditch elevations and driller or tape water levels, never above ground, and only within 700 m of data. It is a visualization aid, not a measured surface; thermal and perched water are not separated.", ids = list("streams", "watertable")),
    list(title = "Wells and boreholes (database)", sub = "Every database well and auger hole with a coordinate inside the terrain; depths are as recorded (feet assumed)", ids = list("wellsdb", "augers", "welltraces")),
    list(title = "White et al. (1964) fault traces", sub = "Concealed faults traced from White's plates in ArcGIS by this project", ids = list("wfaults")),
    list(title = "White et al. (1964), USGS PP 458-B", sub = "Geophysical traverses, digitized from the plates: electrical resistivity, gravity, magnetics, self-potential", ids = list("tlines", "nodata", "curtain", "res100", "res200", "gravity", "mag", "sp", "magprof", "gravprof", "spprof")),
    list(title = "Drone thermal imagery (C. Lindsey and O. Callahan)", sub = "Calibrated night-time thermal-infrared mosaics, 7-8 July and 1 Oct 2025 (Lindsey et al. 2026), 3 m means. Pick one at a time.", ids = list("tir_jul", "tir_oct", "tir_diff")),
    list(title = "Proposed ERT survey (2026-12)", sub = "Five proposed resistivity lines on the Lower Sinter Terrace (conditional on access); see the thesis proposal", ids = list("ert", "ert_opt")),
    list(title = "This project", sub = "Sites and loggers from our database; fissures digitized in ArcGIS (original source map not recorded)", ids = list("sites", "fissures", "sinter")))
  p <- onRender(p, .viewer_js, data = list(layers = layers, groups = groups, ids = as.list(ids), initial = if (is.null(initial_traverse)) "All" else initial_traverse, ve = ve,
                                           dims = list(dx = dx, dy = dy, dz = dz, mx = mx, xmid = mean(range(xs)), ymid = mean(range(ys)), zmid = mean(range(zm, na.rm = TRUE))),
                                           bounds = lapply(bounds, as.list), info = info))
  p$sizingPolicy <- htmlwidgets::sizingPolicy(browser.fill = TRUE, padding = 0, viewer.fill = TRUE)
  dir.create(dirname(out_html), recursive = TRUE, showWarnings = FALSE)
  saveWidget(p, file.path(normalizePath(dirname(out_html), mustWork = TRUE), basename(out_html)), selfcontained = TRUE, title = "Steamboat 3D viewer")
  unlink(sub("\\.html$", "_files", out_html), recursive = TRUE)
  message("Wrote ", out_html, " (", round(file.size(out_html) / 1e6, 1), " MB)")
  invisible(out_html)
}
