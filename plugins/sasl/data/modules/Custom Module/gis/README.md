# GIS module (Tu-154B2 SASL)

This folder contains a small, self-contained GIS (geographic utilities) toolkit used by the Tu-154B2 SASL codebase for map rendering and route/navigation helpers (e.g. the NVU Flight Plan Editor map).

The code is written as plain Lua modules loaded via SASL's `request()` API.

---

## Quick start

Load the aggregator (recommended):

```lua
local gis = request("gis/init.lua")

-- Projection
local px, py = gis.geoToGnomonic(refLat, refLon, lat, lon, cx, cy, pxPerKm)

-- GeoJSON / TopoJSON parsing
local parsed = gis.parseGeoJSON(geojsonTable, { shared_lines = true, precision = 0 })
local parsedTopo = gis.parseTopoJSON(topojsonTable, { object_name = "countries" })
```

Load submodules directly (when you only need one thing):

```lua
local projections = request("gis/projections.lua")
local geojson = request("gis/geojson.lua")
```

---

## Module layout

- `init.lua`
  - Aggregator/re-export module. Pulls in the submodules below and re-exports the commonly used functions.

- `projections.lua`
  - Forward + reverse projections for converting geographic coordinates to screen coordinates.
  - Implemented projections:
    - Gnomonic (`geoToGnomonic` / `gnomonicToGeo`)
    - Mercator (`geoToMercator` / `mercatorToGeo`)
    - Vertical perspective (`geoToPerspective` / `perspectiveToGeo`)
    - Rotated grid (`geoToGrid` / `gridToGeo`)
  - Helpers:
    - `getProjectionFunc(proj_type, altitude_km)`
    - `getReverseProjectionFunc(proj_type, altitude_km)`

- `geodesic.lua`
  - Great-circle and rhumb-line helpers: distances, bearings, interpolation/subdivision.

- `map_funcs.lua`
  - Map rendering utilities: viewport bounds, visibility checks, edge clipping helpers, coordinate formatting, and some NVU route helpers.
  - Note: `calcBearing360()` expects a global `calcBearing()` (provided elsewhere in the aircraft, e.g. nav utilities).

- `map_symbols.lua`
  - Reusable drawing helpers for nav/map symbols using `sasl.gl.*` (VOR/NDB/FIX/RSBN/VLF/Airport).

- `geojson.lua`
  - GeoJSON parsing into a renderer-friendly representation:
    - Line/outline segments (with bounding boxes)
    - Point features (with properties)
    - Polygon triangulation for filled rendering
  - Optional "shared boundary" extraction to avoid drawing duplicate borders between adjacent polygons.

- `topojson.lua`
  - TopoJSON decoder + parser that converts TopoJSON to a GeoJSON-like structure and then reuses `geojson.parseGeoJSON()` so the downstream rendering pipeline stays identical.

- `simplify.lua`
  - Douglas-Peucker line simplification (intended for LOD generation / pre-processing).

- `quadtree.lua`
  - A simple quadtree spatial index for fast viewport queries on segment sets (culling acceleration for large layers).

- `navaid_database.lua`
  - Builds a global in-memory navaid cache for the Flight Plan Editor map (VOR/NDB/FIX/Airport + RSBN + VLF).
  - Uses X-Plane's nav database via SASL APIs and aircraft-local data files:
    - `rsbn.dat`, `rsdn_alpha.dat`, `rsdn_omega.dat` (at the aircraft root).

- `airway_database.lua`
  - Parses X-Plane's airway file and produces airway segments for map rendering.
  - Reads `Resources/default data/earth_awy.dat` via `sasl.getXPlanePath()`.

- `cifp_database.lua`
  - Parses X-Plane per-airport CIFP files for SID, STAR, approach, runway, and procedure data records.
  - Reads `Custom Data/CIFP/<ICAO>.dat` first when present, then falls back to
    `Resources/default data/CIFP/<ICAO>.dat`.
  - Groups CIFP records into procedure records, runway/transition segments, approach final legs, missed approach legs,
    route type metadata, and parsed altitude/speed constraints.

- `procedure_legs.lua`
  - Normalizes CIFP procedure records into renderer-friendly leg records while preserving raw CIFP fields.
  - Builds preview geometry for observed X-Plane 12 path terminators:
    `AF`, `CA`, `CD`, `CF`, `CI`, `CR`, `DF`, `FA`, `FC`, `FD`, `FM`, `HA`, `HF`, `HM`, `IF`, `PI`, `RF`,
    `TF`, `VA`, `VD`, `VI`, `VM`, `VR`.
  - Open-ended vector legs are drawn as capped preview rays; the original termination condition stays in leg metadata.

- `test_topojson.lua`
  - A lightweight unit test suite intended to be run from the SASL console/widget after loading.

- `test_cifp_database.lua`, `test_procedure_legs.lua`
  - Lightweight unit tests for CIFP grouping/filtering and procedure leg geometry.

- `geojson copy.lua`
  - Legacy/snapshot file kept for reference; it is not imported by `init.lua`.

---

## Coordinate conventions

- Geographic coordinates are in degrees (WGS84-style lat/lon).
- GeoJSON coordinate arrays are treated as `[lon, lat]` (GeoJSON standard).
- Screen/map coordinates are in pixels.
- Projection functions generally take:
  - a geographic reference center (`ref_lat`, `ref_lon`)
  - a screen/map center (`center_x`, `center_y`)
  - a scale in *pixels per kilometer* (`scale`)

---

## Parsed geometry format (GeoJSON / TopoJSON)

Both parsers return the same structure:

```lua
{
  segments = {
    {
      coords = { {lon,lat}, {lon,lat}, ... },
      bbox = { min_lat=..., max_lat=..., min_lon=..., max_lon=... },
      is_polygon = false,         -- true for polygon outer rings used for fill
      is_boundary = true|nil,     -- present on derived shared-boundary linework
      triangles = { {i1,i2,i3}, ... } | nil, -- only for polygons (1-based indices into coords)
      properties = { ... } | nil,
    },
    ...
  },
  points = {
    { lon = ..., lat = ..., properties = { ... } },
    ...
  }
}
```

### GeoJSON

- Entry point: `geojson.parseGeoJSON(geojsonTable, opts)`
- Options:
  - `shared_lines` (default: enabled)
    - When enabled, the parser derives shared polygon boundaries once and appends them to `result.segments` with `is_boundary = true`.
  - `precision` (default: `0`)
    - Coordinate quantization for stable deduplication in shared-boundary extraction (e.g. `1e-7`).
  - `boundary_properties` (optional)
    - Properties attached to derived `is_boundary` segments.

File loader: `geojson.loadGeoJSONFile(filepath, json_decode)`

### TopoJSON

- Entry point: `topojson.parseTopoJSON(topojsonTable, opts)`
- Options:
  - `object_name` (default: first object in `topojson.objects`)
  - `shared_lines` (default: enabled)
  - `precision` (default: `1e-7` in the TopoJSON wrapper)

File loader: `topojson.loadTopoJSONFile(filepath, json_decode, opts)`

### Current limitations

- Polygon holes (inner rings) are not rendered: the GeoJSON parser currently consumes only the first ring (`coordinates[1]`) for Polygon/MultiPolygon.
- The shared-boundary extraction only considers polygon outer rings.

---

## Performance notes (when integrating into render code)

Large map layers can be expensive if you:
1) project too much geometry every frame, or
2) issue many tiny draw calls (especially triangle fills).

Typical optimizations used by this project:

- **Viewport culling**
  - Use `bbox` + `map_funcs.isSegmentPotentiallyVisible()` to skip far-away segments.

- **Spatial indexing (quadtree)**
  - Build once on layer load for big datasets and query per-frame:
    - `local root = quadtree.build(segments, { max_depth = 6, max_segments = 50 })`
    - `local visible = quadtree.query(root, view_bounds)`

- **Level of Detail (LOD)**
  - Precompute simplified versions of filled polygon layers using `simplify.simplifyGeoJSON()` (or simplify before triangulation), and select based on map range/zoom.

- **Triangle batching**
  - If available in your SASL build, prefer `sasl.gl.drawTriangles()` over thousands of `sasl.gl.drawTriangle()` calls.

- **Shared boundaries**
  - Keep `shared_lines` enabled for polygon layers to avoid drawing the same border twice (or more).

---

## Databases (Flight Plan Editor map)

### Global navaid cache (`navaid_database.lua`)

Designed for the FPLN Editor map's "show nearby navaids" rendering.

Key calls:

- `buildGlobalCache()` (can take several seconds depending on system/nav data size)
- `queryBoundingBox(minLat, maxLat, minLon, maxLon, types)`
- `queryRadius(centerLat, centerLon, radiusKm, types)`
- `queryRSBN(...)`, `queryVLF(...)`

### Airway database (`airway_database.lua`)

Designed for drawing airways in the FPLN Editor map.

Key calls:

- `loadDatabase()`
- `queryViewport(minLat, maxLat, minLon, maxLon, level)` where `level` is `1` (low) or `2` (high)

### CIFP procedure database (`cifp_database.lua`, `procedure_legs.lua`)

Designed for FPLN Editor procedure selection and map preview layers.

Key calls:

- `loadAirport(icao)` / `gis.loadCIFPAirport(icao)`
- `listProcedures(airport, kind, opts)` / `gis.listCIFPProcedures(...)`
- `resolveSelection(airport, kind, token, opts)` / `gis.resolveCIFPSelection(...)`
- `procedure_legs.buildSelectedProceduresRoute(normal_fpln, opts)` / `gis.buildProcedureRoute(...)`

The database uses X-Plane's per-airport CIFP files and does not modify navdata. Custom navdata has priority:

1. `Custom Data/CIFP/<ICAO>.dat`
2. `Resources/default data/CIFP/<ICAO>.dat`

The monolithic `Custom Data/FAACIFP18` file is not parsed by this subsystem.

Procedure support is visual/planning-only in this version. SID, STAR, approach, and missed approach geometry can be
selected and displayed in the FPLN editor map, but those legs are not fed into NVU generation and are not exported to
NVU plans. Future support may add NVU export from selected procedures after the conversion rules are explicit enough
for Tu-154/NVU operation.

---

## Testing

TopoJSON unit tests can be run from the SASL console/widget:

```lua
local test = request("gis/test_topojson.lua")
test.runAllTests()
```

Procedure tests:

```lua
local cifp_test = request("gis/test_cifp_database.lua")
cifp_test.runAllTests()

local leg_test = request("gis/test_procedure_legs.lua")
leg_test.runAllTests()
```

Check `plugins/sasl/data/output/SASLLog.txt` for PASS/FAIL lines.

---

## Development workflow tips

- Reload Lua changes via SASL Developer Widget
- For SASL-specific debugging, open the SASL widget and check `plugins/sasl/data/output/SASLLog.txt`.

---

## Related project docs

For implementation notes in the Tu-154B2 map/editor code, see the markdown docs at the aircraft root:

- `TOPOJSON_IMPLEMENTATION.md`
- `GEOJSON_OPTIMIZATION_INTEGRATION.md`
- `LOD_SYSTEM_IMPLEMENTED.md`
- `TRIANGLE_BATCHING_IMPLEMENTED.md`
