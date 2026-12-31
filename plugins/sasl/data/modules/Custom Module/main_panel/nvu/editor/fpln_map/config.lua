--------------------------------------------------------------------------------
-- Flight Planner Map - configuration constants and layer tables
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Pure data, no logic. Defines every tunable constant and the layer/toolbar/
-- projection-widget tables that the rest of the subsystem iterates over. Adding a
-- map layer or toolbar button is done here by appending to the relevant table; the
-- toggle helpers and UI panels discover new entries by their `id` field.
--
-- Layer tables: vector_layers, navaid_layers, airway_layers, route_layers,
--   airport_surface_layers, notam_layers. UI tables: toolbar_items, proj_widget,
--   toolbar_icon_files. Custom navaid/airway type codes (NAV_RSBN, NAV_VLF_ALPHA,
--   NAV_VLF_OMEGA, NAV_AIRWAY_HIGH/LOW) that extend the X-Plane NAV_* set live here too.
--------------------------------------------------------------------------------


-- Map configuration
MAP_RANGE_KM_DEFAULT                  = 500
MAP_RANGE_KM_MIN                      = 0.1
MAP_RANGE_KM_MAX                      = 100000
MAP_RANGE_KM_POLAR_MIN                = 2000 -- polar mode zooms out to at least this
EARTH_RADIUS_KM                       = gis.EARTH_RADIUS_KM
ADD_WPT_SNAP_PX                       = 12
CURSOR_LABEL_PAD                      = 6
-- Start loading detailed geometry at runway-marking scale.
AIRPORT_SURFACE_MAX_RANGE_KM                = 35
AIRPORT_SURFACE_SEARCH_RADIUS_KM            = 80
AIRPORT_SURFACE_STICKY_RADIUS_KM            = 90
AIRPORT_SURFACE_LOCK_RESET_DIST_KM          = 1.0
AIRPORT_SURFACE_LOCK_RESET_RANGE_DELTA_KM   = 0.25
-- Detail tiers: taxiway names, then stand symbols, then stand numbers. Beyond these
-- ranges the detail is sub-pixel clutter (stands used to merge into one cyan blob).
AIRPORT_SURFACE_TAXI_MAX_RANGE_KM           = 15
AIRPORT_SURFACE_TAXI_LABEL_MAX_RANGE_KM     = 10
AIRPORT_SURFACE_PARKING_MARKER_MAX_RANGE_KM = 6
AIRPORT_SURFACE_PARKING_LABEL_MAX_RANGE_KM  = 3.5
AIRPORT_SURFACE_RUNWAY_LABEL_MIN_LENGTH_PX  = 110 -- shorter runways read fine unlabelled; labels would bury them
AIRPORT_SURFACE_TAXI_LABEL_MIN_LENGTH_PX    = 28
-- Chart-style runway markings (displaced thresholds, stopway/blast-pad chevrons)
-- and hold-position lines are fine detail; only build them when zoomed in.
AIRPORT_SURFACE_RUNWAY_MARKINGS_MAX_RANGE_KM = 35
AIRPORT_SURFACE_HOLD_LINE_MAX_RANGE_KM       = 30
-- Pavements whose projected bounding box is smaller than this (px) on both axes
-- are sub-pixel clutter when zoomed out and are skipped at render time.
AIRPORT_SURFACE_PAVEMENT_MIN_PX             = 3
-- Airport surface palette, chart convention on a dark map: runways are the lightest
-- surface, paved areas a quiet slate one step above the background, soft surfaces
-- barely there; yellow taxi centrelines, stands in a muted blue-grey.
AIRPORT_PAVEMENT_FILL                       = { 0.19, 0.22, 0.26, 0.92 }
AIRPORT_PAVEMENT_OUTLINE                    = { 0.27, 0.31, 0.36, 0.90 }
AIRPORT_SOFT_SURFACE_FILL                   = { 0.16, 0.20, 0.15, 0.45 }
AIRPORT_SOFT_SURFACE_OUTLINE                = { 0.23, 0.28, 0.21, 0.60 }
AIRPORT_RUNWAY_FILL                         = { 0.48, 0.52, 0.58, 0.98 }
AIRPORT_RUNWAY_OUTLINE                      = { 0.66, 0.70, 0.77, 1.00 }
AIRPORT_RUNWAY_CENTERLINE                   = { 0.97, 0.98, 1.00, 0.95 }
AIRPORT_RUNWAY_CENTERLINE_UNLIT             = { 0.80, 0.83, 0.88, 0.80 }
AIRPORT_RUNWAY_LABEL                        = { 0.98, 0.99, 1.00, 1.00 }
RUNWAY_LABEL_SIZE                           = 9
AIRPORT_TAXI_LINE                           = { 0.95, 0.78, 0.26, 0.62 }
AIRPORT_TAXI_LABEL                          = { 1.00, 0.84, 0.36, 1.00 }
AIRPORT_STAND_COLOR                         = { 0.58, 0.74, 0.86, 0.75 }
AIRPORT_STAND_LABEL                         = { 0.76, 0.87, 0.95, 0.95 }
AIRPORT_GEOMETRY_PUMP_BUDGET_SEC            = 0.0010
AIRPORT_SURFACE_QUERY_BUDGET_SEC            = 0.0008
AIRPORT_SURFACE_REBUILD_BUDGET_SEC          = 0.0008
-- Longest the base layer bake waits for the airport surface to be rebuilt for a new range.
AIRPORT_SURFACE_BASE_HOLD_MAX_SEC           = 1.0
AIRPORT_SURFACE_QUERY_BATCH_SIZE            = 2

-- Performance monitoring (set to true to log rendering statistics)
ENABLE_PERF_LOGGING                   = false

-- Per-frame draw/update profiling (set to true to log the map tab's observed fps
-- and average ms spent in each draw()/update() section once per second). Separate
-- from ENABLE_PERF_LOGGING, which times static-map rebuild stages, not per-frame draw.
-- TEMP: on to diagnose area-load hiccups; set back to false when done.
ENABLE_FRAME_PROFILING                = false

-- culling lat for gnomonic projection
MIN_LAT                               = 20
NAVAID_BUILD_SLICE_ITEMS              = 24
AIRWAY_BUILD_SLICE_SEGMENTS           = 24
-- Per-frame time for layer bakes (pumpLayerBake): queued layers bake in priority order
-- until it is spent (at least one step per frame), and a sliced layer (navaids) draws
-- items until it is spent, the rest streaming in over later frames. Time, not an item
-- count, so a cheap frame finishes dense areas in one or two frames instead of ~30.
LAYER_BAKE_BUDGET_SEC                 = 0.004
-- A sliced bake checks the clock after this many items.
LAYER_BAKE_CLOCK_CHECK_ITEMS          = 16
-- Base chart palette, fixed and independent of the EFB accent colour (land used to be
-- tinted by the accent, so an amber accent turned it olive). Dark-chart convention:
-- off-projection space darkest, sea a deep blue-slate, land a neutral grey one step up,
-- borders/coast a quiet light line; the graticule is a translucent blue-grey drawn over
-- land so it stays readable on both surfaces.
MAP_BACKGROUND_COLOR                  = { 0.035, 0.045, 0.058, 1 } -- outside the projection disk
MAP_SEA_COLOR                         = { 0.060, 0.094, 0.130, 1 } -- inside the projection disk
MAP_LAND_FILL                         = { 0.122, 0.137, 0.148, 1 }
MAP_LAND_OUTLINE                      = { 0.300, 0.345, 0.390, 0.70 }
-- Inland water: lakes are filled with the sea colour so they read as the same surface,
-- with a muted blue shoreline one step brighter than the land border; rivers use the same hue.
MAP_WATER_FILL                        = MAP_SEA_COLOR
MAP_WATER_OUTLINE                     = { 0.200, 0.330, 0.460, 0.75 }
MAP_RIVER_COLOR                       = { 0.200, 0.330, 0.460, 0.65 }
MAP_PROJECTION_RIM_COLOR              = { 0.300, 0.400, 0.500, 0.80 }
MAP_GRID_COLOR                        = { 0.520, 0.640, 0.760, 0.20 }
MAP_GRID_EMPHASIS_COLOR               = { 0.560, 0.680, 0.800, 0.38 }
MAP_GRID_LABEL_COLOR                  = { 0.620, 0.720, 0.820, 0.85 }
MAP_GRID_LABEL_SIZE                   = 9
-- Per-frame budget for the cache-build worker (resumeStaticMapRefresh). This governs how
-- fast dense areas fill in: the navaid screen cache is projected in Lua and sliced at this
-- budget, so a small value makes dense areas update slowly. It was 1.5ms when the per-frame
-- draw was heavy; now steady-state draw is <1ms at ~25fps (40ms/frame), so there is ample
-- headroom to build several times faster without stalling. Raise cautiously if needed.
STATIC_MAP_BUILD_BUDGET_SEC           = 0.006
-- Idle redraw rate of the map component's FBO (updateMapDrawThrottle). Input and
-- finished layer bakes redraw on the next frame regardless.
MAP_IDLE_DRAW_FPS                     = 30
ZOOM_REBUILD_DEBOUNCE_SEC                   = 0.12
PAN_REBUILD_DEBOUNCE_SEC                    = 0.04

--------------------------------------------------------------------------------
-- Vector Layer Configuration
--------------------------------------------------------------------------------
-- Each layer defines a GDAL-readable vector dataset to load and render on the map.
-- Layers are drawn in order (first = bottom, last = top).
--
-- Common properties:
--   id        : unique identifier for the layer
--   file      : path relative to aircraft folder (e.g., "data/geo/file.json",
--               "data/geo/vector/file.shp")
--   color     : RGBA color table {r, g, b, a} with values 0-1
--   enabled   : whether layer is visible by default
--   useLod    : build multiple native LOD levels for this layer (optional)
--   i18n_on   : i18n key for "enabled" state label
--   i18n_off  : i18n key for "disabled" state label
--
-- Scale visibility properties (optional):
--   minRangeKm : minimum map range in km for visibility (show when zoomed out)
--                layer visible when map_range_km >= minRangeKm
--   maxRangeKm : maximum map range in km for visibility (show when zoomed in)
--                layer visible when map_range_km <= maxRangeKm
--   Note: If both are set, layer is visible when minRangeKm <= map_range_km <= maxRangeKm
--
-- Line geometry properties (LineString, MultiLineString, Polygon, MultiPolygon):
--   lineWidth : line width in pixels (optional, default 1)
--
-- Point geometry properties (Point, MultiPoint):
--   pointRadius : radius in pixels for point markers (default 3)
--   labelField  : property name to use as label (e.g., "name", "iata_code")
--   labelColor  : RGBA color for labels (defaults to layer color)
--   labelSize   : font size for labels (default 9)
--   labelOffsetX: horizontal offset for label from point (default 5)
--   labelOffsetY: vertical offset for label from point (default 0)
--
-- Supported geometry types: Point, MultiPoint, LineString, MultiLineString,
--                           Polygon, MultiPolygon
--------------------------------------------------------------------------------
--- MARK: VECTOR LAYERS
vector_layers                  = {
    -- Countries layer (polygons) - drawn first as background
    --{
    --    id = "countries_lowres",
    --    file = "data/geo/custom.geo.json",
    --    color = { 0.4, 0.35, 0.3, 0.5 },       -- Outline color
    --    fillColor = { 0.15, 0.18, 0.12, 0.6 }, -- Fill color for polygons
    --    lineWidth = 1,
    --    enabled = true,
    --    minRangeKm = 3000,
    --    i18n_on = "map.countries.on",
    --    i18n_off = "map.countries.off",
    --},
    {
        id = "countries_hires",
        file = "data/geo/ne_50m_admin_0_countries.json",
        color = MAP_LAND_OUTLINE,
        fillColor = MAP_LAND_FILL,
        useLod = false,
        lineWidth = 1,
        enabled = true,
        --maxRangeKm = 3000,
        i18n_on = "map.countries.on",
        i18n_off = "map.countries.off",
    },
    -- Water bodies (polygons) - lakes and reservoirs, drawn over the land fill
    {
        id = "lakes",
        file = "data/geo/vector/ne_50m_lakes.shp",
        color = MAP_WATER_OUTLINE,
        fillColor = MAP_WATER_FILL,
        useLod = false,
        lineWidth = 1,
        enabled = true,
        i18n_on = "map.lakes.on",
        i18n_off = "map.lakes.off",
    },
    -- Rivers (lines) - only when zoomed in enough for them not to clutter the chart
    {
        id = "rivers",
        file = "data/geo/vector/ne_50m_rivers_lake_centerlines.shp",
        color = MAP_RIVER_COLOR,
        useLod = false,
        lineWidth = 1,
        maxRangeKm = 2000,
        enabled = true,
        i18n_on = "map.rivers.on",
        i18n_off = "map.rivers.off",
    },
    -- Coastlines layer (lines) - drawn on top of countries
    --{
    --    id = "coastlines_lowres",
    --    file = "data/geo/vector/ne_50m_coastline.shp",
    --    color = { 0.35, 0.45, 0.35, 0.7 },
    --    fillColor = { 0.15, 0.18, 0.12, 0.6 },
    --    useLod = false,
    --    lineWidth = 1,
    --    --minRangeKm = 3000,
    --    enabled = true,
    --    i18n_on = "map.coastlines.on",
    --    i18n_off = "map.coastlines.off",
    --},
    --{
    --    id = "coastlines_hires",
    --    file = "data/geo/vector/ne_50m_coastline.shp",
    --    color = { 0.35, 0.45, 0.35, 0.7 },
    --    fillColor = { 0.15, 0.18, 0.12, 0.6 },
    --    lineWidth = 1,
    --    maxRangeKm = 3000,
    --    enabled = true,
    --    i18n_on = "map.coastlines.on",
    --    i18n_off = "map.coastlines.off",
    --},
    -- Airports layer (points) - drawn on top
    {
        id = "airports",
        file = "data/geo/ne_50m_airports.json",
        color = { 0.70, 0.76, 0.84, 0.85 },      -- airports are white-ish (palette below)
        pointRadius = 3,
        labelField = "gps_code",
        labelColor = { 0.80, 0.85, 0.92, 0.85 },
        labelSize = 8,
        labelOffsetX = 5,
        maxRangeKm = 2000,
        labelOffsetY = -2,
        enabled = true,
        i18n_on = "map.airports.on",
        i18n_off = "map.airports.off",
    },
    --{
    --    id = "topotest",
    --    file = "data/geo/test_simple.topo.json",
    --    color = { 0.8, 0.6, 0.2, 0.9 },
    --    pointRadius = 3,
    --    labelField = "gps_code",
    --    labelColor = { 0.9, 0.8, 0.5, 0.8 },
    --    labelSize = 8,
    --    labelOffsetX = 5,
    --    --maxRangeKm = 2000,
    --    labelOffsetY = -2,
    --    enabled = true,
    --    i18n_on = "map.topo.on",
    --    i18n_off = "map.topo.off",
    --},
}

--------------------------------------------------------------------------------
-- Navaid Layer Configuration MARK: NAVIGATIONAL AIDS
--------------------------------------------------------------------------------
-- Custom navaid types (not in X-Plane navdata)
NAV_RSBN                        = 100 -- Soviet RSBN navigation beacons
NAV_VLF_ALPHA                   = 101 -- RSDN-20 Alpha VLF stations
NAV_VLF_OMEGA                   = 102 -- Omega VLF stations

-- Label decluttering / density control (label_declutter.lua)
NAVAID_DECLUTTER_ENABLED        = true
NAVAID_DECLUTTER_SLICE_ITEMS    = 200 -- worker yields after this many items
NAVAID_LABEL_GRID_CELL_PX       = 32  -- occupancy grid bucket size
NAVAID_LABEL_PAD_PX             = 2   -- clear space kept around each label
NAVAID_SYMBOL_MIN_SEP_PX        = 6   -- same-type symbols closer than this collapse to one
AIRPORT_MINOR_MAX_RANGE_KM      = 300 -- non-ICAO / X-prefixed airports hidden above this range
-- Label placement order (lower wins the space). Minor airports rank just above FIXes.
NAVAID_LABEL_PRIORITY           = {
    [NAV_AIRPORT] = 1,
    [NAV_VOR] = 2,
    [NAV_RSBN] = 2,
    [NAV_VLF_ALPHA] = 2,
    [NAV_VLF_OMEGA] = 2,
    [NAV_NDB] = 3,
    [NAV_FIX] = 5,
}
NAVAID_LABEL_PRIORITY_MINOR_AIRPORT = 4
NAVAID_LABEL_PRIORITY_DEFAULT       = 6

-- Map palette. One meaning per hue, so nothing on the map is ambiguous:
--   green   = FPLN route          magenta = NVU route        amber = procedures (SID/STAR/APP)
--   blue    = VOR                 copper  = NDB              coral = RSBN
--   white   = airports            slate   = FIX (background, deliberately quiet)
-- NOTAM severities (red/orange/yellow) only ever appear as areas, never as point symbols.
NAVAID_COLOR_VOR                = { 0.36, 0.64, 1.00, 0.95 }
NAVAID_LABEL_COLOR_VOR          = { 0.55, 0.76, 1.00, 0.95 }
NAVAID_COLOR_NDB                = { 0.80, 0.56, 0.38, 0.95 }
NAVAID_LABEL_COLOR_NDB          = { 0.88, 0.68, 0.52, 0.95 }
NAVAID_COLOR_FIX                = { 0.47, 0.60, 0.64, 0.70 }
NAVAID_LABEL_COLOR_FIX          = { 0.58, 0.68, 0.72, 0.80 }
NAVAID_COLOR_AIRPORT            = { 0.82, 0.88, 0.96, 0.95 }
NAVAID_LABEL_COLOR_AIRPORT      = { 0.92, 0.95, 1.00, 1.00 }
NAVAID_COLOR_RSBN               = { 1.00, 0.42, 0.36, 0.95 }
NAVAID_LABEL_COLOR_RSBN         = { 1.00, 0.60, 0.55, 0.95 }
-- Compass numbers inside the VOR/RSBN azimuth rings (drawMapText size).
NAVAID_ROSE_LABEL_SIZE          = 6
-- Dark outline drawn behind map labels (drawMapLabel) and under route lines.
MAP_HALO_COLOR                  = { 0.03, 0.05, 0.07, 0.90 }

-- Navaid layers: VOR, NDB, RSBN, and VLF (Alpha/Omega) stations
navaid_layers                   = {
    {
        id = "vor",
        type = NAV_VOR,
        color = NAVAID_COLOR_VOR,
        pointRadius = 12,
        labelColor = NAVAID_LABEL_COLOR_VOR,
        labelSize = 8,
        enabled = true,
        maxRangeKm = 1000, -- Only show when map_range_km < this
        i18n_on = "map.vor.on",
        i18n_off = "map.vor.off",
    },
    {
        id = "ndb",
        type = NAV_NDB,
        color = NAVAID_COLOR_NDB,
        pointRadius = 4,
        labelColor = NAVAID_LABEL_COLOR_NDB,
        labelSize = 8,
        enabled = true,
        maxRangeKm = 400,
        i18n_on = "map.ndb.on",
        i18n_off = "map.ndb.off",
    },
    {
        id = "fix",
        type = NAV_FIX,
        color = NAVAID_COLOR_FIX,
        pointRadius = 2.5,
        labelColor = NAVAID_LABEL_COLOR_FIX,
        labelSize = 8,
        enabled = true,
        maxRangeKm = 400,
        i18n_on = "map.fix.on",
        i18n_off = "map.fix.off",
    },
    {
        id = "airport_nav",
        type = NAV_AIRPORT,
        color = NAVAID_COLOR_AIRPORT,
        pointRadius = 4,
        labelColor = NAVAID_LABEL_COLOR_AIRPORT,
        labelSize = 8,
        enabled = true,
        maxRangeKm = 1200,
        i18n_on = "map.airports_nav.on",
        i18n_off = "map.airports_nav.off",
    },
    {
        id = "rsbn",
        type = NAV_RSBN,
        color = NAVAID_COLOR_RSBN,
        pointRadius = 12,
        labelColor = NAVAID_LABEL_COLOR_RSBN,
        labelSize = 8,
        enabled = true,
        maxRangeKm = 2000, -- RSBN has longer range
        i18n_on = "map.rsbn.on",
        i18n_off = "map.rsbn.off",
    },
    --{
    --    id = "alpha",
    --    type = NAV_VLF_ALPHA,
    --    color = { 0.2, 0.8, 0.4, 0.9 }, -- Green (Soviet RSDN-20 Alpha)
    --    pointRadius = 6,
    --    labelColor = { 0.3, 0.9, 0.5, 0.8 },
    --    labelSize = 9,
    --    enabled = true,
    --    maxRangeKm = 10000, -- VLF stations visible at global scale
    --    i18n_on = "map.alpha.on",
    --    i18n_off = "map.alpha.off",
    --},
    --{
    --    id = "omega",
    --    type = NAV_VLF_OMEGA,
    --    color = { 0.9, 0.8, 0.2, 0.9 }, -- Yellow/Gold (international Omega)
    --    pointRadius = 6,
    --    labelColor = { 1.0, 0.9, 0.3, 0.8 },
    --    labelSize = 9,
    --    enabled = true,
    --    maxRangeKm = 10000, -- VLF stations visible at global scale
    --    i18n_on = "map.omega.on",
    --    i18n_off = "map.omega.off",
    --},
}

--------------------------------------------------------------------------------
-- Fixed hyperbolic navigation-chart grids plus optional live receiver LOPs.
--------------------------------------------------------------------------------
HYPERBOLIC_USE_BEZIER          = true -- False preserves the original straight-segment renderer.
hyperbolic_layers               = {
    {
        id = "omega_grid",
        enabled = false,
        i18n_on = "map.omega_grid.on",
        i18n_off = "map.omega_grid.off",
    },
    {
        id = "alpha_grid",
        enabled = false,
        i18n_on = "map.alpha_grid.on",
        i18n_off = "map.alpha_grid.off",
    },
    {
        id = "loran_grid",
        enabled = false,
        i18n_on = "map.loran_grid.on",
        i18n_off = "map.loran_grid.off",
    },
    {
        id = "chayka_grid",
        enabled = false,
        i18n_on = "map.chayka_grid.on",
        i18n_off = "map.chayka_grid.off",
    },
    {
        id = "lops",
        enabled = true,
        i18n_on = "map.lops.on",
        i18n_off = "map.lops.off",
    },
}

--------------------------------------------------------------------------------
-- Airway Layer Configuration
--------------------------------------------------------------------------------
-- Custom airway types
NAV_AIRWAY_HIGH                 = 103 -- Upper ATS routes (XP-AWY1100 level 2)
NAV_AIRWAY_LOW                  = 104 -- Lower ATS routes (XP-AWY1100 level 1)

-- MARK: AIRWAY LAYERS
-- Airway layers: High and Low altitude airways from earth_awy.dat
airway_layers                   = {
    {
        id = "airways_high",
        level = 2,                      -- XP-AWY1100 level 2 = High
        color = { 0.4, 0.6, 1.0, 0.5 }, -- Blue, semi-transparent
        lineWidth = 1,
        labelColor = { 0.5, 0.7, 1.0, 0.6 },
        labelSize = 7,
        enabled = false,   -- OFF by default for performance
        maxRangeKm = 2000, -- Hide when zoomed out too far
        minRangeKm = 10,   -- Hide when zoomed in too close
        i18n_on = "map.airways_high.on",
    },
    {
        id = "airways_low",
        level = 1,                      -- XP-AWY1100 level 1 = Low
        color = { 0.6, 0.4, 0.3, 0.5 }, -- Brown/amber, semi-transparent
        lineWidth = 1,
        labelColor = { 0.7, 0.5, 0.4, 0.6 },
        labelSize = 7,
        enabled = false,   -- OFF by default for performance
        -- Same as high: where upper routes were withdrawn (FRA), the lower network is all
        -- that is published, and a shorter limit made whole regions look empty.
        maxRangeKm = 2000,
        minRangeKm = 10,
        i18n_on = "map.airways_low.on",
    },
}

--------------------------------------------------------------------------------
-- Free Route Airspace (FRA) areas from airspaces/airspace.txt (fra.lua)
--------------------------------------------------------------------------------
FRA_EDGE_STEP_DEG               = 0.5 -- densify polygon edges longer than this before projecting
FRA_BUILD_SLICE_AREAS           = 8   -- areas projected per worker yield
FRA_DASH_PX                     = 7
FRA_GAP_PX                      = 4

fra_layers                      = {
    {
        id = "fra_areas",
        color = { 0.72, 0.60, 1.00, 0.65 }, -- Lavender, dashed outline
        labelColor = { 0.80, 0.72, 1.00, 0.85 },
        labelSize = 8,
        enabled = false,
        maxRangeKm = 4000,
        i18n_on = "map.fra_areas.on",
    },
}

--------------------------------------------------------------------------------
-- Route Layer Configuration (Normal FPLN + NVU)
--------------------------------------------------------------------------------
-- Route colours and stroke weights, shared by routes.lua and the legend (chrome_layout.lua).
-- Routes are the most important thing on the map: drawn wider than anything else, over a
-- dark casing (MAP_HALO_COLOR) so they stay readable across navaid clutter.
ROUTE_COLOR_LINE                = { 0.36, 0.92, 0.46, 1.0 }
ROUTE_COLOR_WAYPOINT            = { 0.80, 1.00, 0.84, 1.0 }
ROUTE_COLOR_FIRST_WPT           = { 1.00, 1.00, 1.00, 1.0 }
NVU_ROUTE_COLOR                 = { 1.00, 0.30, 0.92, 1.0 }
PROCEDURE_COLOR                 = { 0.98, 0.74, 0.20, 1.0 }
PROCEDURE_CONTEXT_COLOR         = { 0.98, 0.74, 0.20, 0.35 }
PROCEDURE_MISSED_COLOR          = { 1.00, 0.50, 0.22, 0.90 }
ROUTE_LINE_WIDTH                = 2.5
NVU_ROUTE_LINE_WIDTH            = 2.5
PROCEDURE_LINE_WIDTH            = 2
ROUTE_CASING_WIDTH              = 1.5 -- per side
NVU_CONSTRUCTION_LABEL_SIZE     = 10  -- meridian / sigma / angle-arc labels on the NVU route
-- NVU route drawn chart-style: ППМ circles with names, ОЗМПУ above / S below each leg.
NVU_LABEL_COLOR                 = { 1.00, 0.70, 0.97, 1.0 }
NVU_PPM_RADIUS                  = 5
NVU_PPM_LABEL_SIZE              = 10
NVU_LEG_LABEL_SIZE              = 9

route_layers                    = {
    {
        id = "fpln_route",
        enabled = true,
        i18n_on = "map.routes.fpln.on",
        i18n_off = "map.routes.fpln.off",
    },
    {
        id = "nvu_route",
        enabled = true,
        i18n_on = "map.routes.nvu.on",
        i18n_off = "map.routes.nvu.off",
    },
    {
        -- Meridians, σ arcs and per-leg calculation boxes on the NVU route (debugging aid).
        id = "nvu_construction",
        enabled = false,
        i18n_on = "map.routes.nvu_construction.on",
        i18n_off = "map.routes.nvu_construction.off",
    },
    {
        id = "procedure_route",
        enabled = true,
        i18n_on = "map.routes.procedure.on",
        i18n_off = "map.routes.procedure.off",
    },
    {
        id = "procedure_missed",
        enabled = false,
        i18n_on = "map.routes.missed.on",
        i18n_off = "map.routes.missed.off",
    },
    {
        id = "procedure_dme_labels",
        enabled = true,
        i18n_on = "map.routes.dme_labels.on",
        i18n_off = "map.routes.dme_labels.off",
    },
    {
        id = "procedure_annotations",
        enabled = true,
        i18n_on = "map.routes.annotations.on",
        i18n_off = "map.routes.annotations.off",
    },
}

airport_surface_layers                = {
    {
        id = "airport_surfaces",
        enabled = true,
        label_on = "Airport surfaces: ON",
        label_off = "Airport surfaces: OFF",
    },
}

--------------------------------------------------------------------------------
-- NOTAM Layer Configuration
--------------------------------------------------------------------------------
notam_layers                          = {
    {
        id = "simbrief_notams",
        enabled = true,
        label_on = "SimBrief NOTAMs: ON",
        label_off = "SimBrief NOTAMs: OFF",
        color = { 1.0, 0.55, 0.15, 0.9 },
        airportColor = { 1.0, 0.78, 0.35, 0.95 },
        areaColor = { 1.0, 0.45, 0.15, 0.8 },
        areaFillColor = { 1.0, 0.32, 0.12, 0.12 },
        labelColor = { 1.0, 0.86, 0.55, 0.95 },
        severityColors = {
            closed = {
                line = { 0.92, 0.20, 0.18, 0.92 },
                fill = { 0.92, 0.20, 0.18, 0.16 },
                marker = { 0.98, 0.28, 0.25, 0.96 },
                label = { 1.00, 0.82, 0.82, 0.98 },
            },
            hazard = {
                line = { 0.95, 0.48, 0.12, 0.90 },
                fill = { 0.95, 0.48, 0.12, 0.14 },
                marker = { 1.00, 0.58, 0.18, 0.95 },
                label = { 1.00, 0.88, 0.68, 0.98 },
            },
            limited = {
                line = { 0.93, 0.72, 0.16, 0.88 },
                fill = { 0.93, 0.72, 0.16, 0.12 },
                marker = { 0.98, 0.80, 0.30, 0.95 },
                label = { 1.00, 0.94, 0.72, 0.98 },
            },
            advisory = {
                line = { 0.27, 0.55, 0.95, 0.88 },
                fill = { 0.27, 0.55, 0.95, 0.12 },
                marker = { 0.40, 0.65, 1.00, 0.95 },
                label = { 0.82, 0.90, 1.00, 0.98 },
            },
            info = {
                line = { 0.58, 0.62, 0.68, 0.84 },
                fill = { 0.58, 0.62, 0.68, 0.10 },
                marker = { 0.72, 0.76, 0.82, 0.92 },
                label = { 0.90, 0.92, 0.95, 0.96 },
            },
        },
    },
}

AIRWAY_HIGHLIGHT_COLOR          = { 1.0, 0.8, 0.2, 0.9 }
AIRWAY_HIGHLIGHT_LABEL_COLOR    = { 1.0, 0.9, 0.4, 1.0 }
AIRWAY_BEARING_CIRCLE_RADIUS_PX = 48
AIRWAY_BEARING_TICK_LEN_PX      = 6
AIRWAY_BEARING_LABEL_SIZE       = 8
AIRWAY_BEARING_MAX_RANGE_KM     = 800
AIRWAY_BEARING_SCALE_REF_KM     = 200
AIRWAY_BEARING_SCALE_MIN        = 0.7
AIRWAY_BEARING_SCALE_MAX        = 2.2
AIRWAY_DIR_ARROW_LEN_PX         = 12
AIRWAY_DIR_ARROW_W_PX           = 6
AIRWAY_ONEWAY_LIGHTEN           = 0.25

--------------------------------------------------------------------------------
-- Map Toolbar Configuration
--------------------------------------------------------------------------------
TOOLBAR_BTN_SIZE     = 32
TOOLBAR_BTN_MARGIN   = 2
TOOLBAR_PADDING      = 4
TOOLBAR_RIGHT_MARGIN = 8

-- Toolbar button definitions
-- mode: "tool" = mutually exclusive active tool, "toggle" = on/off state, "momentary" = action on click
toolbar_items        = {
    { id = "pan",             tooltip = "map.toolbar.pan",             mode = "tool",      icon = "pan" },
    { id = "zoom_in",         tooltip = "map.toolbar.zoom_in",         mode = "momentary", icon = "zoom_in" },
    { id = "zoom_out",        tooltip = "map.toolbar.zoom_out",        mode = "momentary", icon = "zoom_out" },
    { id = "add_waypoint",    tooltip = "map.toolbar.add_waypoint",    mode = "tool",      icon = "add_waypoint" },
    { id = "snap_waypoint",   tooltip = "map.toolbar.snap_waypoint",   mode = "toggle",    icon = "snap_waypoint" },
    { id = "measure",         tooltip = "map.toolbar.measure",         mode = "tool",      icon = "measure" },
    { id = "angles",          tooltip = "map.toolbar.angles",          mode = "tool",      icon = "angles" },
    { id = "angles_free",     tooltip = "map.toolbar.angles_free",     mode = "tool",      icon = "angles_free" },
    { id = "protractor",      tooltip = "map.toolbar.protractor",      mode = "tool",      icon = "protractor" },
    { id = "center_route",    tooltip = "map.toolbar.center_route",    mode = "momentary", icon = "center_route" },
    { id = "center_aircraft", tooltip = "map.toolbar.center_aircraft", mode = "momentary", icon = "center_aircraft" },
    { id = "layers",          tooltip = "map.toolbar.layers",          mode = "toggle",    icon = "layers" },
    { id = "grid_toggle",     tooltip = "map.toolbar.grid_toggle",     mode = "toggle",    icon = "grid_toggle" },
    { id = "ref_meridian",    tooltip = "map.toolbar.ref_meridian",    mode = "toggle",    icon = "ref_meridian" },
}

--------------------------------------------------------------------------------
-- Projection Widget Configuration
--------------------------------------------------------------------------------
proj_widget          = {
    seg_w = 22,
    seg_h = 18,
    pad = 2,
    gap = 1,
    colors = {
        bg = { 0.10, 0.12, 0.14, 0.85 },
        border = { 0.30, 0.35, 0.40, 0.9 },
        icon = { 0.75, 0.80, 0.85, 0.9 },
        hover = { 0.25, 0.30, 0.35, 0.95 },
        active = { 0.20, 0.38, 0.55, 0.95 },
        active_icon = { 0.95, 0.98, 1.00, 1.0 },
        tooltip_bg = { 0.08, 0.10, 0.12, 0.95 },
    },
    state = {
        hovered_index = nil,
        pressed_index = nil,
        tooltip_text = nil,
        tooltip_title = false,
        tip_key = false,    -- cached tooltip layout (ui.lua drawProjectionWidget)
        tip_layout = false,
        rects = {},
    },
    choices = {
        { id = "mercator",    proj = "mercator",    center = "equatorial", tooltip = "map.proj.mercator",    icon = "mercator" },
        { id = "equatorial",  proj = "gnomonic",    center = "equatorial", tooltip = "map.proj.equatorial",  icon = "equatorial" },
        { id = "polar",       proj = "gnomonic",    center = "polar",      tooltip = "map.proj.polar",       icon = "polar" },
        { id = "perspective", proj = "perspective", center = "start",      tooltip = "map.proj.perspective", icon = "perspective" },
        { id = "start",       proj = "gnomonic",    center = "start",      tooltip = "map.proj.start",       icon = "start" },
        { id = "grid_dep", proj = "grid", center = "start", grid_ref = "dep", tooltip = "map.proj.grid_dep", icon = "grid", width = 46 },
        { id = "grid_arr", proj = "grid", center = "start", grid_ref = "arr", tooltip = "map.proj.grid_arr", icon = "grid", width = 46 },
    },
}

--------------------------------------------------------------------------------
-- Toolbar Icon Drawing Functions
--------------------------------------------------------------------------------
-- Load toolbar icons from the editor/assets PNG set.
-- Fall back to vector placeholders if an icon texture is missing or failed to load.

TOOLBAR_ICON_RASTER_SIZE = 64
TOOLBAR_ICON_DRAW_PADDING = 2

toolbar_icon_files = {
    pan             = "pan.png",
    zoom_in         = "zoom_in.png",
    zoom_out        = "zoom_out.png",
    add_waypoint    = "add.png",
    snap_waypoint   = "snap.png",
    measure         = "ruler.png",
    angles          = "angles.png",
    angles_free     = "angles_free.png",
    protractor      = "protractor.png",
    center_route    = "center_route.png",
    center_aircraft = "center_ac.png",
    layers          = "layers.png",
    grid_toggle     = "grid.png",
    ref_meridian    = "ref.png",
    projections     = "projections.png",
}
-- Keep cold GDAL/GEOS ingestion serial. These are background native jobs, but
-- running several together still creates enough CPU/I/O contention to starve
-- X-Plane's foreground simulation thread during the initial map load.
MAX_CONCURRENT_VECTOR_LOADS = 1

-- Right-click info picker (info.lua). Pick radii are screen px; line features get a small penalty so a
-- point symbol sitting on a line sorts ahead of it in the candidate list.
INFO_PICK_RADIUS_PX         = 12
INFO_SEGMENT_RADIUS_PX      = 8
INFO_LINE_PENALTY_PX        = 4
INFO_MAX_CANDIDATES         = 8
RMB_CLICK_SLOP_PX           = 4 -- a right press moving further than this pans instead of picking
INFO_HIGHLIGHT_COLOR        = { 1.0, 0.9, 0.2, 0.95 }
INFO_HOVER_COLOR            = { 0.94, 0.96, 1.00, 0.70 }
-- Docked info card (drawMapText sizes; the helper scales them by 1.5)
INFO_CARD_W                 = 290
INFO_CARD_PAD               = 8
INFO_CARD_HEADER_H          = 28
INFO_CARD_SUBTITLE_H        = 18
INFO_CARD_CYCLE_H           = 22
INFO_CARD_FOOTER_H          = 30
INFO_CARD_TITLE_SIZE        = 11
INFO_CARD_TEXT_SIZE         = 9
INFO_CARD_SMALL_SIZE        = 8
INFO_CARD_LINE_H            = 17
INFO_CARD_SECTION_H         = 22
INFO_CARD_SCROLL_STEP       = 34
INFO_CARD_BG                = { 0.05, 0.07, 0.09, 0.94 }
INFO_CARD_BUTTON_BG         = { 0.13, 0.17, 0.21, 1.00 }
INFO_CARD_BUTTON_HOVER_BG   = { 0.20, 0.27, 0.34, 1.00 }

-- Measuring tools (overlays.lua). One meaning per hue across every tool: the measured
-- line is white, true references yellow, magnetic references cyan, aircraft heading orange.
TOOL_LINE_COLOR             = { 0.94, 0.96, 1.00, 1.00 }
TOOL_TRUE_COLOR             = { 1.00, 0.88, 0.36, 1.00 }
TOOL_MAG_COLOR              = { 0.36, 0.86, 1.00, 1.00 }
TOOL_HDG_COLOR              = { 1.00, 0.58, 0.20, 1.00 }
TOOL_HINT_COLOR             = { 0.78, 0.86, 0.94, 0.90 }
TOOL_PLATE_BG               = { 0.03, 0.05, 0.07, 0.86 }
PROTRACTOR_DISC_COLOR       = { 0.03, 0.05, 0.07, 0.30 }
TOOL_LINE_WIDTH             = 2
TOOL_REF_LINE_WIDTH         = 1.5
TOOL_CASING_WIDTH           = 1   -- per side
TOOL_LABEL_SIZE             = 10  -- readout plates
TOOL_SCALE_LABEL_SIZE       = 9   -- protractor scales, north tags
TOOL_PLATE_GAP              = 10  -- px between a readout plate and its anchor point
TOOL_HANDLE_RADIUS          = 4.5
TOOL_HANDLE_HIT_PX          = 12  -- grab radius for handles
TOOL_LINE_HIT_PX            = 7   -- grab distance from a tool's line (delete / hover)
PROTRACTOR_SIZE_HANDLE_BRG  = 135 -- true bearing of the rose's resize handle (clear of labels)
AIRPORT_SURFACE_VIEW_MARGIN_PX    = 32
AIRPORT_SURFACE_MAX_VISIBLE       = 12
AIRPORT_SURFACE_TAXI_HIT_PX       = 6
AIRPORT_SURFACE_STAND_HIT_PX      = 7
AIRPORT_SURFACE_RUNWAY_HIT_PX     = 4

--------------------------------------------------------------------------------
-- Coordinate Validation and Safety Functions
--------------------------------------------------------------------------------

-- Maximum reasonable screen coordinate distance (in pixels)
-- Used to detect and filter extreme projection values
MAX_SCREEN_COORD = 50000

GRID_LINE_WIDTH_NORMAL = 1
GRID_LINE_WIDTH_EMPHASIZED = 2
REF_MERIDIAN_COLOR = { 0.80, 0.86, 0.94, 0.40 }
GRID_ZERO_EPSILON = 1e-6



-- Experimental navaid query
--
--
--
--
--


SAMPLE_GRID     = 10  -- 7x7 = 49 samples
ROWS_PER_SLICE  = 1   -- coroutine yield granularity
MAX_RANGE_KM    = 2000
EXPIRE_TIME_SEC = 2.0 -- hysteresis window
