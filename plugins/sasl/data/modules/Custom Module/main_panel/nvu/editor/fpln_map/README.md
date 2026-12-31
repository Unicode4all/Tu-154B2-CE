# FPLN Map subsystem

Interactive world map for the EFB Flight Planner tab of the Tu-154B2. It renders the
active flight plan over a projected globe with navaids, airways, airport surfaces,
NOTAMs and a set of measuring tools, and lets the crew pan, zoom, switch projections
and edit the route directly on the map.

This README is the **overview / user-and-developer guide**. Two companion docs cover
narrower ground:

- [`CLAUDE.md`](CLAUDE.md) — the SASL `include()`/module-scope rules that make this
  folder work (read it before moving code between files or adding shared state).
- [`../FPLN_MAP_README.md`](../FPLN_MAP_README.md) — the airport-surface renderer
  (`surface.lua`) in detail.

---

## What it does

The map tab is a single SASL **component**. The orchestrator lives one level up at
`../editor_tab_fpln_map.lua`; every file in this folder is `include()`d into it so they
all share one module scope (no `request()`, no `ctx` object — see `CLAUDE.md`).

Feature set:

- **Route rendering** — the normal FPLN, the NVU (Doppler) leg plan, and SID/STAR/
  approach procedure legs, each as its own toggleable layer with great-circle arcs.
  The NVU layer marks the PA-3 suggested fork waypoint with a double ring and signed
  correction. The inbound leg still uses ОЗМПУв. Starting with the outbound leg,
  lighter magenta shows ОЗМПУп (or the departure course plus the fork). If the plan
  has no usable fork or suitable waypoint, the whole route stays departure-referenced.
  The suggestion is independent of Grid DEP/ARR and does not switch the aircraft's gyros.
- **Navaids** — VOR, NDB, FIX, airports, Soviet RSBN beacons and VLF (RSDN-20 Alpha /
  Omega) stations, queried from the shared GIS module by viewport. Symbols follow the
  Russian AIP chart legend (GEN 2.3, see `gis/map_symbols.lua`); the VOR and RSBN azimuth
  rings are turned to the station's reference north, magnetic for VOR and true for RSBN
  (`annotateNavaidNorth`).
- **Hyperbolic grids** — fixed Omega, Alpha, Loran-C and Chayka navigation-chart contours,
  derived from the station catalogue and available independently of receiver power. The
  exact receiver LOPs are a separate toggle; all five layers are independently selectable.
  Each grid has a map-only dropdown: Omega/Alpha allow up to five checked VLF station
  pairs, while Loran-C/Chayka select one GRI chain. `AUTO` restores geographic selection
  without changing the receiver's own tuning.
  Node distances are spherical great-circle (`geodesic.haversineDistance`) — ellipsoidal
  Vincenty is too slow over the mesh and stalls on antipodal points in wide views; the
  <0.5% difference is invisible at chart scale and grid+LOP stay coincident. The **VLF**
  grid plots geometric free-space
  lanes (`c/f`; the chain `phase_velocity_ratio` is a propagation correction, not a
  lane-width factor, and is not applied — matching RSDN's PPC-removed observable). The
  **LF** grid plots the conventional published-chart time difference in microseconds
  (coding delay + analytic secondary factor + differential propagation) — the negative of
  the receiver's master-first `td_true`; grid and LOP contour the same TD field so a live
  LOP always lands on its labelled line. The tabulated per-path ASF of the two `asf_ref`
  chains is not reachable from this component, so those fall back to the analytic secondary
  factor (the Study → RSDN panel keeps the tabulated refinement).
  Contours are stitched and drawn as projection-space quadratic Bézier curves by default;
  discontinuous paths automatically retain the original marching-squares segments, and
  `HYPERBOLIC_USE_BEZIER = false` restores straight-segment rendering globally.
  Measured Omega/Alpha LOP labels use the real lane.centicycle convention
  (for example `AH-715.25`); fixed chart-lane labels remain integer lane references.
- **Airways** — high (jet) and low (victor) airway segments with VOR bearing roses at
  intersections; off by default for performance.
- **Airport surfaces** — one close-range airport at a time, drawn from `apt.dat`
  pavement/runway/taxiway/parking geometry.
- **NOTAMs** — SimBrief-sourced airport and area NOTAMs, colored by severity.
- **Vector layers** — country outlines and airports loaded via the native GIS bridge
  from any GDAL-readable source (currently ESRI Shapefiles; GeoJSON also supported),
  with level-of-detail selection by zoom.
- **Tools** — pan, zoom, add-waypoint (with snap), measure, angle/free-angle probes,
  a protractor bearing rose, a right-click info picker, plus grid and reference-meridian toggles.
  The measuring tools share one look (`TOOL_*` palette in `config.lua`): white cased
  measured line, yellow true and cyan magnetic references, readouts on a dark plate
  (metric first, true/magnetic course). Every point is a ring handle that can be
  dragged later; right-click deletes the instance under the cursor, and a hint line at
  the bottom centre explains the active tool. Preview: `preview/scenarios/map_tools.lua`.
- **Projections** — Mercator, equatorial/polar/start gnomonic, a general perspective
  ("satellite") view and two grid modes. **Grid DEP** keeps the departure magnetic
  meridian vertical. **Grid ARR** uses magnetic north at the last NVU leg endpoint
  or final flight-plan waypoint. Both use the NVU variation when available and
  otherwise use X-Plane’s local variation. Without a reference the map uses true north. Switching meridians
  preserves the viewport centre and leaves NVU course calculations unchanged.

## How a frame is produced

The heavy lifting is decoupled from drawing so the sim never stalls:

1. **`update()`** (once per frame, in the orchestrator)
   - pumps the async navaid/airway/vector-layer/airport-geometry database builds,
   - when the map is dirty (`markStaticMapDirty`), resumes a debounced, time-budgeted
     cache worker (`computeStaticMapRefreshRequest` / `runStaticMapRefreshWorker` in
     `render.lua`) that rebuilds only the screen caches whose inputs changed,
   - schedules the async airport-surface query/rebuild workers,
   - rebakes, one step per frame, each layer render target (`map_layers`: base, airways,
     navaids, hyperbolics, routes) whose source caches the worker finished.
2. **`draw()`** — composites the layer render targets, then paints only the cheap live
   overlays on top (aircraft symbol, cursor, toolbar, layers panel, info box).

Panning does **not** re-project: caches store screen coordinates relative to the map
center and the pan offset (in pixels) is added at draw time, so dragging is O(1).

### Caching model (why there are so many `*_cache` tables)

Every layer keeps a screen-space cache plus a `valid` flag. The worker request
(`computeStaticMapRefreshRequest`) compares the current view against `cached_view_state`
and only rebuilds the caches whose inputs changed (projection/zoom/rotation vs. pan vs.
waypoint edits vs. NVU edits); as each stage completes it bumps that layer's source
generation so the layer rebakes.

`invalidation.lua` is the registry of these caches and the baked layer that draws each.
Anything else that makes cached content stale (a layer toggle, a vector layer finishing
loading, airport geometry clearing) calls `invalidateMapCaches(targets, reason)`, which
flags the caches, asks the owning layer to rebake and marks the map dirty.
`invalidateAllCaches()` flushes everything on a hard view change. See `state.lua` for the
cache tables and `CLAUDE.md` Rule 4 for which entry point to use.

## Module map

| File | Responsibility |
|---|---|
| `config.lua`     | Constants + layer tables (`vector_layers`, `navaid_layers`, `airway_layers`, `route_layers`, `notam_layers`, `hyperbolic_layers`, `toolbar_items`, `proj_widget`, thresholds). No logic. |
| `state.lua`      | Shared mutable state (the `map_view` table, all caches, interaction/overlay state), datarefs, and shortcut aliases into the GIS module. |
| `view.lua`       | The only write path for `map_view`: setters that normalise, keep derived fields in sync and invalidate (see `CLAUDE.md` Rule 3). |
| `layers.lua`     | Baked layer registry: each subsystem registers the render-target layer it draws (`registerMapLayer`); owns per-layer RT/bake state and wraps every bake in the clip + mask (see `CLAUDE.md` Rule 5). |
| `invalidation.lua` | Cache registry (cache → baked layer), `invalidateMapCaches` / `flagMapCachesStale` / `invalidateAllCaches`, layer rebake requests (see `CLAUDE.md` Rule 4). |
| `helpers.lua`    | Small cross-file helpers: color/alpha math, ray–polygon/circle intersection, `drawMapText`, scale/range formatting, `drawBezierCurve`, `isVisible`. |
| `projection.lua` | Projection wrappers and grid-cache builders (mercator/polar/equatorial/start/perspective). |
| `vector_layers.lua` | Vector map layers (any GDAL format; ESRI Shapefile / GeoJSON) + native GIS bridge (load/pump/project/draw, LOD). |
| `navaids.lua`    | Async navaid query worker, screen cache, symbol rendering, layer toggles, VLF stations. |
| `hyperbolics.lua` | Catalogue-derived navigation grids, optional receiver LOPs, geodesic contour generation, labels, rendering and layer toggles. |
| `airways.lua`    | Airway viewport query, VOR bearing-rose render data, rendering, toggles. |
| `notams.lua`     | NOTAM severity classification, screen cache, rendering and picking. |
| `surface.lua`    | Airport-surface projection/cache/render/labels from `apt.dat` (see `../FPLN_MAP_README.md`). |
| `routes.lua`     | FPLN / NVU / procedure / aircraft route caches and rendering. |
| `overlays.lua`   | Protractor, angle, free-angle and measure tool instances. |
| `info.lua`       | Right-click info picker (candidate picking, docked card, live highlight). |
| `ui.lua`         | Toolbar, projection widget, layers panel, and their icon drawing. |
| `input.lua`      | Mouse/key handlers: pan/rotate drag, zoom, snap/nearest helpers, centering. |
| `render.lua`     | Cache worker (request diff + staged rebuild), per-layer render targets and bakes, chrome RT, dirty/debounce bookkeeping, profiling. |

Load order (set by the orchestrator's `include()` calls): config → state → layers → view → invalidation → helpers →
projection → vector_layers → navaids → hyperbolics → airways → notams → surface → routes → overlays → info →
ui → input → render. Because everything shares one scope, physical file placement is for
tidiness only — names resolve at call time.

## External dependencies

Resolved once in the orchestrator and exposed as module-scoped names:

- `gis` (`gis/init.lua`) — navaid/RSBN/airway spatial queries, projections, geodesic and
  map-symbol helpers. The map never parses navdata itself except airport `apt.dat`.
- `t154_gis_native` — optional C bridge for vector-layer triangulation, LOD and fast navaid
  queries. Everything degrades gracefully (and logs once) when it is unavailable.
- `airport_geometry` — background `apt.dat` parser feeding `surface.lua`.
- `rsdn_catalog` — VLF Alpha/Omega station catalog (may be `false`).
- `_G.RSDN_SHARED` — catalogue-derived chart topology for Omega, Alpha, Loran-C and
  Chayka, plus separately versioned live receiver observations.
- `nvu_navplan` / `normal_fpln` — the route models the map visualizes (owned elsewhere).

## Working on this code

- **Read [`CLAUDE.md`](CLAUDE.md) first.** The hard rules — use `include()` + module
  scope (never `request()`/`ctx`), never assign `nil` to a shared global (use a
  `false` sentinel), change the view only through the `view.lua` setters, and report
  stale cache content only through `invalidation.lua` — are easy to violate and fail in
  confusing ways.
- Use plain `--` comments, not `---` LuaDoc annotations (matches the codebase; `---`
  triggers `luadoc-miss-type-name` warnings from the LSP).
- Adding a toggleable sub-layer (a navaid type, a vector source, ...): append a table to
  the relevant `*_layers` list in `config.lua`; the toolbar/layers-panel and toggle helpers
  pick it up by `id`. Add i18n keys for labels.
- Adding a baked render-target layer: `registerMapLayer{...}` in the subsystem file that
  draws it (see `CLAUDE.md` Rule 5).
- After changes: parse-check (`luac -p fpln_map/*.lua`), reload in-sim via
  **Tu-154 → Reload all custom**, and watch `plugins/sasl/data/output/SASLLog.txt` for
  `can't load component <name>` (the signature of a nil-global / Rule-2 violation).
- `../editor_tab_fpln_map_bak.lua` and `../fpln_map_bak/` are retained reference copies
  and are not loaded. The async airport-surface helper stays at
  `../editor_tab_fpln_map_airport_surface.lua` (loaded by literal path from
  `efb_selftest.lua` — do not move/rename it).
