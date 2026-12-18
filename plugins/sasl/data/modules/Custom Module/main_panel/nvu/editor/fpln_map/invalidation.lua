--------------------------------------------------------------------------------
-- Flight Planner Map - cache registry and invalidation
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- One place that knows every screen cache and which baked layer (map_layers) draws
-- it. Everything that makes cached map content stale goes through here:
--
--   invalidateMapCaches(targets, reason) : external change (layer toggle, data loaded,
--     content cleared). Flags the caches stale, asks the owning layers to rebake once
--     the worker has run, and marks the map dirty. Use this from toggles and loaders.
--   flagMapCachesStale(targets) : worker/bake-internal. Flags only -- no dirty mark
--     (which would restart the running worker) and no rebake request.
--   invalidateAllCaches() : hard flush after a view jump (see view.lua).
--
-- Targets: a cache name from map_cache_registry, "vector:<layer_id>" for one vector
-- layer's LOD caches, or "layer:<id>" to rebake a layer whose content has no cache of its
-- own (route/grid/reference-meridian toggles are read straight from settings at bake
-- time). MAP_CACHE_GROUPS holds the standard target lists.
--
-- Why rebake requests: the worker only bumps a layer's source generation when it
-- rebuilds that layer's caches. A toggle that turns content *off* rebuilds nothing, so
-- without a request the old bake would stay on screen until the next zoom/pan. Requests
-- are counters (layer_rebake_requested vs layer_rebake_served, created per layer by
-- registerMapLayer in layers.lua): a worker run snapshots
-- them, bumps the requested layers, and only a completed run marks them served, so an
-- abandoned run never loses one.
--
-- Not routed through here: view changes (view.lua setters; the view diff decides what
-- to rebuild) and version-tracked sources (visibleNavaids_version, route/NVU keys), which
-- only need markStaticMapDirty.
--------------------------------------------------------------------------------

-- Screen caches and the layer that draws each (false = drawn live, not baked; ids are
-- the ones registered with registerMapLayer). Accessors
-- resolve at call time because some builders replace the table (grid_cache = build...()).
map_cache_registry = {
    grid                   = { layer = "base",    get = function() return grid_cache end },
    route                  = { layer = "routes",  get = function() return route_screen_cache end },
    nvu_route              = { layer = "routes",  get = function() return nvu_route_screen_cache end },
    aircraft               = { layer = false,     get = function() return aircraft_cache end },
    navaid                 = { layer = "navaids", get = function() return navaid_cache end },
    navaid_screen          = { layer = "navaids", get = function() return navaid_screen_cache end },
    airway_screen          = { layer = "airways", get = function() return airway_screen_cache end },
    fra_screen             = { layer = "fra",     get = function() return fra_screen_cache end },
    notam_screen          = { layer = "base",    get = function() return notam_screen_cache end },
    airport_surface_screen = { layer = "base",    get = function() return airport_surface_screen_cache end },
    -- Keyed collection (<layer_id>_lod<n>); "vector" flags all of it, "vector:<id>" one layer.
    vector                 = { layer = "base",    entries = function() return vector_projection_cache end },
}

MAP_CACHE_GROUPS = {
    -- Everything projection-dependent (invalidateAllCaches).
    view = { "grid", "route", "nvu_route", "aircraft", "navaid", "navaid_screen", "airway_screen",
        "fra_screen", "notam_screen", "airport_surface_screen", "vector" },
    -- What the worker drops itself on a projection change; grid/route/NVU/NOTAM are
    -- rebuilt unconditionally by the request's needs_* flags. The airport surface is not
    -- here: its async rebuild refingerprints it, and the base bake skips or waits for a
    -- cache built for another view (isAirportSurfaceBehindView).
    reprojection = { "vector", "navaid", "navaid_screen", "airway_screen", "fra_screen" },
}

local function flagVectorCaches(layer_id)
    local prefix = layer_id and (layer_id .. "_lod") or nil
    for cache_key, cache in pairs(vector_projection_cache) do
        if cache and (not prefix or cache_key:sub(1, #prefix) == prefix) then
            cache.valid = false
        end
    end
end

-- Flag one target stale; returns the layer that must rebake (or false).
local function flagTarget(target)
    local kind, arg = target:match("^(%a+):(.+)$")
    if kind == "layer" then
        return map_layers[arg] and arg or false
    elseif kind == "vector" then
        flagVectorCaches(arg)
        return map_cache_registry.vector.layer
    end

    local entry = map_cache_registry[target]
    if not entry then
        sasl.logWarning("FPLN Map: unknown cache invalidation target '" .. tostring(target) .. "'")
        return false
    end
    if entry.entries then
        flagVectorCaches(nil)
    else
        local cache = entry.get()
        if cache then
            cache.valid = false
        end
    end
    return entry.layer
end

function flagMapCachesStale(targets)
    for _, target in ipairs(targets or {}) do
        flagTarget(target)
    end
end

function requestLayerRebake(id)
    if layer_rebake_requested[id] then
        layer_rebake_requested[id] = layer_rebake_requested[id] + 1
    end
end

function invalidateMapCaches(targets, reason)
    for _, target in ipairs(targets or {}) do
        local layer = flagTarget(target)
        if layer then
            requestLayerRebake(layer)
        end
    end
    markStaticMapDirty(reason)
end

-- Invalidate all projection caches (hard view change). The worker rebuilds and rebakes
-- every layer itself on the resulting projection change, so no rebake requests here.
function invalidateAllCaches()
    cached_view_state = false
    cached_pan_offset_x = 0
    cached_pan_offset_y = 0
    flagMapCachesStale(MAP_CACHE_GROUPS.view)
    markStaticMapDirty()
end

-- Worker side: which layers have outstanding rebake requests, as { [id] = requested }.
function snapshotLayerRebakeRequests()
    local pending = {}
    for id, requested in pairs(layer_rebake_requested) do
        if requested ~= layer_rebake_served[id] then
            pending[id] = requested
        end
    end
    return pending
end

-- Called once a worker run completed: its snapshot has been baked.
function markLayerRebakesServed(snapshot)
    for id, requested in pairs(snapshot or {}) do
        layer_rebake_served[id] = requested
    end
end
