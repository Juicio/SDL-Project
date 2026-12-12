# Final contribution and streetcar extension

Start with `Final_Transit_Streetcar_Report.html`, a portable report with embedded figures and explanations below each figure. It includes the baseline accessibility findings, supporting comparisons, new streetcar overlay, methods, limits, and sources.

Install with `pip install -r abhijith/requirements-final.txt`, then run `python abhijith/run_final.py`. The pipeline reproduces the analysis, applies the verified construction-AOI interpretation, redraws figures, and builds both PDFs.
Dependencies: pandas, numpy, matplotlib, shapely, pyproj. Analysis uses cached official geographic snapshots. The first map redraw requires internet for OpenStreetMap tiles; subsequent redraws use a local cache. Python performs the analysis; no RStudio Knit success is claimed.

## Team integration

`TEAM_REPORT_ADDITION.md` provides proposed methods, results, map caption and discussion for the shared paper. Its image path is relative to this folder. No shared report or teammate files were edited. Adithya retains attribution for his neighborhood types and original streetcar overlay.

## Noah’s dashboard

- `dashboard_blockgroups.csv`: all 727 study areas, 12-character GEOID, original indicators, neighborhood type, candidate/missing-data flags, overlap percentage.
- `dashboard_blockgroups.geojson.gz`: the same records with validated 2010 Census boundaries in EPSG:4326.
- `overlapping_blockgroups.csv`: 24 positive-overlap areas.
- `overlay_summary.csv`: any-overlap, 10%-overlap, and no-overlap summaries. The 10% group is a subset of the any-overlap group; do not add those groups.
- `baseline_comparisons.csv`: indicator-specific sample sizes, Spearman correlations and group medians.
- `source/project_area.geojson`: county project polygon; not stops or a route line.

Preserve GEOID as text, missing accessibility as missing, and whole-block-group household counts as whole-block-group estimates. All 47 candidates are outside this project polygon; this does not measure future network benefits.

## Sources

Retrieved December 12, 2026 UTC:
- County GeoJSON: https://dcgis.org/server/rest/services/Hosted/Streetcar_Area_of_Interest/FeatureServer/0/query?where=1%3D1&outFields=*&outSR=4326&f=geojson
- Census 2010 layer: https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/tigerWMS_Census2010/MapServer/16
  Query: (STATE='31' AND COUNTY IN ('055','153')) OR (STATE='19' AND COUNTY='155'); outFields GEOID,STATE,COUNTY,TRACT,BLKGRP; outSR 4326; f geojson.
- Repository EPA CSV and Adithya’s results/cluster_assignments.csv.

`verification.json` records counts and SHA-256 checksums of geographic source snapshots. Reproduction asserts the existing 47 candidate IDs are unchanged and every study GEOID matches official boundaries. The county polygon is used as published; it has not been verified as the latest route alignment or planned stop configuration.

## Map presentation
Run `python abhijith/redesign_figures.py` after the analysis script to produce the review map style and update the HTML figures. OpenStreetMap tiles provide roads and place names, with attribution on each map; downloaded tiles are cached in source/osm_tiles. The road background is orientation only, not an input to the overlap calculation.

## Verified boundary purpose

The county describes this polygon as roughly a 1,500-foot buffer around the streetcar, created for General Services to view upcoming street closures and restrictions. It is a construction-monitoring area of interest (AOI), not an official passenger-service boundary, route alignment, or walking-access catchment. The overlay is retained only as an exploratory comparison with this county administrative area. Zero overlap does not establish that residents cannot reach or benefit from the streetcar.

Source: https://dcgis.org/server/rest/services/Hosted/Streetcar_Area_of_Interest/FeatureServer/0?f=pjson

GeoJSON files are gzip-compressed for distribution. Python can read them using `gzip.open`; R users can use `gzfile` and sf. Running the pipeline also regenerates the uncompressed dashboard file locally.
