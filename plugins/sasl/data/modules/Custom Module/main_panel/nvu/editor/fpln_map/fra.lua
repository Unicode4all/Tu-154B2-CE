--------------------------------------------------------------------------------
-- Flight Planner Map - Free Route Airspace (FRA) areas
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- FRA areas are where upper ATS routes were withdrawn, so the airway layers alone show
-- them as empty map. The polygons come from airspace.txt via gis/fra_airspace.lua (no
-- FRA points: X-Plane's fix data carries no FRA flag).
--
-- buildFraScreenCacheProgressive : worker stage. Loads the areas on first use, densifies
--   long edges, projects them into runs (broken where the projection returns nil) and
--   places one label per area at its screen centroid.
-- renderFraScreenCache : dashed outlines + name/limits labels. Pan applied at draw time.
-- toggle/getFraLayer : layer state (toggles go through invalidateMapCaches).
--------------------------------------------------------------------------------

local FT_PER_M = 3.28084

function toggleFraLayer(layer_id)
    for _, layer in ipairs(fra_layers) do
        if layer.id == layer_id then
            layer.enabled = not layer.enabled
            invalidateMapCaches({ "fra_screen" })
            return layer.enabled
        end
    end
    return nil
end

function getFraLayer(layer_id)
    for _, layer in ipairs(fra_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end

-- Metres first, feet in parentheses; GND/UNL as published.
local function fmtFraLimit(lim)
    if lim.ref == "GND" then return "GND" end
    if lim.ref == "UNL" then return "UNL" end
    if not lim.ft then return lim.text end
    local m = math.floor(lim.ft / FT_PER_M / 10 + 0.5) * 10
    return string.format("%d %s (%d ft)", m, t("map.unit.m"), lim.ft)
end

local function fraLayerInRange(layer, range_km)
    if not layer.enabled then return false end
    if layer.minRangeKm and range_km < layer.minRangeKm then return false end
    if layer.maxRangeKm and range_km > layer.maxRangeKm then return false end
    return true
end

-- Project one area ring into polyline runs { {x1,y1,x2,y2,...}, ... } plus the
-- area-weighted centroid of the projected ring (nil when too little of it projects).
local function projectFraArea(area, proj_func, center_lat, center_lon, map_center_x, map_center_y, scale)
    local runs, run = {}, nil
    local ring = {}
    local first_ok = false
    local pts = area.points
    local n = #pts
    for i = 1, n do
        local a, b = pts[i], pts[(i % n) + 1]
        local steps = math.max(1, math.ceil(math.max(math.abs(b[1] - a[1]), math.abs(b[2] - a[2])) /
            FRA_EDGE_STEP_DEG))
        for s = 0, steps - 1 do
            local f = s / steps
            local px, py = proj_func(center_lat, center_lon, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f,
                map_center_x, map_center_y, scale)
            if px and py then
                if not run then
                    run = {}
                    runs[#runs + 1] = run
                end
                run[#run + 1] = px
                run[#run + 1] = py
                ring[#ring + 1] = { px, py }
                if i == 1 and s == 0 then first_ok = true end
            else
                run = nil
            end
        end
    end
    -- Close the ring: the closing edge exists only if both its ends projected.
    if run and first_ok then
        run[#run + 1] = runs[1][1]
        run[#run + 1] = runs[1][2]
    end

    local cx, cy
    if #ring >= 3 then
        local a2, sx, sy = 0, 0, 0
        for i = 1, #ring do
            local p, q = ring[i], ring[(i % #ring) + 1]
            local cross = p[1] * q[2] - q[1] * p[2]
            a2 = a2 + cross
            sx = sx + (p[1] + q[1]) * cross
            sy = sy + (p[2] + q[2]) * cross
        end
        if math.abs(a2) > 1e-6 then
            cx, cy = sx / (3 * a2), sy / (3 * a2)
        end
        return runs, cx, cy, math.abs(a2) * 0.5
    end
    return runs, cx, cy, 0
end

-- Greedy label placement, largest areas first: a label whose two-line box overlaps an
-- already placed one is dropped (label_x = false). Width is the airway labels' estimate.
local function declutterFraLabels(areas, size)
    local order = {}
    for i, a in ipairs(areas) do
        if a.label_x then order[#order + 1] = i end
    end
    table.sort(order, function(i, j) return areas[i].screen_area > areas[j].screen_area end)
    local placed = {}
    local h = size * 1.5 * 2 + 4
    for _, i in ipairs(order) do
        local a = areas[i]
        local w = math.max(#a.name, #a.limits) * size * 0.75 * 0.6 + 8
        local x0, y0 = a.label_x - w * 0.5, a.label_y - size * 1.6 - 2
        local hit = false
        for _, r in ipairs(placed) do
            if x0 < r[1] + r[3] and r[1] < x0 + w and y0 < r[2] + r[4] and r[2] < y0 + h then
                hit = true
                break
            end
        end
        if hit then
            a.label_x = false
        else
            placed[#placed + 1] = { x0, y0, w, h }
        end
    end
end

function buildFraScreenCacheProgressive(center_lat, center_lon, map_center_x, map_center_y, scale, range_km, proj_type)
    fra_screen_cache.layers = {}
    fra_screen_cache.valid = true

    local any_in_range = false
    for _, layer in ipairs(fra_layers) do
        if fraLayerInRange(layer, range_km) then
            any_in_range = true
            break
        end
    end
    if not any_in_range or not gis.fra_airspace then
        return
    end
    if not gis.fra_airspace.isLoaded() then
        gis.fra_airspace.load()
        coroutine.yield()
    end

    -- Own viewport: currentViewport stops following the view above MAX_RANGE_KM (no
    -- navaid query there), and FRA stays visible further out than navaids.
    local viewport = map_funcs.computeViewport(center_lat, center_lon, range_km, 2.5)
    local areas = gis.fra_airspace.queryViewport(viewport.min_lat, viewport.max_lat, viewport.min_lon,
        viewport.max_lon)
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap

    for _, layer in ipairs(fra_layers) do
        if fraLayerInRange(layer, range_km) then
            local out = { areas = {} }
            for i, area in ipairs(areas) do
                local runs, cx, cy, screen_area = projectFraArea(area, proj_func, center_lat, center_lon,
                    map_center_x, map_center_y, scale)
                if #runs > 0 then
                    out.areas[#out.areas + 1] = {
                        runs = runs,
                        label_x = cx or false,
                        label_y = cy or 0,
                        screen_area = screen_area,
                        name = area.label,
                        limits = fmtFraLimit(area.lower) .. " – " .. fmtFraLimit(area.upper),
                    }
                end
                if i % FRA_BUILD_SLICE_AREAS == 0 then
                    coroutine.yield()
                end
            end
            declutterFraLabels(out.areas, layer.labelSize or 8)
            fra_screen_cache.layers[layer.id] = out
        end
    end
end

-- Dashed polyline in screen space; the dash phase carries across vertices.
local function drawDashedRun(run, ox, oy, dash, gap, color)
    local period = dash + gap
    local phase = 0
    for i = 1, #run - 3, 2 do
        local x1, y1 = run[i] + ox, run[i + 1] + oy
        local x2, y2 = run[i + 2] + ox, run[i + 3] + oy
        local dx, dy = x2 - x1, y2 - y1
        local len = math.sqrt(dx * dx + dy * dy)
        if len > 0 then
            local ux, uy = dx / len, dy / len
            local d = 0
            while d < len do
                local in_dash = phase < dash
                local step = math.min(len - d, in_dash and (dash - phase) or (period - phase))
                if in_dash then
                    sasl.gl.drawLine(x1 + ux * d, y1 + uy * d, x1 + ux * (d + step), y1 + uy * (d + step), color)
                end
                d = d + step
                phase = (phase + step) % period
            end
        end
    end
end

function renderFraScreenCache(pan_offset_px_x, pan_offset_px_y, map_x, map_y, map_w, map_h)
    if not fra_screen_cache.valid then
        return
    end
    for _, layer in ipairs(fra_layers) do
        local layer_cache = layer.enabled and fra_screen_cache.layers[layer.id]
        if layer_cache then
            for _, area in ipairs(layer_cache.areas) do
                for _, run in ipairs(area.runs) do
                    drawDashedRun(run, pan_offset_px_x, pan_offset_px_y, FRA_DASH_PX, FRA_GAP_PX, layer.color)
                end
            end
            local size = layer.labelSize or 8
            local margin = 20
            for _, area in ipairs(layer_cache.areas) do
                if area.label_x then
                    local lx = area.label_x + pan_offset_px_x
                    local ly = area.label_y + pan_offset_px_y
                    if lx >= map_x - margin and lx <= map_x + map_w + margin and
                        ly >= map_y - margin and ly <= map_y + map_h + margin then
                        drawMapLabel(font, lx, ly, area.name, size, true, false, TEXT_ALIGN_CENTER,
                            layer.labelColor or layer.color)
                        drawMapLabel(font, lx, ly - size * 1.6, area.limits, size - 1, false, false,
                            TEXT_ALIGN_CENTER, layer.labelColor or layer.color)
                    end
                end
            end
        end
    end
end

-- Baked layer: FRA outlines and labels, under the airways.
registerMapLayer({
    id = "fra",
    z = 5,
    bake_priority = 3,
    draw = function(ctx)
        renderFraScreenCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y, ctx.x, ctx.y, ctx.w, ctx.h)
    end,
})
