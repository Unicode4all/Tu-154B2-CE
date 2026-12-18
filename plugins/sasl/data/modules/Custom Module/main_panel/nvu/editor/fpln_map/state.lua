--------------------------------------------------------------------------------
-- Flight Planner Map - shared mutable state, deps shortcuts, datarefs
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Declares every piece of cross-file mutable state up front so later modules can
-- read/write it without ordering surprises. Three broad groups:
--   1. View state - the map_view table (range, projection, center mode, pan/rotation
--      offsets, perspective viewpoint). Written via view.lua setters, read everywhere.
--   2. Cache tables - one per layer (navaid_cache, navaid_screen_cache, airway_*,
--      grid_cache, route_*_cache, vector_projection_cache, airport_surface_*,
--      notam_screen_cache, aircraft_cache, map_rt_state, static_map_refresh_state).
--      Each carries a `valid` flag; projection.lua/render.lua decide when to rebuild.
--   3. Dep shortcuts - local aliases into the GIS module (geodesic, map_funcs,
--      projections) so call sites stay short.
--
-- IMPORTANT (see CLAUDE.md Rule 2): shared globals that can go nil use a `false`
-- sentinel instead (assigning nil to a component global removes the key and makes
-- every later read trigger SASL's "can't load component" error).
--------------------------------------------------------------------------------

-- NB: use false (not nil) so the key always exists on the SASL component table.
-- Assigning nil to a component global removes the key, and any later read then
-- triggers SASL's component-loader __index ("can't load component <name>").
t154_gis_native    = false
t154_gis_available = false
t154_gis_error     = false
native_navaid_index_ready = false
native_navaid_index_count = 0
native_navaid_index_error_logged = false
native_projection_error_logged = {}
USE_NATIVE_NAVAID_SCREEN_CACHE = false

simulation_time_sec      = globalPropertyi("sim/time/total_running_time_sec")
pa3_current_leg          = globalPropertyi("tu154b2/custom/nvu/pa3/current_leg")
map_footer_range_km_prop = createGlobalPropertyf("tu154b2/custom/nvu/map/range_km", 500)
map_footer_mode_key_prop = createGlobalPropertys("tu154b2/custom/nvu/map/mode_key", "efb.footer.map_mode_polar")

-- View state: everything that decides what the map shows. Read freely; write only
-- through the setters in view.lua (they normalise values and do the invalidation).
-- The projection pipeline may write the derived fields directly (see view.lua).
map_view = {
    -- Current map range (km from center to the nearer viewport edge)
    range_km = MAP_RANGE_KM_DEFAULT,
    -- "equatorial" = centered on equator, "polar" = North Pole, "start" = start point
    center_mode = "polar",
    -- "gnomonic", "mercator", "grid", or "perspective"
    projection = "gnomonic",
    -- Perspective altitude in km (tied to range_km for a dynamic zoom feel). At high
    -- altitude → orthographic-like; at low altitude → more gnomonic-like
    persp_alt_km = 35786, -- default: geostationary orbit
    -- Pan offset in km (applied to map center at draw time)
    pan_x = 0,
    pan_y = 0,
    -- Rotation angles for polar and equatorial projections (degrees); they set the
    -- center_lon for gnomonic projections
    polar_rot = 0, -- Rotation around North Pole (0-360)
    eq_rot = 0,    -- Horizontal rotation for equatorial/mercator (-180 to 180)
    grid_rot = 0,  -- Derived: grid-north-up rotation (grid projection only)
    -- Perspective viewpoint: the point on Earth directly below the satellite
    persp_lat = 0, -- (-89 to 89)
    persp_lon = 0, -- (-180 to 180); seeded from the route start when perspective is selected
}

-- NVU route infobox (collapsible overlay)
route_info_state                            = {}
route_info_state.collapsed                  = true
route_info_state.rect                       = { x = 0, y = 0, w = 0, h = 0 }
route_info_state.pad                        = 6
route_info_state.header_h                   = 16
route_info_state.line_h                     = 11
route_info_state.min_w                      = 160
route_info_state.margin                     = 8
route_info_state.box_y                      = false -- bottom of the box last frame (info card hangs below)

-- Read-only, updated asynchronously
visibleNavaids                              = {} -- key -> { nav = ..., lastSeen = time }
visibleRSBN                                 = {}
currentNavaids                              = {}
currentRSBN                                 = {}
currentViewport                             = 0
navaid_visibility_cleanup_pending           = true

-- Shared sizing / over-render margin for all layer RTs (they are all the same size).
-- No longer holds a handle: the map is composited from per-layer RTs (map_layers) so slow
-- layers (navaids) can bake independently without blocking fast ones (base/routes).
map_rt_state                          = {
    dirty = true,
    width = 0,          -- render-target pixel width (viewport + 2*margin_x)
    height = 0,         -- render-target pixel height (viewport + 2*margin_y)
    view_w = 0,         -- viewport width the RT was sized for
    view_h = 0,         -- viewport height the RT was sized for
    margin_x = 0,       -- per-side over-render margin in px (x)
    margin_y = 0,       -- per-side over-render margin in px (y)
    margin_frac = -1,   -- margin fraction the RTs were sized for (-1 = never sized)
}

-- Per-layer render targets and their bake state (map_layers, map_layer_order,
-- layer_source_gen) are owned by the layer registry in layers.lua.
hyperbolic_grid_state                 = {
    shared_generation = -1,
    shared_topology = false,
    enabled_signature = "00001",
}
-- Viewport-sized RT holding the static screen-space chrome (frame, scale bar, range/
-- rotation text, N/pole indicator, legend). Rebuilt only when buildChromeKey changes;
-- blitted every frame. Not pan-translated (unlike map_rt_state). `key = false` sentinel
-- so it never holds nil (Rule 2); `handle` is a table field, so nil there is fine.
-- Map FBO redraw throttle (render.lua updateMapDrawThrottle): os.clock when the next
-- idle redraw is due, and whether something asked for a redraw on the next frame.
map_draw_throttle                     = { next_draw_at = 0, requested = true }

chrome_rt_state                       = {
    handle = nil,
    width = 0,
    height = 0,
    key = false,
}
map_rt_refresh_timer                  = sasl.createTimer()
static_map_refresh_state              = {
    generation = 0,
    worker = nil,
    request = nil,
    ready = false,
    progressed = false,
}
abandoned_native_projected_cache_jobs = {}

-- Per-frame draw/update profiling accumulators (see ENABLE_FRAME_PROFILING).
-- Mutated in place (never reassigned nil) so the component global stays valid.
frame_profile                         = {
    window_start = 0, -- os.clock() at the start of the current 1s window
    frames = 0,       -- draw() ticks counted this window
    sections = {},    -- [name] = accumulated seconds this window (for the average)
    maxes = {},       -- [name] = worst single-frame seconds this window (spike detector)
}
zoom_preview_state                          = {
    active = false,
    source_range_km = nil,
    target_range_km = nil,
    source_projection_key = nil,
    last_input_at = 0,
}
-- Each layer's built-for-view snapshot lives in map_layers[id].baked_* (see above)
interaction_preview_state                   = {
    pan_active = false,
    last_pan_input_at = 0,
}
-- pending_rebuild_reason is file-local in render.lua (assigned nil at runtime)
geoToMapMercator                = projections.geoToMercator
mapToGeo                        = projections.gnomonicToGeo
mapToGeoMercator                = projections.mercatorToGeo

notam_screen_cache                    = {
    valid = false,
    payload_key = nil,
    view_key = nil,
    airports = {},
    areas = {},
}

airport_surface_state                 = airport_surface_async.create_query_state()

airport_surface_query_state           = {
    generation = 0,
    active_generation = 0,
    active_key = nil,
    worker = nil,
    context = nil,
    progressed = false,
}

airport_surface_rebuild_state         = {
    generation = 0,
    active_generation = 0,
    fingerprint = nil,
    source_generation = 0,
    request = nil,
    worker = nil,
    progressed = false,
}

airport_surface_screen_cache          = {
    valid = false,
    airports = {},
    visible_order = {},
    fingerprint = nil,
    projection_type = nil,
    range_km = nil,
    projkey = nil,
}

airport_surface_log_state             = {
    key = nil,
    render_key = nil,
}

-- Airway projection cache (similar to navaid cache)
airway_cache                    = {
    valid = false,
    segments = {}, -- Projected segments ready for drawing
    last_range = 0,
    last_center_lat = 0,
    last_center_lon = 0,
}

-- Screen-space cache for projected airways (relative to map center, no pan)
airway_screen_cache             = {
    valid = false,
    version = 0,
    layers = {},   -- { [layer_id] = { segments = {...}, labels = {...} } }
    vor_nodes = {} -- { [key] = { px, py, bearings = {deg,...} } }
}

-- Screen-space cache for projected FRA areas (relative to map center, no pan)
fra_screen_cache                = {
    valid = false,
    layers = {},   -- { [layer_id] = { areas = { {runs, label_x, label_y, name, limits}, ... } } }
    last_range = 0,
    last_center_lat = 0,
    last_center_lon = 0,
}

-- Moved to gis/map_funcs.lua
getMagVarEast                   = map_funcs.getMagVarEast
magToTrue                       = map_funcs.magToTrue
trueToMag                       = map_funcs.trueToMag
lightenColor                    = map_funcs.lightenColor

notam_log_state = {
    payload_key = nil,
    view_key = nil,
    missing_payload_logged = false,
}

notam_severity_ranks = {
    info = 1,
    advisory = 2,
    limited = 3,
    hazard = 4,
    closed = 5,
}

notam_severity_labels = {
    info = "Info",
    advisory = "Advisory",
    limited = "Limited",
    hazard = "Hazard",
    closed = "Closed",
}

-- Toolbar runtime state
toolbar_state        = {
    hovered_id   = nil,
    pressed_id   = nil,
    active_tool  = "pan",                                                               -- default active tool
    toggles      = { grid_toggle = true, snap_waypoint = false, ref_meridian = false }, -- default toggle states
    tooltip_text = nil,
    btn_rects    = {},                                                                  -- populated each frame: { [id] = {x,y,w,h} }
}

-- Layers panel state (hit targets for toggles)
layers_panel_state   = {
    item_rects = {}, -- [key] = {x,y,w,h}
    dropdown = {
        key = false,
        rect = false,
        item_rects = {},
        scroll = 1,
        hovered_row = false,
    },
}

add_wpt_cursor       = {
    active = false,
    mx = 0,
    my = 0,
    cx = 0,
    cy = 0,
    lat = nil,
    lon = nil,
    snapped = false,
    snap_name = nil,
}


toolbar_icon_textures = {}

-- Fallback vector icon drawing (used only if texture draw is unavailable)
-- Each function draws an icon centered at (cx, cy) within radius r, using color.
-- Uses only SASL gl primitives: drawLine, drawCircle, drawTriangle, drawFrame, drawRectangle

toolbar_icon_funcs            = {}

--------------------------------------------------------------------------------
-- Geodesic Functions (from gis/geodesic.lua)
--------------------------------------------------------------------------------
subdivideGreatCircle            = geodesic.subdivideGreatCircle
getArcSegments                  = geodesic.getArcSegments
initialBearing                  = geodesic.initialBearing
rhumbDistance                   = geodesic.rhumbDistance
rhumbBearing                    = geodesic.rhumbBearing
rhumbDestination                = geodesic.rhumbDestination

-- Navaid projection cache
navaid_cache                = {
    valid = false,
    navaids = {},   -- Array of { type, lat, lon, id, freq } for VOR/NDB
    rsbn = {},      -- Array of { type, lat, lon, id, channel } for RSBN
    vlf_alpha = {}, -- Array of { type, lat, lon, id, name } for Alpha stations
    vlf_omega = {}, -- Array of { type, lat, lon, id, name } for Omega stations
    last_range = 0,
    last_center_lat = 0,
    last_center_lon = 0,
}

-- Screen-space cache for projected navaids (relative to map center, no pan)
navaid_screen_cache         = {
    valid = false,
    version = 0,
    build_seq = 0, -- bumped by every build; navaid_label_layout records the one it used
    layers = {}, -- [layer.type] = { items = { {px, py, label}, ... }, color, labelColor, ... }
}

-- Decluttered navaid render list built from navaid_screen_cache (label_declutter.lua)
navaid_label_layout         = {
    valid = false,
    source_seq = -1, -- navaid_screen_cache.build_seq this layout was built from
    cover = false,   -- cache-space rect the layout was culled to (false: everything)
    list = {}, -- { { layer, item, label_x, label_y }, ... } in draw order
}

visibleNavaids_version      = 0

-- Runtime state for vector layers (populated by loadVectorLayers)
-- Structure: { [layer_id] = { segments = {...}, loaded = bool }, ... }
vector_layer_data          = {}
vector_layer_load_state          = {
    initialized = false,
    complete = false,
    queue = {},
    active_jobs = {},
    total_layers = 0,
    loaded_layers = 0,
    started_at = nil,
    logged_total = false,
}

-- Navaid database initialization flags (async, non-blocking build)
-- navaid_database_initialized: all phases (navaid + native index + airway) complete
-- navaid_build_in_progress: a cold build is running (for the loading indicator)
-- native_navaid_index_built: native spatial index has been (re)built once post-load
navaid_database_initialized = false
navaid_build_in_progress    = false
native_navaid_index_built   = false

-- Dragging state for pan
is_dragging                 = false
drag_start_x                = 0
drag_start_y                = 0
drag_start_pan_x            = 0
drag_start_pan_y            = 0

-- Dragging state for 3D rotation (shift+drag for perspective)
is_rotating                 = false
rotate_start_x              = 0
rotate_start_y              = 0
rotate_start_lat            = 0
rotate_start_lon            = 0

-- Measuring-tool instances (geo-anchored; drawn by overlays.lua, edited by input.lua)
angles_instances            = {} -- { anchor_lat/lon, current_lat/lon }
angles_free_instances       = {} -- { anchor_*, arm1_*, arm2_*, stage = "arm1"|"arm2"|"done" }
measure_instances           = {} -- { anchor_lat/lon, current_lat/lon }
protractor_roses            = {} -- { center_lat/lon, radius_km }

-- Handle drag shared by every measuring tool. handle = the instance's lat/lon field
-- prefix ("anchor", "current", "arm1", "arm2", "center") or "radius" (protractor size);
-- creating = the instance was made by this press (dropped on release if degenerate).
tool_drag                   = { active = false, tool = false, index = 0, handle = false,
                                creating = false, start_x = 0, start_y = 0 }

-- Measuring-tool handle under the cursor (or being dragged), for hover highlighting.
-- tool = toolbar id, index = instance, handle = handle name or "body"; false = none.
tool_hover                  = { tool = false, index = 0, handle = false }
-- Keyboard modifier state (tracked via onKeyDown/onKeyUp)
shift_pressed               = false
-- Info tool (info.lua). candidates = every feature under the last click, nearest first;
-- index = the one shown (target mirrors candidates[index], false = none). hover = the
-- candidate under the cursor (ring only). rects = last drawn card hit rects.
info_state                  = {
    active = false, target = false, candidates = {}, index = 1,
    hover = false, hover_x = -1, hover_y = -1, hover_btn = false,
    click_x = -1, click_y = -1, scroll = 0,
    rects = { card = false, body = false, close = false, prev = false, next = false, actions = {} },
    layout = false, layout_key = false, layout_at = 0,
}




--------------------------------------------------------------------------------
-- View State Caching System
--------------------------------------------------------------------------------
-- Tracks view parameters to detect when cached projections need invalidation.
-- All projection caches check against this state before drawing.
--
-- OPTIMIZATION: Caches store coordinates relative to map center (without pan offset).
-- Pan offset is applied at draw time, avoiding full re-projection on pan.

cached_view_state   = false
cached_pan_offset_x = 0
cached_pan_offset_y = 0

--------------------------------------------------------------------------------
-- Projection Caches
--------------------------------------------------------------------------------
-- Vector projected coordinates cache: [layer_id] = { valid, segments, points }
vector_projection_cache = {}

-- Grid cache: { valid, meridians, parallels, labels }
grid_cache = {
    valid = false,
    meridians = {}, -- Array of {x1, y1, x2, y2} for simple lines or {points={}} for polylines
    parallels = {}, -- Array of {x1, y1, x2, y2} or {points={}} or {cx, cy, radius} for circles
    labels = {},    -- Array of {x, y, text, align}
}

-- Route arc cache: [leg_key] = { arc_points = {...} }
-- arc_points are in lat/lon, screen_points computed per frame only when view changes
route_arc_cache = {}

-- Route screen points cache (invalidated with view)
route_screen_cache = {
    valid = false,
    waypoint_count = 0,
    legs = {}, -- [leg_key] = { screen_points = {...} }
}

procedure_screen_cache = {
    segments = {},
}

route_cache_waypoints_key = ""

nvu_route_screen_cache = {
    valid = false,
    leg_count = 0,
    legs = {}
}

nvu_route_cache_key = ""

--- Check if a coordinate value is valid (not NaN, not Inf, within reasonable bounds)
-- @param val The coordinate value to check
-- @return true if valid, false otherwise
-- Moved to gis/map_funcs.lua
isValidCoord = map_funcs.isValidCoord
isValidPoint = map_funcs.isValidPoint
pointDistance = map_funcs.pointDistance
pointToSegmentDistance = map_funcs.pointToSegmentDistance
subdividePoints = map_funcs.subdividePoints

--------------------------------------------------------------------------------
-- Additional Projection Caches (for performance optimization)
--------------------------------------------------------------------------------
-- Aircraft position cache
aircraft_cache = {
    valid = false,
    px = 0,
    py = 0,
    screen_hdg = 0,
    ac_hdg = 0, -- true heading of the last update; draw() re-projects with it
}

-- Moved to gis/map_funcs.lua
angleTo360 = map_funcs.angleTo360
remainder = map_funcs.remainder
calcBearing360 = map_funcs.calcBearing360
calcNVUConvergenceE = map_funcs.calcNVUConvergenceE
computeNVULegEndpoint = map_funcs.computeNVULegEndpoint
computeNVULegEndpoint_XNVU = map_funcs.computeNVULegEndpoint_XNVU

--------------------------------------------------------------------------------
-- Vector layer helpers (GeoJSON parsers retained for legacy source formats)
--------------------------------------------------------------------------------
computeBoundingBox = geojson_mod.computeBoundingBox
parseGeoJSON = geojson_mod.parseGeoJSON

-- Load all configured vector layers (called once on first draw)
vector_layers_initialized = false

--------------------------------------------------------------------------------
-- Map Utility Functions (from gis/map_funcs.lua)
--------------------------------------------------------------------------------
isPointVisible = map_funcs.isPointVisible
findEdgeCrossing = map_funcs.findEdgeCrossing

-- Track whether vector layer caches are valid for current frame
vector_cache_valid = false

