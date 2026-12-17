# FPLN Map Airport Renderer


The EFB FPLN map renders one close-range airport at a time from `apt.dat` geometry.

Current airport overlay scope:
- Pavement polygons from `110` + `111`-`116`
- Runway surfaces from `100`
- ATC taxi-route graph from `1201` / `1202` / `1204`
- Aircraft parking stands from `1300` / `1301`

Renderer behavior:
- Airport geometry is enabled only at close zoom
- One active airport is selected near the current map center
- Pavement fills and outlines are drawn below runways, labels, and route overlays
- Taxiway names are sourced from ATC route edges, not inferred from pavement polygons
- Parking is rendered as point markers with heading ticks and optional labels

Known constraint:
- Pavement fill triangulation uses the native GDAL/GEOS bridge when available. If native triangulation fails, pavement outlines still render and the affected fill is skipped.

Disk cache:
- Parsed airport geometry is persisted to `fpln_apt_geo_cache.dat` to skip the `apt.dat` parse on warm sessions. The on-disk byte format is documented in [`../AIRPORT_GEO_CACHE_FORMAT.md`](../AIRPORT_GEO_CACHE_FORMAT.md).

TODO:
- Build taxi pathfinding on top of the parsed ATC taxi-route graph for interactive surface routing and airport movement visualization.
