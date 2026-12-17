-- Offline checks for the cache registry: flagging, vector prefixes, rebake requests
-- and their survival across an abandoned worker run.
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_invalidation.lua"

local dirty = {}
sasl = { logWarning = function() dirty[#dirty + 1] = "warn" end }
function markStaticMapDirty(reason) dirty[#dirty + 1] = reason or "nil" end

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/layers.lua")
for z, id in ipairs({ "base", "airways", "navaids", "hyperbolics", "routes" }) do
    registerMapLayer({ id = id, z = z, draw = function() end })
end

local function cache() return { valid = true } end
grid_cache, route_screen_cache, nvu_route_screen_cache, aircraft_cache = cache(), cache(), cache(), cache()
navaid_cache, navaid_screen_cache, airway_screen_cache = cache(), cache(), cache()
notam_screen_cache, airport_surface_screen_cache = cache(), cache()
vector_projection_cache = {
    countries_lod1 = cache(), countries_lod2 = cache(),
    countries_hi_lod1 = cache(), -- shares the "countries" prefix but is another layer
    airports_lod1 = cache(),
}
cached_view_state, cached_pan_offset_x, cached_pan_offset_y = {}, 5, 5

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/invalidation.lua")

-- A toggle flags its cache, requests the owning layer's rebake and marks dirty.
invalidateMapCaches({ "navaid_screen" })
assert(navaid_screen_cache.valid == false and navaid_cache.valid == true)
assert(dirty[#dirty] == "nil")
local pending = snapshotLayerRebakeRequests()
assert(pending.navaids and not pending.base)

-- Vector targets match the exact layer, not every layer sharing the prefix.
invalidateMapCaches({ "vector:countries" }, "general")
local v = vector_projection_cache
assert(v.countries_lod1.valid == false and v.countries_lod2.valid == false)
assert(v.countries_hi_lod1.valid == true and v.airports_lod1.valid == true)

-- Layer-only targets request a rebake without touching caches.
invalidateMapCaches({ "layer:routes" })
pending = snapshotLayerRebakeRequests()
assert(pending.base and pending.routes and pending.navaids)

-- An abandoned run never marks served, so requests persist; a completed run clears
-- only what it snapshotted.
local run1 = snapshotLayerRebakeRequests()
invalidateMapCaches({ "layer:routes" }) -- arrives while run1 is in flight
markLayerRebakesServed(run1)
pending = snapshotLayerRebakeRequests()
assert(pending.routes and not pending.base and not pending.navaids,
    "a request made after the snapshot must survive the run that took it")
markLayerRebakesServed(pending)
assert(next(snapshotLayerRebakeRequests()) == nil)

-- Worker-internal flagging: no dirty mark, no rebake request.
local before = #dirty
flagMapCachesStale(MAP_CACHE_GROUPS.reprojection)
assert(#dirty == before and next(snapshotLayerRebakeRequests()) == nil)
assert(v.airports_lod1.valid == false)
assert(airport_surface_screen_cache.valid == true,
    "reprojection leaves the airport surface to its own fingerprinted rebuild")
assert(grid_cache.valid == true, "reprojection leaves grid to the request's needs_grid")

-- Hard flush resets the view diff and flags every projection cache.
invalidateAllCaches()
assert(cached_view_state == false and cached_pan_offset_x == 0)
for _, c in ipairs({ grid_cache, route_screen_cache, nvu_route_screen_cache, aircraft_cache, notam_screen_cache }) do
    assert(c.valid == false)
end

-- Builders may replace a cache table; the registry follows the current one.
grid_cache = cache()
flagMapCachesStale({ "grid" })
assert(grid_cache.valid == false)

-- Unknown targets are reported, not fatal.
before = #dirty
invalidateMapCaches({ "no_such_cache" })
assert(dirty[before + 1] == "warn")

print("test_invalidation: OK")
