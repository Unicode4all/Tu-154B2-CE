-- Offline checks for the baked layer registry: ordering, state creation, the shared
-- clip/mask/background wrapper and sliced bakes.
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_layers.lua"

local log = {}
local function record(what) log[#log + 1] = what end

sasl = {
    logWarning = function() record("warn") end,
    gl = { drawRectangle = function() record("background") end },
}
function beginMaskedMapDraw() record("mask_begin") end
function endMaskedMapDraw() record("mask_end") end
theme = { colors = { grid = { 1, 1, 1, 1 } } }
MAP_BACKGROUND_COLOR = { 0, 0, 0, 1 }

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/layers.lua")

-- Registered out of order (as subsystem include order dictates); lists end up sorted.
registerMapLayer({ id = "routes", z = 40, bake_priority = 1, draw = function() record("routes") end })
registerMapLayer({ id = "airways", z = 10, bake_priority = 3, draw = function() end })
registerMapLayer({ id = "base", z = 0, bake_priority = 0, opaque = true, draw = function() record("base") end })
registerMapLayer({
    id = "navaids", z = 20, bake_priority = 4,
    begin_bake = function(L) L.bake_state = { remaining = 3 } end,
    draw = function(_, L)
        L.bake_state.remaining = L.bake_state.remaining - 1
        return L.bake_state.remaining == 0
    end,
})

assert(table.concat(map_layer_order, ",") == "base,airways,navaids,routes")
assert(table.concat(map_layer_bake_priority, ",") == "base,routes,airways,navaids")
assert(getBackdropLayer() == map_layers.base)
for _, id in ipairs(map_layer_order) do
    local L = map_layers[id]
    assert(L.baked_range == false and L.bake_state == false and L.baked_source_gen == 0)
    assert(layer_source_gen[id] == 0 and layer_rebake_requested[id] == 0 and layer_rebake_served[id] == 0)
end

-- Duplicates and incomplete registrations are refused without touching the lists.
assert(registerMapLayer({ id = "base", draw = function() end }) == false)
assert(registerMapLayer({ id = "nodraw" }) == false)
assert(#map_layer_order == 4 and not map_layers.nodraw)

-- hold_bake: optional, consulted per call; layers without one are never held.
local held = true
registerMapLayer({ id = "held", z = 50, hold_bake = function() return held end, draw = function() end })
assert(isMapLayerBakeHeld("held") == true)
held = false
assert(isMapLayerBakeHeld("held") == false)
assert(isMapLayerBakeHeld("base") == false and isMapLayerBakeHeld("missing") == false)
for _, list in ipairs({ map_layer_order, map_layer_bake_priority }) do
    for i = #list, 1, -1 do
        if list[i] == "held" then table.remove(list, i) end
    end
end
map_layers.held, map_layer_defs.held = nil, nil

-- Opaque layer: background, then mask, body, mask end. Nil return = done in one step.
local ctx = { x = 0, y = 0, w = 10, h = 10 }
log = {}
map_layers.base.bake_ctx = ctx
assert(bakeMapLayerStep("base", map_layers.base) == true)
assert(table.concat(log, ",") == "background,mask_begin,base,mask_end")

-- Transparent layer: no background.
log = {}
map_layers.routes.bake_ctx = ctx
bakeMapLayerStep("routes", map_layers.routes)
assert(table.concat(log, ",") == "mask_begin,routes,mask_end")

-- Sliced layer: begin_bake sets up its state; done only once the body says so, with the
-- mask closed after every step.
local L = map_layers.navaids
L.bake_ctx = ctx
beginMapLayerBake("navaids", L)
log = {}
assert(bakeMapLayerStep("navaids", L) == false)
assert(bakeMapLayerStep("navaids", L) == false)
assert(bakeMapLayerStep("navaids", L) == true)
assert(table.concat(log, ",") == "mask_begin,mask_end,mask_begin,mask_end,mask_begin,mask_end")

-- A layer without begin_bake gets its scratch state cleared.
map_layers.airways.bake_state = { stale = true }
beginMapLayerBake("airways", map_layers.airways)
assert(map_layers.airways.bake_state == false)

print("test_layers: OK")
