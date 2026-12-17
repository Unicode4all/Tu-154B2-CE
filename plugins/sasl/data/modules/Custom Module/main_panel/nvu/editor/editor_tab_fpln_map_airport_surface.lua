local M = {}

local function round_to_step(value, step)
    value = tonumber(value) or 0
    step = tonumber(step) or 0
    if step <= 0 then
        return value
    end
    return math.floor((value / step) + 0.5) * step
end

local function clone_visible_order(visible_order)
    local copy = {}
    for index, icao in ipairs(visible_order or {}) do
        copy[index] = icao
    end
    return copy
end

local function clone_visible_airports(visible_airports, visible_order)
    local copy = {}
    for _, icao in ipairs(visible_order or {}) do
        copy[icao] = visible_airports and visible_airports[icao] or nil
    end
    return copy
end

function M.build_query_key(center_lat, center_lon, range_km, projection_key, layer_enabled, center_step_deg, range_step_km,
                           limit)
    local quantized_lat = round_to_step(center_lat, center_step_deg)
    local quantized_lon = round_to_step(center_lon, center_step_deg)
    local quantized_range = round_to_step(range_km, range_step_km)

    return string.format("%s:%s:%.5f:%.5f:%.2f:%s",
        layer_enabled == true and "1" or "0",
        tostring(projection_key or ""),
        quantized_lat,
        quantized_lon,
        quantized_range,
        tostring(limit or ""))
end

function M.create_query_state()
    return {
        generation = 0,
        active_generation = 0,
        active_key = nil,
        query_key = nil,
        view_signature = nil,
        visible_airports = {},
        visible_order = {},
        geo_bounds = nil,
        worker = nil,
        context = nil,
        progressed = false,
        pending = false,
        published_generation = 0,
    }
end

function M.begin_query(state, key, context)
    state.generation = tonumber(state.generation) or 0
    state.generation = state.generation + 1
    state.active_generation = state.generation
    state.active_key = key
    state.context = context
    state.worker = nil
    state.progressed = false
    state.pending = true
    return state.active_generation
end

function M.is_generation_current(state, generation)
    return state and tonumber(state.active_generation) == tonumber(generation)
end

function M.publish_query_result(state, generation, visible_airports, visible_order, view_signature, geo_bounds)
    if not M.is_generation_current(state, generation) then
        return false
    end

    state.visible_order = clone_visible_order(visible_order)
    state.visible_airports = clone_visible_airports(visible_airports, state.visible_order)
    state.view_signature = view_signature
    state.geo_bounds = geo_bounds
    state.query_key = state.active_key
    state.published_generation = generation
    state.pending = false
    return true
end

function M.clear_query_state(state)
    state.active_key = nil
    state.query_key = nil
    state.view_signature = nil
    state.visible_airports = {}
    state.visible_order = {}
    state.geo_bounds = nil
    state.worker = nil
    state.context = nil
    state.progressed = false
    state.pending = false
end

return M
