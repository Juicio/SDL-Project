# Omaha Streetcar Corridor Overlay

We overlaid the Omaha–Douglas County GIS Streetcar Area of Interest on the
727 census block groups in our neighborhood analysis. Of the 24 block groups
that overlap the project area, 23 are in our two better-served neighborhood
types: 14 transit-accessible mixed-use centers and 9 transit-served residential
areas. The only transit-poor mixed-use block group overlaps by about 5% of its
area. At a 10% overlap cutoff, all 20 remaining block groups are in the two
better-served types.

Those 20 block groups contain 1,546 households without a vehicle out of
9,377 households (16.5%), compared with 7.2% across Douglas County in the same
dataset. These counts are for entire block groups, not just households inside
the corridor.

The streetcar may improve connections within an already better-served corridor
where many households do not have a vehicle. The overlay shows limited overlap
with the transit-poor neighborhoods identified in our study. It measures
project-area overlap, not walking access to stops or changes in transit service.

## Original sources and method

- [Original county GIS data (GeoJSON)](https://dcgis.org/server/rest/services/Hosted/Streetcar_Area_of_Interest/FeatureServer/0/query?where=1%3D1&outFields=*&outSR=4326&f=geojson) — the original project-area polygon used in the overlay.
- [U.S. Census Bureau: 2010 block-group boundaries](https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/tigerWMS_Census2010/MapServer/16) — all 727 project GEOIDs matched this boundary vintage.
- [Our cluster assignments and household counts](results/cluster_assignments.csv).

We projected both layers to EPSG:26915 and divided each block group's
intersection area by its total area. We did not rerun the clustering.
