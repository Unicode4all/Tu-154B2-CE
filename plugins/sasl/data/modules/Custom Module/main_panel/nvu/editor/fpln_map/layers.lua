--------------------------------------------------------------------------------
-- Flight Planner Map - baked layer registry
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The static map is composited from independently baked layer render targets. Each
-- subsystem registers the layer it draws, next to its draw code:
--
--   registerMapLayer{
--       id = "airways",
--       z = 10,               -- composite order, bottom to top
--       bake_priority = 3,    -- pump order: lower bakes first when several are queued
--       opaque = false,       -- true only for the backdrop (fills the background)
--       begin_bake = fn(L),   -- optional: set up L.bake_state for a sliced bake
--       hold_bake = fn(),     -- optional: true = a source the layer draws outside the
--                             -- worker is still catching up; keep the old bake (scaled)
--                             -- instead of baking without it
--       draw = fn(ctx, L),    -- draw into the bound RT; return false to be called again
--   }                         -- next frame (sliced bake: stop at layer_bake_deadline),
--                             -- anything else = done
--
-- The registry owns the runtime state (map_layers[id]: double-buffered RTs plus the bake
-- snapshot), the source generations the worker bumps, and the rebake counters used by
-- invalidation.lua. render.lua only iterates map_layer_order / map_layer_bake_priority.
-- bakeMapLayerStep wraps every draw in the same clip + projection mask (and background
-- for opaque layers), so a body draws content only. The mask is opened and closed per
-- call because it cannot span the RT unbind between frames of a sliced bake.
--
-- Registration runs at include time; the include order of the subsystem files does not
-- matter (lists are sorted on every registration). Tables are mutated in place, never
-- reassigned (Rule 2).
--------------------------------------------------------------------------------

map_layer_defs          = {} -- [id] = registration
map_layers              = {} -- [id] = runtime state
map_layer_order         = {} -- ids, composite order (bottom to top)
map_layer_bake_priority = {} -- ids, bake pump order

-- Bumped by the worker when a layer's source cache(s) finish building; scheduleLayerBakes
-- rebakes a layer when its value differs from the layer's baked_source_gen. Starts at 0 ==
-- baked_source_gen (no bake until the first worker run completes a stage).
layer_source_gen        = {}
-- The view (range_km + projection key) the layer's source caches were built for, recorded
-- with each generation bump; false until the first bump. scheduleLayerBakes only bakes a
-- layer whose source view matches the current view, so a zoom never bakes old-scale
-- caches at the new scale (the composite would then place the layer wrongly).
layer_source_view       = {}
-- os.clock() deadline of the current frame's bake budget (set by pumpLayerBake); a
-- sliced draw stops at it and returns false.
layer_bake_deadline     = 0
-- Rebake requests (see invalidation.lua): requested vs served counters per layer.
layer_rebake_requested  = {}
layer_rebake_served     = {}

local function sortLayerIds(list, key)
    table.sort(list, function(a, b)
        local da, db = map_layer_defs[a], map_layer_defs[b]
        if da[key] ~= db[key] then
            return da[key] < db[key]
        end
        return a < b
    end)
end

function registerMapLayer(def)
    local id = def.id
    if type(id) ~= "string" or type(def.draw) ~= "function" then
        sasl.logWarning("FPLN Map: map layer registration needs an id and a draw function")
        return false
    end
    if map_layer_defs[id] then
        sasl.logWarning("FPLN Map: map layer '" .. id .. "' registered twice; keeping the first")
        return false
    end

    map_layer_defs[id] = {
        id = id,
        z = def.z or 0,
        bake_priority = def.bake_priority or def.z or 0,
        opaque = def.opaque == true,
        begin_bake = def.begin_bake or false,
        hold_bake = def.hold_bake or false,
        draw = def.draw,
    }
    -- Rule 2: handle/build_handle are nil-able table FIELDS (fine); false sentinels for the
    -- snapshot fields so reads never see a missing key.
    map_layers[id] = {
        handle = nil,
        build_handle = nil,
        baked_range = false,
        baked_projkey = false,
        baked_pan_x = false,
        baked_pan_y = false,
        baked_source_gen = 0,
        bake_active = false,
        bake_step = 0,
        bake_ctx = false,
        bake_pan_x = 0,
        bake_pan_y = 0,
        bake_range = 0,
        bake_projkey = false,
        bake_source_gen = 0,
        bake_state = false, -- layer-owned scratch for a sliced bake (begin_bake/draw)
    }
    layer_source_gen[id] = 0
    layer_source_view[id] = false
    layer_rebake_requested[id] = 0
    layer_rebake_served[id] = 0

    map_layer_order[#map_layer_order + 1] = id
    map_layer_bake_priority[#map_layer_bake_priority + 1] = id
    sortLayerIds(map_layer_order, "z")
    sortLayerIds(map_layer_bake_priority, "bake_priority")
    return true
end

-- The bottom (opaque) layer: the backdrop the whole view is anchored to. Its bake decides
-- when the RTs exist and when a pan nears the edge of the over-rendered margin.
function getBackdropLayer()
    local id = map_layer_order[1]
    return id and map_layers[id] or false
end

-- True while the layer asks scheduleLayerBakes to wait (see hold_bake above).
function isMapLayerBakeHeld(id)
    local def = map_layer_defs[id]
    return def and def.hold_bake and def.hold_bake() == true or false
end

-- Prepare a layer's per-bake state when its bake starts (called by beginLayerBake).
function beginMapLayerBake(id, L)
    L.bake_state = false
    local def = map_layer_defs[id]
    if def and def.begin_bake then
        def.begin_bake(L)
    end
end

-- Run one step of a layer's bake into the currently bound RT. Returns true when done.
function bakeMapLayerStep(id, L)
    local def = map_layer_defs[id]
    if not def then
        return true
    end
    local ctx = L.bake_ctx
    if def.opaque then
        sasl.gl.drawRectangle(ctx.x, ctx.y, ctx.w, ctx.h, MAP_BACKGROUND_COLOR)
    end
    beginMaskedMapDraw(ctx, theme.colors.grid)
    local done = def.draw(ctx, L)
    endMaskedMapDraw()
    return done ~= false
end
