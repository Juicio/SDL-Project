# Abhijith — finalized contribution

Start with [Final_Transit_Employment_Report.pdf](Final_Transit_Employment_Report.pdf) or [HTML](Final_Transit_Employment_Report.html). These present the completed main transit and employment accessibility analysis.

The [streetcar supplementary extension](streetcar/Team_Paper_Addition.pdf) is a separate exploratory idea building on Adithya’s neighborhood overlay. It uses a county construction-monitoring area of interest, not an official passenger-service catchment. It does not establish future streetcar benefits.

Reproduce: `pip install -r abhijith/requirements-final.txt`, then `python abhijith/run_final.py` from the repository root. First map rendering downloads attributed OpenStreetMap tiles. No RStudio Knit claim is made.

Noah can reuse [dashboard data](streetcar/dashboard_blockgroups.csv) and [geographic data](streetcar/dashboard_blockgroups.geojson.gz). See [handoff and sources](streetcar/README.md) for field meanings and limitations. The 47 historical screening candidates, missing-data flags and construction-AOI overlap are separate fields.

Existing reports and figures are retained as historical working versions. The named final files above are the review and submission versions. Team report integration text is in [TEAM_REPORT_ADDITION.md](streetcar/TEAM_REPORT_ADDITION.md).
