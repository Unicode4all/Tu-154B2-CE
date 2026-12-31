--------------------------------------------------------------------------------
-- Flight Planner Map - navaid query, worker, cache and rendering
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Owns the VOR/NDB/FIX/airport/RSBN/VLF layers. The static-map cache worker queries the
-- current viewport from the native spatial index (or the GIS module) inline and merges
-- results into visibleNavaids/visibleRSBN with a hysteresis window so symbols don't
-- flicker at the viewport edge while panning.
--
-- pumpNavaidDatabaseInit : drives the 3-phase async DB build (navaid cache -> native
--   index -> airway cache); call once per frame, cheap once done.
-- requestNavaidUpdate -> queryNavaidViewport -> mergeDiscoveredNavaids : the query
--   pipeline, run by the cache worker. expireOldNavaids ages out stale entries.
-- buildNavaidScreenCacheProgressive : project visible navaids to screen space (cached,
--   pan added at draw time). label_declutter.lua turns it into navaid_label_layout;
--   drawNavaidItem draws one symbol + placed label from that layout.
-- queryVLFStations : global Alpha/Omega stations from rsdn_catalog (zoom-independent).
-- toggle/getNavaidLayer : layer state (toggles go through invalidateMapCaches).
--------------------------------------------------------------------------------

-- File-local query key. Must stay local: assigned nil at runtime, and assigning nil to a
-- SASL component global removes the key (breaking later reads).
local lastKey
-- nav table -> visibleNavaids key (weak: entries go with the navaid tables).
local navaid_key_cache = setmetatable({}, { __mode = "k" })

function rebuildNativeNavaidIndex()
    native_navaid_index_ready = false
    native_navaid_index_count = 0

    if not t154_gis_available or not t154_gis_native or not t154_gis_native.rebuildNavaidIndex then
        return
    end

    if not gis.getNativeNavaidIndexRecords then
        return
    end

    local records = gis.getNativeNavaidIndexRecords()
    local count, err = t154_gis_native.rebuildNavaidIndex(records)
    if count then
        native_navaid_index_ready = true
        native_navaid_index_count = count
        native_navaid_index_error_logged = false
        sasl.logInfo(string.format("FPLN Map: native navaid spatial index ready (%d records)", count))
        return
    end

    if not native_navaid_index_error_logged then
        native_navaid_index_error_logged = true
        sasl.logWarning("FPLN Map: native navaid spatial index unavailable; using Lua navaid queries: " ..
            tostring(err or t154_gis_native.getLastError()))
    end
end

-- Per-frame budget for the non-blocking navaid/airway database build.
local DB_BUILD_BUDGET_SEC = 0.008

-- Drive the navaid + airway database initialization without freezing the sim.
-- Call once per frame from update(); idempotent and cheap once finished.
--
-- Phases (each advances only when the previous one is loaded):
--   1. navaid cache  - disk fast-path, else async build of the X-Plane nav DB
--   2. native index  - rebuilt once after the navaid cache is in memory
--   3. airway cache   - disk fast-path, else async parse (needs navaids first)
function pumpNavaidDatabaseInit()
    if navaid_database_initialized then return end

    -- Phase 1: navaid cache (5-15s cold build, near-instant from disk)
    if not gis.isCacheLoaded() then
        navaid_build_in_progress = true
        gis.pumpNavaidCacheBuild(DB_BUILD_BUDGET_SEC)
        if not gis.isCacheLoaded() then
            return
        end
        local stats = gis.getCacheStats()
        sasl.logInfo(string.format(
            "FPLN Map: Navaid database ready (%d VOR, %d NDB, %d FIX, %d airports, %d RSBN)",
            stats.vorCount, stats.ndbCount, stats.fixCount, stats.airportCount, stats.rsbnCount))
        -- A map build that ran while the database was loading queried nothing; re-query.
        invalidateMapCaches({ "navaid" }, "navaid_db")
    end

    -- Phase 2: native spatial index, built once from the loaded navaid cache
    if not native_navaid_index_built then
        rebuildNativeNavaidIndex()
        native_navaid_index_built = true
    end

    -- Phase 3: airway cache (depends on navaids; disk fast-path or async parse)
    if not gis.isAirwayCacheLoaded() then
        gis.pumpAirwayCacheBuild(DB_BUILD_BUDGET_SEC)
        if not gis.isAirwayCacheLoaded() then
            return
        end
        local airwayStats = gis.getAirwayStats()
        sasl.logInfo(string.format("FPLN Map: Airway database ready (%d high, %d low, %d unresolved)",
            airwayStats.highSegments, airwayStats.lowSegments, airwayStats.unresolvedFixes))
    end

    navaid_build_in_progress = false
    navaid_database_initialized = true
    sasl.logInfo("FPLN Map: Navigation database initialization complete")
end

--------------------------------------------------------------------------------
-- Navaid Query and Drawing Functions
--------------------------------------------------------------------------------

-- Merge one viewport query into visibleNavaids/visibleRSBN. Returns true when the visible
-- set changed (visibleNavaids_version is bumped); the calling worker rebuilds the screen
-- caches itself, so no markStaticMapDirty here (it would abandon that worker).
local function navEntryChanged(existing, nav)
    if not existing or not existing.nav then
        return true
    end

    local old = existing.nav
    -- The native index query returns the same record table every time (fast path).
    if old == nav then
        return false
    end
    return old.id ~= nav.id or
        old.type ~= nav.type or
        old.lat ~= nav.lat or
        old.lon ~= nav.lon or
        old.freq ~= nav.freq or
        old.name ~= nav.name or
        old.power ~= nav.power
end

-- Merge one query result set (key -> nav) into a visible set, in place. Returns true
-- when an entry was added or its navaid changed.
local function mergeVisibleSet(visible, seen, now)
    local changed = false
    for key, nav in pairs(seen) do
        local existing = visible[key]
        if navEntryChanged(existing, nav) then
            changed = true
        end
        if existing then
            existing.nav = nav
            existing.lastSeen = now
        else
            visible[key] = { nav = nav, lastSeen = now }
        end
    end
    return changed
end

function mergeDiscoveredNavaids(seenNow, rsbnSeenNow)
    local now = get(simulation_time_sec)
    local changed = mergeVisibleSet(visibleNavaids, seenNow, now)
    if mergeVisibleSet(visibleRSBN, rsbnSeenNow, now) then
        changed = true
    end

    if type(currentViewport) == "table" then
        for key, entry in pairs(visibleNavaids) do
            if entry and entry.nav and isInViewport(entry.nav, currentViewport) and not seenNow[key] then
                visibleNavaids[key] = nil
                changed = true
            end
        end

        for key, entry in pairs(visibleRSBN) do
            if entry and entry.nav and isInViewport(entry.nav, currentViewport) and not rsbnSeenNow[key] then
                visibleRSBN[key] = nil
                changed = true
            end
        end
    end

    currentNavaids = visibleNavaids
    currentRSBN = visibleRSBN
    navaid_visibility_cleanup_pending = false

    if changed then
        visibleNavaids_version = visibleNavaids_version + 1
    end
    return changed
end

function computeViewport(center_lat, center_lon, range_km)
    return map_funcs.computeViewport(center_lat, center_lon, range_km, 2.5)
end

-- One bounding-box query of the in-memory navaid cache (native spatial index when
-- available). Returns key -> nav maps for navaids and RSBN stations.
function queryNavaidViewport(viewport)
    -- Database still building: nil, so the caller retries once it is ready.
    if not gis.isCacheLoaded() then
        return nil
    end

    local seenNow     = {} -- key -> nav
    local rsbnSeenNow = {}
    local query_types = { NAV_VOR, NAV_NDB, NAV_FIX, NAV_AIRPORT, NAV_RSBN, NAV_VLF_ALPHA, NAV_VLF_OMEGA }
    local navaids, native_err

    -- Single fast bounding box query for VOR/NDB (replaces 100+ grid samples!)
    if native_navaid_index_ready and t154_gis_native and t154_gis_native.queryNavaids then
        navaids, native_err = t154_gis_native.queryNavaids(
            viewport.min_lat,
            viewport.max_lat,
            viewport.min_lon,
            viewport.max_lon,
            query_types
        )
        if not navaids and not native_navaid_index_error_logged then
            native_navaid_index_error_logged = true
            sasl.logWarning("FPLN Map: native navaid query failed; using Lua query: " ..
                tostring(native_err or t154_gis_native.getLastError()))
        end
    end

    if not navaids then
        navaids = gis.queryBoundingBox(
            viewport.min_lat,
            viewport.max_lat,
            viewport.min_lon,
            viewport.max_lon,
            query_types
        )
    end

    -- Build seen map. Keys are memoised per nav table: the native index query hands back
    -- the same tables on every query, so each key string is built once per session.
    for _, nav in ipairs(navaids) do
        local key = navaid_key_cache[nav]
        if not key then
            nav.type = tonumber(nav.type) or nav.type
            key = nav.type == NAV_RSBN and (nav.id .. "_RSBN") or (nav.id .. "_" .. nav.type)
            navaid_key_cache[nav] = key
        end
        if nav.type == NAV_RSBN then
            rsbnSeenNow[key] = nav
        else
            seenNow[key] = nav
        end
    end

    return seenNow, rsbnSeenNow
end

-- Re-query the navaids around the view when it moved/zoomed past the refresh threshold.
-- Runs inline in the cache worker, so the navaid screen stage of the same run already
-- sees the new set (a flight-loop fetch used to land a frame later and restart the whole
-- worker). Returns true when the visible set changed.
function requestNavaidUpdate(center_lat, center_lon, range_km)
    if range_km > MAX_RANGE_KM then
        lastKey = nil
        if next(visibleNavaids) == nil and next(visibleRSBN) == nil then
            return false
        end
        visibleNavaids = {}
        visibleRSBN = {}
        currentNavaids = visibleNavaids
        currentRSBN = visibleRSBN
        visibleNavaids_version = visibleNavaids_version + 1
        return true
    end

    local center_step_deg = getMapCenterRefreshThresholdDeg(range_km) * 0.5
    local range_step_km = getMapRangeRefreshThresholdKm(range_km) * 0.5
    local key =
        math.floor((center_lat / center_step_deg) + 0.5) .. ":" ..
        math.floor((center_lon / center_step_deg) + 0.5) .. ":" ..
        math.floor((range_km / range_step_km) + 0.5)

    if key == lastKey and not navaid_visibility_cleanup_pending then
        return false
    end
    lastKey = key

    local viewport = computeViewport(center_lat, center_lon, range_km)
    currentViewport = viewport
    local seenNow, rsbnSeenNow = queryNavaidViewport(viewport)
    if not seenNow then
        -- Not loaded yet: forget the key so the query after pumpNavaidDatabaseInit's
        -- invalidation runs instead of matching this one.
        lastKey = nil
        return false
    end
    return mergeDiscoveredNavaids(seenNow, rsbnSeenNow)
end

function isInViewport(nav, viewport)
    return nav.lat >= viewport.min_lat and nav.lat <= viewport.max_lat and
        nav.lon >= viewport.min_lon and nav.lon <= viewport.max_lon
end

function expireOldNavaids()
    if currentViewport == nil then return end

    local now = get(simulation_time_sec)
    local removed = false

    for key, entry in pairs(visibleNavaids) do
        -- Never expire if still in view
        if not isInViewport(entry.nav, currentViewport) then
            if now - entry.lastSeen > EXPIRE_TIME_SEC then
                visibleNavaids[key] = nil
                removed = true
            end
        end
    end

    for key, entry in pairs(visibleRSBN) do
        if not isInViewport(entry.nav, currentViewport) then
            if now - entry.lastSeen > EXPIRE_TIME_SEC then
                visibleRSBN[key] = nil
                removed = true
            end
        end
    end

    if removed then
        visibleNavaids_version = visibleNavaids_version + 1
        markStaticMapDirty()
    end
end

-- Query VLF stations (Alpha and Omega) from rsdn_catalog
-- These are global stations, loaded regardless of zoom level
queryVLFStations = function()
    local alpha = {}
    local omega = {}

    -- Access rsdn_catalog if available (loaded via component hierarchy)
    if rsdn_catalog and type(rsdn_catalog) == "table" then
        local net_alpha = rsdn_catalog.NETWORK_ALPHA or 1
        local net_omega = rsdn_catalog.NETWORK_OMEGA or 0

        -- Alpha stations (RSDN-20)
        if rsdn_catalog.getActiveStations then
            local alpha_stations = rsdn_catalog.getActiveStations(net_alpha)
            for _, station in ipairs(alpha_stations or {}) do
                table.insert(alpha, {
                    type = NAV_VLF_ALPHA,
                    lat = station.lat,
                    lon = station.lon,
                    id = station.id,
                    name = station.name,
                    freq = station.freq_khz,
                    power = station.power_kw,
                })
            end

            -- Omega stations
            local omega_stations = rsdn_catalog.getActiveStations(net_omega)
            for _, station in ipairs(omega_stations or {}) do
                table.insert(omega, {
                    type = NAV_VLF_OMEGA,
                    lat = station.lat,
                    lon = station.lon,
                    id = station.id,
                    name = station.name,
                    freq = station.freq_khz,
                    power = station.power_kw,
                })
            end
        end
    end

    return alpha, omega
end

function buildNavaidLabel(nav, nav_type)
    local label = nav.id or ""
    if nav_type == NAV_RSBN and nav.freq then
        label = label .. " ch" .. tostring(nav.freq)
    elseif (nav_type == NAV_VLF_ALPHA or nav_type == NAV_VLF_OMEGA) and nav.name then
        label = nav.name
    elseif nav_type == NAV_VOR then
        label = string.format("%s\n%s %s", nav.name or "", nav.id or "", nav.freq or "")
    elseif nav_type == NAV_NDB then
        label = string.format("%s %s", nav.name or "", nav.freq or "")
    elseif nav_type == NAV_FIX or nav_type == NAV_AIRPORT then
        label = nav.id or ""
    end
    return label
end

function buildNavaidScreenCacheProgressive(center_lat, center_lon, map_center_x, map_center_y, scale, range_km, proj_type)
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    local enabled_layers = {}
    local enabled_types = {}
    navaid_screen_cache.layers = {}
    navaid_screen_cache.valid = true
    navaid_screen_cache.build_seq = navaid_screen_cache.build_seq + 1

    for _, layer in ipairs(navaid_layers) do
        if layer.enabled and (not layer.maxRangeKm or range_km <= layer.maxRangeKm) then
            navaid_screen_cache.layers[layer.type] = {
                items = {},
                color = layer.color,
                labelColor = layer.labelColor,
                labelSize = layer.labelSize,
                pointRadius = layer.pointRadius,
                type = layer.type,
            }
            enabled_layers[layer.type] = layer
            enabled_types[#enabled_types + 1] = layer.type
        end
    end

    if USE_NATIVE_NAVAID_SCREEN_CACHE and not needsGridRotationFallback() and native_navaid_index_ready and t154_gis_native and
        t154_gis_native.buildNavaidScreenCache and #enabled_types > 0 then
        local viewport = type(currentViewport) == "table" and currentViewport or computeViewport(center_lat, center_lon, range_km)
        local native_view = buildNativeGISView(center_lat, center_lon, map_center_x, map_center_y, scale,
            (viewport.min_lat + viewport.max_lat) * 0.5,
            (viewport.min_lon + viewport.max_lon) * 0.5,
            math.abs(viewport.max_lat - viewport.min_lat) * 0.5 + 1,
            math.abs(viewport.max_lon - viewport.min_lon) * 0.5 + 1)
        local native_cache, native_err = t154_gis_native.buildNavaidScreenCache(
            viewport.min_lat,
            viewport.max_lat,
            viewport.min_lon,
            viewport.max_lon,
            enabled_types,
            native_view
        )
        if native_cache and native_cache.layers then
            mergeNativeNavaidScreenLayers(navaid_screen_cache.layers, native_cache.layers)
            annotateNavaidNorth(proj_func, center_lat, center_lon, map_center_x, map_center_y, scale)
            return
        end

        if not native_navaid_index_error_logged then
            native_navaid_index_error_logged = true
            sasl.logWarning("FPLN Map: native navaid screen cache failed; using Lua projection: " ..
                tostring(native_err or t154_gis_native.getLastError()))
        end
    end

    local processed = 0
    local function projectVisibleNavSet(visible_set)
        for _, entry in pairs(visible_set) do
            local nav = entry.nav
            local layer = nav and enabled_layers[nav.type]
            if layer then
                local px, py = proj_func(center_lat, center_lon, nav.lat, nav.lon, map_center_x, map_center_y, scale)
                if px and py then
                    local items = navaid_screen_cache.layers[nav.type].items
                    items[#items + 1] = {
                        px = px,
                        py = py,
                        lat = nav.lat,
                        lon = nav.lon,
                        id = nav.id,
                        type = nav.type,
                        nav = nav,
                        label = buildNavaidLabel(nav, nav.type),
                    }
                end
            end

            processed = processed + 1
            if processed % NAVAID_BUILD_SLICE_ITEMS == 0 then
                coroutine.yield()
            end
        end
    end

    projectVisibleNavSet(visibleNavaids)
    projectVisibleNavSet(visibleRSBN)
    annotateNavaidNorth(proj_func, center_lat, center_lon, map_center_x, map_center_y, scale)
end

-- Navaid types whose symbol is an azimuth ring, and the north it is oriented to: VOR
-- azimuths are magnetic, RSBN azimuths are true.
local NAVAID_NORTH_TYPES = { { NAV_VOR, "magnetic" }, { NAV_RSBN, "true" } }

-- Store on each VOR/RSBN cache item the screen angle of its reference north at the
-- station (north_deg, degrees CCW from +x), by projecting a point a few pixels along it.
-- The projections rotate north away from screen-up off the centre meridian.
function annotateNavaidNorth(proj_func, center_lat, center_lon, map_center_x, map_center_y, scale)
    local step_km = 20 / math.max(scale, 1e-6)
    for _, entry in ipairs(NAVAID_NORTH_TYPES) do
        local layer = navaid_screen_cache.layers[entry[1]]
        local magnetic = entry[2] == "magnetic"
        if layer then
            for _, item in ipairs(layer.items) do
                local north_true_bearing = magnetic and (getMagVarEast(item.lat, item.lon) or 0) or 0
                local nlat, nlon = geodesic.destinationPoint(item.lat, item.lon, north_true_bearing, step_km)
                local nx, ny = proj_func(center_lat, center_lon, nlat, nlon, map_center_x, map_center_y, scale)
                if nx and ny and (nx ~= item.px or ny ~= item.py) then
                    item.north_deg = math.deg(math.atan2(ny - item.py, nx - item.px))
                end
            end
        end
    end
end

-- Compass numbers inside the VOR/RSBN azimuth rings (map_symbols draw_label).
local function drawAzimuthRingLabel(x, y, text, color)
    drawMapText(font, x, y - NAVAID_ROSE_LABEL_SIZE * 0.5, text, NAVAID_ROSE_LABEL_SIZE, false, false,
        TEXT_ALIGN_CENTER, color)
end

-- Reused per draw call; map_symbols reads it synchronously.
local navaid_symbol_opts = {
    north_deg = 90,
    has_dme = false,
    halo = MAP_HALO_COLOR,
    draw_label = drawAzimuthRingLabel,
    label_half = NAVAID_ROSE_LABEL_SIZE * 0.75, -- drawMapText scales size by 1.5
}

-- Draw the map symbol for a navaid type (also used by the legend in chrome_layout.lua).
-- item (optional) is the navaid cache item: its north_deg orients the azimuth rings and
-- its nav.hasDME picks the VOR/DME variant.
function drawNavaidSymbol(nav_type, px, py, radius, color, item)
    local opts = navaid_symbol_opts
    opts.north_deg = item and item.north_deg or 90
    opts.has_dme = item ~= nil and item.nav ~= nil and item.nav.hasDME == true
    if nav_type == NAV_VOR then
        map_symbols.drawVORSymbol(px, py, radius, color, opts)
    elseif nav_type == NAV_NDB then
        map_symbols.drawNDBSymbol(px, py, radius, color, opts)
    elseif nav_type == NAV_FIX then
        map_symbols.drawFIXSymbol(px, py, radius, color, opts)
    elseif nav_type == NAV_RSBN then
        map_symbols.drawRSBNSymbol(px, py, radius, color, opts)
    elseif nav_type == NAV_VLF_ALPHA or nav_type == NAV_VLF_OMEGA then
        map_symbols.drawVLFSymbol(px, py, radius, color, opts)
    elseif nav_type == NAV_AIRPORT then
        map_symbols.drawAirportSymbol(px, py, radius, color, opts)
    end
end

-- Draw a single cached navaid (symbol + label), pan applied, viewport-culled. Used by the
-- sliced navaids layer bake (registered at the end of this file). label_x/label_y is the
-- placed label baseline in cache space (label_declutter.lua); nil draws the symbol only.
function drawNavaidItem(layer, item, label_x, label_y, pan_offset_px_x, pan_offset_px_y, map_x, map_y, map_w, map_h)
    local margin = 50
    local px = item.px + pan_offset_px_x
    local py = item.py + pan_offset_px_y

    if px >= (map_x - margin) and px <= (map_x + map_w + margin) and
        py >= (map_y - margin) and py <= (map_y + map_h + margin) then
        drawNavaidSymbol(layer.type, px, py, layer.pointRadius * 2, layer.color, item)

        if label_x and item.label and item.label ~= "" then
            drawMapLabel(font, label_x + pan_offset_px_x, label_y + pan_offset_px_y, item.label, layer.labelSize,
                false, false, TEXT_ALIGN_LEFT, layer.labelColor)
        end
    end
end

-- The ordered { layer, item, label_x, label_y } list the per-layer bake slices across frames
-- with a simple cursor (see the navaids layer below). Built by the worker in
-- label_declutter.lua; empty until the first layout exists.
function buildNavaidRenderList()
    if not (navaid_screen_cache.valid and navaid_label_layout.valid) then
        return {}
    end
    return navaid_label_layout.list
end

-- Toggle a navaid layer by ID
function toggleNavaidLayer(layer_id)
    for _, layer in ipairs(navaid_layers) do
        if layer.id == layer_id then
            layer.enabled = not layer.enabled
            invalidateMapCaches({ "navaid_screen" })
            return layer.enabled
        end
    end
    return nil
end

-- Get a navaid layer by ID
function getNavaidLayer(layer_id)
    for _, layer in ipairs(navaid_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end

-- The render list entries whose symbol lands on the bake canvas (same 50 px margin as
-- drawNavaidItem). The layout spans the whole 2.5x query window, about half of it off
-- the canvas at the bake's pan; dropping those up front keeps the slices for real work.
local function cullNavaidRenderList(list, ctx)
    local margin = 50
    local x1 = ctx.x - margin - ctx.pan_offset_px_x
    local y1 = ctx.y - margin - ctx.pan_offset_px_y
    local x2 = ctx.x + ctx.w + margin - ctx.pan_offset_px_x
    local y2 = ctx.y + ctx.h + margin - ctx.pan_offset_px_y
    local out = {}
    for i = 1, #list do
        local e = list[i]
        local item = e.item
        if item.px >= x1 and item.px <= x2 and item.py >= y1 and item.py <= y2 then
            out[#out + 1] = e
        end
    end
    return out
end

-- Baked layer: navaid symbols + labels (transparent overlay), the heaviest layer. Sliced
-- across frames: each step draws items from the list snapshotted when the bake starts
-- until the frame's bake budget (layer_bake_deadline) is spent, and reports done once
-- the list is exhausted.
registerMapLayer({
    id = "navaids",
    z = 20,
    bake_priority = 4, -- streams in last
    begin_bake = function(L)
        L.bake_state = { flat = cullNavaidRenderList(buildNavaidRenderList(), L.bake_ctx), pos = 1 }
    end,
    draw = function(ctx, L)
        local cursor = L.bake_state or { flat = {}, pos = 1 }
        local flat = cursor.flat
        local pos = cursor.pos
        local n = #flat
        local check = LAYER_BAKE_CLOCK_CHECK_ITEMS
        local deadline = layer_bake_deadline
        local drawn = 0
        while pos <= n do
            local e = flat[pos]
            drawNavaidItem(e.layer, e.item, e.label_x, e.label_y, ctx.pan_offset_px_x, ctx.pan_offset_px_y,
                ctx.x, ctx.y, ctx.w, ctx.h)
            pos = pos + 1
            drawn = drawn + 1
            if drawn % check == 0 and os.clock() >= deadline then
                break
            end
        end
        cursor.pos = pos
        return pos > n
    end,
})
