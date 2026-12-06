# `data/raw/hydro/`

USGS National Hydrography Dataset flowlines for Steamboat Creek, Steamboat Ditch and Crane Ditch, cached as `nhd_steamboat_flowlines.gpkg`.

- **Source:** USGS NHD (National Map web service), queried by `fetch_nhd_flowlines()` in `scripts/analysis/viewer_layers_helpers.R`.
- **Use:** creek and ditch lines and the schematic water table in the 3D viewer.
- **Re-downloadable:** the file is a cache and is not tracked in git; delete it to fetch it again.
- **Limits:** NHD routes are schematic and can be off by tens of metres on small ditches.
