--------------------------------------------------------------------------------
-- Flight Planner Map - airport surface projection, cache and rendering
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Renders nearby airports from apt.dat geometry supplied by the
-- airport_geometry module: pavements (110/111-116), runways (100), the ATC taxi-route
-- graph (1201/1202/1204) and parking stands (1300/1301). Only active at close zoom.
-- See ../FPLN_MAP_README.md for the airport-renderer design in full.
--
-- Two async workers spread work across frames (both drive coroutines a slice/frame):
--   query  (scheduleAirportSurfaceQuery / airportSurfaceQueryWorker / resume...) picks the
--          visible airports in distance order.
--   rebuild(ensureAirportSurfaceRebuildScheduled / airportSurfaceRebuildWorker / resume...)
--          projects that geometry to the screen cache (airportSurfaceBuildCacheEntry*).
-- renderAirportSurfaceScreenCache : draw from the cache with a pan offset.
-- updateAirportSurfaceAsyncState : per-frame driver called from the orchestrator update().
-- collectAirportSurfaceTargets : hit-test for the info tool. toggle/invalidate: state.
--------------------------------------------------------------------------------


-- Append every surface element under (mx, my) to `out` as info candidates (copies, so
-- the cache entries stay untouched). Runways sort ahead of stands ahead of taxi edges.
function collectAirportSurfaceTargets(mx, my, out)
    if isProjectedCacheInteractionSuppressed() or not airport_surface_screen_cache.valid then
        return out
    end

    local _, _, scale = getProjectionParams()
    local offset_x, offset_y = getStaticCacheScreenOffsets(scale)

    for _, icao in ipairs(airport_surface_screen_cache.visible_order or {}) do
        local cache = airport_surface_screen_cache.airports[icao]
        for _, target in ipairs(cache and cache.hit_targets or {}) do
            local distance = nil
            if target.kind == "airport_surface_runway" and target.outline then
                if airportSurfacePointInPolygon(mx, my, target.outline, offset_x, offset_y) then
                    distance = 0
                else
                    local min_edge = AIRPORT_SURFACE_RUNWAY_HIT_PX + 1
                    for i = 1, #target.outline - 2, 2 do
                        local d = pointToSegmentDistance(mx, my,
                            target.outline[i] + offset_x,
                            target.outline[i + 1] + offset_y,
                            target.outline[i + 2] + offset_x,
                            target.outline[i + 3] + offset_y)
                        if d < min_edge then
                            min_edge = d
                        end
                    end
                    if min_edge <= AIRPORT_SURFACE_RUNWAY_HIT_PX then
                        distance = min_edge
                    end
                end
            elseif target.kind == "airport_surface_stand" and target.marker then
                local d = pointDistance(target.marker.x + offset_x, target.marker.y + offset_y, mx, my)
                if d <= AIRPORT_SURFACE_STAND_HIT_PX + (target.marker.size or 0) then
                    distance = d
                end
            elseif target.kind == "airport_surface_taxiway" and target.route and target.route.points then
                local p = target.route.points
                local d = pointToSegmentDistance(mx, my, p[1] + offset_x, p[2] + offset_y,
                    p[3] + offset_x, p[4] + offset_y)
                if d <= AIRPORT_SURFACE_TAXI_HIT_PX then
                    distance = d
                end
            end

            if distance ~= nil then
                local candidate = {}
                for k, v in pairs(target) do
                    candidate[k] = v
                end
                candidate.dist = distance
                candidate.sort_d = distance + ((target.priority or 3) - 1) * INFO_LINE_PENALTY_PX
                out[#out + 1] = candidate
            end
        end
    end

    return out
end

function getAirportSurfaceLayer(layer_id)
    for _, layer in ipairs(airport_surface_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end

function resetAirportSurfaceQueryWorker()
    airport_surface_query_state.active_key = nil
    airport_surface_query_state.worker = nil
    airport_surface_query_state.context = nil
    airport_surface_query_state.progressed = false
end

function resetAirportSurfaceRebuildWorker()
    airport_surface_rebuild_state.fingerprint = nil
    airport_surface_rebuild_state.source_generation = 0
    airport_surface_rebuild_state.request = nil
    airport_surface_rebuild_state.worker = nil
    airport_surface_rebuild_state.progressed = false
end

function clearAirportSurfaceSelection()
    airport_geometry.setSurfaceAirports({})
    airport_surface_async.clear_query_state(airport_surface_state)
    resetAirportSurfaceQueryWorker()
    resetAirportSurfaceRebuildWorker()
    clearInfoSelection("airport_surface_")
end

function toggleAirportSurfaceLayer(layer_id)
    local layer = getAirportSurfaceLayer(layer_id)
    if not layer then
        return nil
    end

    layer.enabled = not layer.enabled
    if layer.enabled then
        invalidateMapCaches({ "airport_surface_screen" })
    else
        clearAirportSurfaceSelection()
        dropAirportSurfaceScreenCache()
    end
    return layer.enabled
end

-- Drop the projected airport geometry and rebake the base layer without it.
function dropAirportSurfaceScreenCache(reason)
    -- Already empty (zoomed out past the surface range): the base layer draws no surface,
    -- so skip the invalidation. It would restart the running cache worker (every zoom
    -- step out here) and delay the navaids for nothing.
    local had_content = next(airport_surface_screen_cache.airports or {}) ~= nil
    airport_surface_screen_cache.airports = {}
    airport_surface_screen_cache.visible_order = {}
    airport_surface_screen_cache.fingerprint = nil
    if had_content then
        invalidateMapCaches({ "airport_surface_screen" }, reason)
    end
end

function logAirportSurfaceOnce(key, message)
    if airport_surface_log_state.key == key then
        return
    end
    airport_surface_log_state.key = key
    sasl.logInfo("FPLN AirportSurface: " .. message)
end

function buildAirportSurfaceQueryKey(view_center_lat, view_center_lon, range_km, proj_type, layer_enabled)
    return airport_surface_async.build_query_key(
        view_center_lat,
        view_center_lon,
        range_km,
        proj_type,
        layer_enabled,
        math.min(getMapCenterRefreshThresholdDeg(range_km), (range_km or 1) / 1110),
        getMapRangeRefreshThresholdKm(range_km),
        AIRPORT_SURFACE_MAX_VISIBLE)
end

function buildAirportSurfaceViewSignature(view_center_lat, view_center_lon, range_km, proj_type, visible_count)
    return string.format("%.5f:%.5f:%.2f:%s:%d",
        tonumber(view_center_lat) or 0,
        tonumber(view_center_lon) or 0,
        tonumber(range_km) or 0,
        tostring(proj_type or ""),
        tonumber(visible_count) or 0)
end

function buildAirportSurfaceQueryContext(view_center_lat, view_center_lon, range_km, ctx, reverse_proj, proj_type)
    local layer = getAirportSurfaceLayer("airport_surfaces")
    local layer_enabled = layer and layer.enabled == true
    local query_key = buildAirportSurfaceQueryKey(view_center_lat, view_center_lon, range_km, proj_type, layer_enabled)

    if not layer_enabled or not view_center_lat or not view_center_lon or range_km > AIRPORT_SURFACE_MAX_RANGE_KM then
        return {
            query_key = query_key,
            gated = true,
            layer_enabled = layer_enabled,
        }
    end

    -- ctx includes the off-screen render-target margins. Query only the
    -- visible portion, with a small buffer for panning near an edge.
    local _, _, w, h = getMapViewportRect()
    query_key = query_key .. ":" .. w .. ":" .. h .. ":" .. buildStaticMapProjectionKey()
    local x, y = ctx.map_center_x - w / 2, ctx.map_center_y - h / 2
    local expanded_bounds = {
        left = x - AIRPORT_SURFACE_VIEW_MARGIN_PX,
        right = x + w + AIRPORT_SURFACE_VIEW_MARGIN_PX,
        bottom = y - AIRPORT_SURFACE_VIEW_MARGIN_PX,
        top = y + h + AIRPORT_SURFACE_VIEW_MARGIN_PX,
    }
    local corners = {
        { x = x, y = y }, { x = x + w, y = y },
        { x = x + w, y = y + h }, { x = x, y = y + h },
    }

    local projected_corners = {}
    local all_corners_valid = true
    local farthest_corner_km = 0
    for _, corner in ipairs(corners) do
        local lat, lon = reverse_proj(ctx.center_lat, ctx.center_lon, corner.x, corner.y, ctx.eff_center_x,
            ctx.eff_center_y, ctx.scale)
        if lat and lon then
            projected_corners[#projected_corners + 1] = { lat = lat, lon = lon }
            farthest_corner_km = math.max(farthest_corner_km,
                geodesic.haversineDistance(view_center_lat, view_center_lon, lat, lon) or 0)
        else
            all_corners_valid = false
        end
    end

    local search_radius_km
    if all_corners_valid and #projected_corners == 4 then
        search_radius_km = math.min(AIRPORT_SURFACE_SEARCH_RADIUS_KM, farthest_corner_km + 10)
    else
        search_radius_km = math.min(AIRPORT_SURFACE_SEARCH_RADIUS_KM, math.max(10, (range_km or 0) * 1.6))
    end

    local geo_bounds = airportSurfaceBuildGeoBounds(projected_corners)
    return {
        query_key = query_key,
        gated = false,
        layer_enabled = true,
        view_center_lat = view_center_lat,
        view_center_lon = view_center_lon,
        range_km = range_km,
        proj_type = proj_type,
        proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap,
        ctx = ctx,
        expanded_bounds = expanded_bounds,
        geo_bounds = geo_bounds,
        search_radius_km = search_radius_km,
    }
end

-- Hard surfaces (asphalt, concrete) share one tone: the map is for navigating the
-- airport, not surveying it. Grass/dirt/gravel stay faint so aprons read as aprons.
function getAirportSurfaceColors(surface_type, is_runway)
    if is_runway then
        return AIRPORT_RUNWAY_FILL, AIRPORT_RUNWAY_OUTLINE
    end
    if surface_type == 3 or surface_type == 4 or surface_type == 5 then
        return AIRPORT_SOFT_SURFACE_FILL, AIRPORT_SOFT_SURFACE_OUTLINE
    end
    return AIRPORT_PAVEMENT_FILL, AIRPORT_PAVEMENT_OUTLINE
end

function airportSurfaceLightenColor(color, amount)
    return lightenColor(color, amount or 0)
end

function airportSurfaceDirectionText(direction)
    local value = string.lower(tostring(direction or ""))
    if value == "" or value == "twoway" or value == "two_way" or value == "both" or value == "bidirectional" then
        return "Bidirectional"
    end
    if value == "oneway" or value == "one_way" or value == "forward" then
        return "One-way"
    end
    if value == "reverse" or value == "backward" then
        return "One-way reverse"
    end
    return tostring(direction)
end

function airportSurfaceIsDirected(direction)
    local value = string.lower(tostring(direction or ""))
    return value ~= "" and value ~= "twoway" and value ~= "two_way" and value ~= "both" and value ~= "bidirectional"
end

function airportSurfaceLightingText(code)
    code = tonumber(code) or 0
    if code <= 0 then
        return "Unlit"
    end
    if code == 1 then
        return "Edge lit"
    end
    if code == 2 then
        return "Approach lit"
    end
    return string.format("Lit (%d)", code)
end

function airportSurfaceTypeText(surface_type)
    local names = {
        [1] = "Asphalt",
        [2] = "Concrete",
        [3] = "Grass",
        [4] = "Dirt",
        [5] = "Gravel",
        [12] = "Dry lakebed",
        [13] = "Water",
    }
    return names[tonumber(surface_type) or -1] or string.format("Surface %s", tostring(surface_type or "?"))
end

function airportSurfaceStandShape(stand)
    local parking_type = string.lower(tostring(stand and stand.parkingType or ""))
    local classes = string.lower(tostring(stand and stand.aircraftClasses or ""))
    local size_code = string.lower(tostring(stand and stand.sizeCode or ""))
    local op_type = string.lower(tostring(stand and stand.operationType or ""))
    local combined = table.concat({ parking_type, classes, size_code, op_type }, " ")

    if string.find(combined, "cargo", 1, true) or string.find(combined, "heavy", 1, true) or
        size_code == "f" or size_code == "e" then
        return "diamond"
    end
    if string.find(combined, "gate", 1, true) or string.find(combined, "jetway", 1, true) or
        string.find(combined, "terminal", 1, true) then
        return "square"
    end
    return "circle"
end

function airportSurfaceStandSize(stand)
    local size_code = string.upper(tostring(stand and stand.sizeCode or ""))
    local sizes = {
        A = 3,
        B = 3.5,
        C = 4,
        D = 4.5,
        E = 5,
        F = 5.5,
    }
    return sizes[size_code] or 4
end

function airportSurfaceMergeAirportIdentity(airport, candidate)
    if not airport and not candidate then
        return nil
    end

    local merged = airport or candidate
    if candidate then
        merged.lat = merged.lat or candidate.lat
        merged.lon = merged.lon or candidate.lon
        merged.name = (merged.name and merged.name ~= "") and merged.name or candidate.name
        merged.distance_km = candidate.distance_km
    end
    merged.name = (merged.name and merged.name ~= "") and merged.name or tostring(merged.icao or "")
    return merged
end

function airportSurfaceBuildGeoBounds(corners)
    if not corners or #corners == 0 then
        return nil
    end

    local min_lat, max_lat = nil, nil
    local min_lon, max_lon = nil, nil
    for _, corner in ipairs(corners) do
        if corner and corner.lat and corner.lon then
            min_lat = min_lat and math.min(min_lat, corner.lat) or corner.lat
            max_lat = max_lat and math.max(max_lat, corner.lat) or corner.lat
            min_lon = min_lon and math.min(min_lon, corner.lon) or corner.lon
            max_lon = max_lon and math.max(max_lon, corner.lon) or corner.lon
        end
    end

    if not min_lat or not min_lon or (max_lon - min_lon) > 180 then
        return nil
    end

    return {
        min_lat = min_lat,
        max_lat = max_lat,
        min_lon = min_lon,
        max_lon = max_lon,
    }
end

function airportSurfaceBBoxIntersectsGeoBounds(bbox, geo_bounds)
    if not bbox or not geo_bounds then
        return false
    end

    return not (
        (bbox.max_lat or -90) < geo_bounds.min_lat or
        (bbox.min_lat or 90) > geo_bounds.max_lat or
        (bbox.max_lon or -180) < geo_bounds.min_lon or
        (bbox.min_lon or 180) > geo_bounds.max_lon
    )
end

function airportSurfacePointInExpandedRect(px, py, bounds)
    return px and py and bounds and
        px >= bounds.left and px <= bounds.right and
        py >= bounds.bottom and py <= bounds.top
end

function airportSurfaceAirportInViewport(airport, center_lat, center_lon, map_center_x, map_center_y, scale,
                                         proj_func, bounds, geo_bounds)
    if not airport then
        return false
    end

    if airportSurfaceBBoxIntersectsGeoBounds(airport.bbox, geo_bounds) then
        return true
    end

    if airport.lat and airport.lon then
        local px, py = proj_func(center_lat, center_lon, airport.lat, airport.lon, map_center_x, map_center_y, scale)
        if airportSurfacePointInExpandedRect(px, py, bounds) then
            return true
        end
    end

    return false
end

-- The projection key covers rotations / grid convergence, which reproject the surface
-- without changing center or scale.
function buildAirportSurfaceFingerprint(center_lat, center_lon, scale, proj_type)
    return string.format("%s:%.6f:%.6f:%.6f:%s", tostring(proj_type), center_lat or 0, center_lon or 0, scale or 0,
        buildStaticMapProjectionKey())
end

function airportSurfaceQueryWorker(context, generation)
    local candidates, reason = airport_geometry.getAirportCandidates(context.view_center_lat, context.view_center_lon,
        context.search_radius_km)

    if not airport_surface_async.is_generation_current(airport_surface_state, generation) then
        return false, "superseded"
    end

    if reason == "pending" then
        logAirportSurfaceOnce("pending", "airport candidate lookup pending, keeping map responsive until data is ready")
        return false, "pending"
    elseif reason == "error" then
        logAirportSurfaceOnce("bridge_error", "airport geometry bridge unavailable, airport surfaces disabled")
        return true, {
            visible_airports = {},
            visible_order = {},
            view_signature = buildAirportSurfaceViewSignature(context.view_center_lat, context.view_center_lon,
                context.range_km, context.proj_type, 0),
            geo_bounds = nil,
        }
    elseif not candidates or #candidates == 0 then
        return true, {
            visible_airports = {},
            visible_order = {},
            view_signature = buildAirportSurfaceViewSignature(context.view_center_lat, context.view_center_lon,
                context.range_km, context.proj_type, 0),
            geo_bounds = context.geo_bounds,
        }
    end

    local visible_airports = {}
    local visible_order = {}
    for index, candidate in ipairs(candidates) do
        local airport, status = airport_geometry.getAirportGeometry(candidate.icao)
        local selected = airportSurfaceMergeAirportIdentity(status == "ok" and airport or nil, candidate)
        if status ~= "error" and status ~= "not_found" and not visible_airports[selected.icao] and
            airportSurfaceAirportInViewport(selected, context.ctx.center_lat, context.ctx.center_lon,
                context.ctx.eff_center_x, context.ctx.eff_center_y, context.ctx.scale, context.proj_func,
                context.expanded_bounds, context.geo_bounds) then
            visible_airports[selected.icao] = selected
            visible_order[#visible_order + 1] = selected.icao
            if #visible_order >= AIRPORT_SURFACE_MAX_VISIBLE then break end
        end

        if (index % AIRPORT_SURFACE_QUERY_BATCH_SIZE) == 0 then
            coroutine.yield()
            if not airport_surface_async.is_generation_current(airport_surface_state, generation) then
                return false, "superseded"
            end
        end
    end

    return true, {
        visible_airports = visible_airports,
        visible_order = visible_order,
        view_signature = buildAirportSurfaceViewSignature(context.view_center_lat, context.view_center_lon,
            context.range_km, context.proj_type, #visible_order),
        geo_bounds = context.geo_bounds,
    }
end

function resolveAirportSurfaceSelection(view_center_lat, view_center_lon, range_km)
    local visible_order = airport_surface_state.visible_order or {}
    local visible_airports = airport_surface_state.visible_airports or {}
    if visible_order[1] then
        return visible_airports[visible_order[1]]
    else
        clearAirportSurfaceSelection()
        return nil
    end
end

function scheduleAirportSurfaceQuery(context)
    if not context then
        return
    end

    if context.gated then
        if airport_surface_state.pending or #(airport_surface_state.visible_order or {}) > 0 or
            #(airport_surface_screen_cache.visible_order or {}) > 0 then
            clearAirportSurfaceSelection()
            dropAirportSurfaceScreenCache("airport_surface_gated")
        else
            resetAirportSurfaceQueryWorker()
            resetAirportSurfaceRebuildWorker()
        end
        return
    end

    if airport_surface_query_state.active_key == context.query_key and
        isActiveCoroutineThread(airport_surface_query_state.worker) then
        airport_surface_query_state.context = context
        return
    end

    if airport_surface_state.query_key == context.query_key and not airport_surface_state.pending then
        return
    end

    local generation = airport_surface_async.begin_query(airport_surface_state, context.query_key, context)
    airport_surface_query_state.generation = generation
    airport_surface_query_state.active_generation = generation
    airport_surface_query_state.active_key = context.query_key
    airport_surface_query_state.context = context
    airport_surface_query_state.progressed = false
    airport_surface_query_state.worker = coroutine.create(function()
        return airportSurfaceQueryWorker(context, generation)
    end)
end

function resumeAirportSurfaceQueryWorker()
    local start_time = os.clock()
    while airport_surface_query_state.worker and (os.clock() - start_time) < AIRPORT_SURFACE_QUERY_BUDGET_SEC do
        local worker = airport_surface_query_state.worker
        local ok, should_publish, payload = coroutine.resume(worker)
        if not ok then
            logError("Airport surface query worker failed: " .. tostring(should_publish))
            resetAirportSurfaceQueryWorker()
            return false
        end

        airport_surface_query_state.progressed = true
        if coroutine.status(worker) == "dead" then
            airport_surface_query_state.worker = nil
            airport_surface_query_state.progressed = false

            if should_publish == true and type(payload) == "table" then
                if airport_surface_async.publish_query_result(airport_surface_state,
                        airport_surface_query_state.active_generation,
                        payload.visible_airports,
                        payload.visible_order,
                        payload.view_signature,
                        payload.geo_bounds) then
                    airport_geometry.setSurfaceAirports(payload.visible_order)
                    resetAirportSurfaceRebuildWorker()
                    if #(payload.visible_order or {}) == 0 then
                        dropAirportSurfaceScreenCache("airport_surface_empty")
                    end
                end
            elseif payload ~= "pending" then
                airport_surface_state.pending = false
            end

            if payload == "pending" then
                airport_surface_query_state.active_key = nil
            end

            return should_publish == true
        end
    end

    return false
end

function projectAirportSurfaceRing(coords, center_lat, center_lon, map_center_x, map_center_y, scale, proj_func)
    if not coords or #coords < 3 then
        return nil
    end

    local outline = {}
    for _, coord in ipairs(coords) do
        local px, py = proj_func(center_lat, center_lon, coord[2], coord[1], map_center_x, map_center_y, scale)
        if not px or not py then
            return nil
        end
        outline[#outline + 1] = px
        outline[#outline + 1] = py
    end

    outline[#outline + 1] = outline[1]
    outline[#outline + 1] = outline[2]
    return outline
end

function airportSurfaceLabelBounds(x, y, text, size, align, angle)
    local width, height = sasl.gl.measureText(font, text, size, false, false)
    height = height or size
    local left = x
    if align == TEXT_ALIGN_CENTER then
        left = x - width * 0.5
    elseif align == TEXT_ALIGN_RIGHT then
        left = x - width
    end

    if angle and math.abs(angle) > 0.001 then
        local radius = math.sqrt(width * width + height * height) * 0.5 + 3
        return {
            left = x - radius,
            right = x + radius,
            bottom = y - radius,
            top = y + radius,
        }
    end

    return {
        left = left - 3,
        right = left + width + 3,
        bottom = y - 2,
        top = y + height + 2,
    }
end

function airportSurfaceBoxesOverlap(a, b)
    return not (a.right < b.left or b.right < a.left or a.top < b.bottom or b.top < a.bottom)
end

function airportSurfaceTryAddLabel(labels, placed_boxes, text, x, y, size, align, color, background, angle)
    if not text or text == "" or not x or not y then
        return false
    end

    local bounds = airportSurfaceLabelBounds(x, y, text, size, align, angle)
    for _, existing in ipairs(placed_boxes) do
        if airportSurfaceBoxesOverlap(bounds, existing) then
            return false
        end
    end

    placed_boxes[#placed_boxes + 1] = bounds
    labels[#labels + 1] = {
        text = text,
        x = x,
        y = y,
        size = size,
        align = align,
        color = color,
        background = background,
        bounds = bounds,
        angle = angle or 0,
    }
    return true
end

function normalizeAirportTaxiLabel(edge)
    if not edge or edge.isRunway then
        return nil
    end

    local name = edge.name or ""
    if name ~= "" then
        return name
    end

    local edge_type = edge.edgeType or ""
    local prefix = "taxiway_"
    if string.sub(edge_type, 1, #prefix) == prefix then
        return string.sub(edge_type, #prefix + 1)
    end

    return nil
end

function projectAirportSurfacePolygon(coords, triangles, outline_rings, center_lat, center_lon, map_center_x,
                                      map_center_y, scale, proj_func)
    if not coords or #coords < 3 then
        return nil
    end

    local projected = {}
    for i, coord in ipairs(coords) do
        local px, py = proj_func(center_lat, center_lon, coord[2], coord[1], map_center_x, map_center_y, scale)
        if not px or not py then
            return nil
        end
        projected[i] = { px = px, py = py }
    end

    local projected_triangles = {}
    for _, tri in ipairs(triangles or {}) do
        local p1 = projected[tri[1]]
        local p2 = projected[tri[2]]
        local p3 = projected[tri[3]]
        if p1 and p2 and p3 then
            projected_triangles[#projected_triangles + 1] = {
                p1.px, p1.py,
                p2.px, p2.py,
                p3.px, p3.py,
            }
        end
    end

    local projected_outlines = {}
    for _, ring in ipairs(outline_rings or { coords }) do
        local outline = projectAirportSurfaceRing(ring, center_lat, center_lon, map_center_x, map_center_y, scale,
            proj_func)
        if outline then
            projected_outlines[#projected_outlines + 1] = outline
        end
    end

    return {
        outlines = projected_outlines,
        triangles = projected_triangles,
    }
end

function airportSurfaceBuildCenterlineSegments(px1, py1, px2, py2)
    local segments = {}
    local dx = px2 - px1
    local dy = py2 - py1
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 24 then
        return segments
    end

    local ux = dx / len
    local uy = dy / len
    local dash_len = 10
    local gap_len = 8
    local offset = 12

    while offset < (len - 12) do
        local end_offset = math.min(len - 12, offset + dash_len)
        segments[#segments + 1] = {
            px1 + ux * offset, py1 + uy * offset,
            px1 + ux * end_offset, py1 + uy * end_offset,
        }
        offset = end_offset + gap_len
    end

    return segments
end

function airportSurfaceBuildArrow(px1, py1, px2, py2, directed)
    if not directed then
        return nil
    end

    local dx = px2 - px1
    local dy = py2 - py1
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 18 then
        return nil
    end

    local ux = dx / len
    local uy = dy / len
    local nx = -uy
    local ny = ux
    local tip_x = (px1 + px2) * 0.5 + ux * 4
    local tip_y = (py1 + py2) * 0.5 + uy * 4
    local base_x = tip_x - ux * 8
    local base_y = tip_y - uy * 8

    return {
        tip_x, tip_y,
        base_x + nx * 4, base_y + ny * 4,
        base_x - nx * 4, base_y - ny * 4,
    }
end

-- Build yellow blast-pad chevrons filling a stopway/overrun area. The chevrons
-- sit beyond a runway end (base_x/base_y), march outward along (out_x,out_y),
-- and their apexes point back toward the runway. Returns a list of 3-point
-- polylines (screen space).
function airportSurfaceBuildChevrons(base_x, base_y, out_x, out_y, n_x, n_y, half_width, total_depth)
    local chevrons = {}
    if total_depth < 6 or half_width < 2 then
        return chevrons
    end

    local arm = math.min(12, total_depth * 0.6)
    local spacing = arm + 6
    local hw = half_width * 0.85
    local offset = 4
    while offset + arm <= total_depth and #chevrons < 6 do
        local apex_x = base_x + out_x * offset
        local apex_y = base_y + out_y * offset
        local outer = offset + arm
        chevrons[#chevrons + 1] = {
            base_x + out_x * outer + n_x * hw, base_y + out_y * outer + n_y * hw,
            apex_x, apex_y,
            base_x + out_x * outer - n_x * hw, base_y + out_y * outer - n_y * hw,
        }
        offset = offset + spacing
    end

    return chevrons
end

function airportSurfaceHoldLineColor(hold_type)
    if hold_type == 5 then
        return { 0.98, 0.55, 0.20, 0.92 }  -- ILS / CAT II-III critical area hold
    end
    return { 0.98, 0.82, 0.22, 0.92 }      -- runway / taxiway hold-position line
end

-- Append the displaced-threshold + stopway chart markings for ONE runway end to
-- a runway_entry, in screen space. (end_x,end_y) is the physical paved end;
-- (in_ux,in_uy) points inward along the runway toward the far end; (nx,ny) is the
-- runway normal; (edge_a*, edge_b*) are the two paved-end corners. Displaced
-- region: a shaded quad + bar set in from the end. Stopway: chevrons beyond it.
function airportSurfaceBuildRunwayEndMarkings(entry, end_x, end_y, in_ux, in_uy, nx, ny, hw,
                                              edge_ax, edge_ay, edge_bx, edge_by,
                                              displaced_m, stopway_m, px_per_m)
    if (displaced_m or 0) > 0 then
        local d = displaced_m * px_per_m
        if d > 3 then
            local pdx = end_x + in_ux * d
            local pdy = end_y + in_uy * d
            local pd_px, pd_py = pdx + nx * hw, pdy + ny * hw
            local pd_mx, pd_my = pdx - nx * hw, pdy - ny * hw
            entry.displaced_bars[#entry.displaced_bars + 1] = { pd_px, pd_py, pd_mx, pd_my }
            entry.displaced_fills[#entry.displaced_fills + 1] = { edge_ax, edge_ay, edge_bx, edge_by, pd_mx, pd_my }
            entry.displaced_fills[#entry.displaced_fills + 1] = { edge_ax, edge_ay, pd_mx, pd_my, pd_px, pd_py }
        end
    end

    if (stopway_m or 0) > 0 then
        local chevrons = airportSurfaceBuildChevrons(end_x, end_y, -in_ux, -in_uy, nx, ny, hw, stopway_m * px_per_m)
        for _, ch in ipairs(chevrons) do
            entry.stopway_chevrons[#entry.stopway_chevrons + 1] = ch
        end
    end
end

function airportSurfaceMarkerPolygon(x, y, shape, size)
    if shape == "square" then
        return {
            x - size, y - size,
            x + size, y - size,
            x + size, y + size,
            x - size, y + size,
            x - size, y - size,
        }
    elseif shape == "diamond" then
        return {
            x, y + size,
            x + size, y,
            x, y - size,
            x - size, y,
            x, y + size,
        }
    end

    return nil
end

function airportSurfacePointInPolygon(x, y, flat_points, offset_x, offset_y)
    if not flat_points or #flat_points < 6 then
        return false
    end

    local inside = false
    local count = #flat_points / 2
    local j = count
    for i = 1, count do
        local ix = flat_points[(i - 1) * 2 + 1] + offset_x
        local iy = flat_points[(i - 1) * 2 + 2] + offset_y
        local jx = flat_points[(j - 1) * 2 + 1] + offset_x
        local jy = flat_points[(j - 1) * 2 + 2] + offset_y
        local intersects = ((iy > y) ~= (jy > y)) and (x < (jx - ix) * (y - iy) / ((jy - iy) + 1e-9) + ix)
        if intersects then
            inside = not inside
        end
        j = i
    end

    return inside
end

function airportSurfaceCreateCacheEntry(airport, center_lat, center_lon, map_center_x, map_center_y, scale, proj_type)
    return {
        valid = true,
        icao = airport and airport.icao or nil,
        airport = airport,
        source_version = airport and (airport.version or 0) or 0,
        fingerprint = buildAirportSurfaceFingerprint(center_lat, center_lon, scale, proj_type),
        pavements = {},
        runways = {},
        taxi_routes = {},
        parking_markers = {},
        raw_runway_labels = {},
        raw_taxiway_labels = {},
        raw_parking_labels = {},
        runway_labels = {},
        taxiway_labels = {},
        parking_labels = {},
        hold_lines = {},
        hit_targets = {},
        taxi_label_candidates = {},
    }
end

function airportSurfacePolygonIsTiny(outline)
    if not outline or #outline < 4 then
        return false
    end
    local min_x, max_x = outline[1], outline[1]
    local min_y, max_y = outline[2], outline[2]
    for i = 3, #outline, 2 do
        local px = outline[i]
        local py = outline[i + 1]
        if px < min_x then min_x = px elseif px > max_x then max_x = px end
        if py < min_y then min_y = py elseif py > max_y then max_y = py end
    end
    return (max_x - min_x) < AIRPORT_SURFACE_PAVEMENT_MIN_PX and
        (max_y - min_y) < AIRPORT_SURFACE_PAVEMENT_MIN_PX
end

function airportSurfaceBuildCacheEntryPavements(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
                                                proj_type, yield_batch)
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    for index, pavement in ipairs(airport.pavements or {}) do
        if yield_batch and index % 8 == 0 then yield_batch() end
        local polygon = projectAirportSurfacePolygon(pavement.coords, pavement.triangles, pavement.outline_rings,
            center_lat, center_lon, map_center_x, map_center_y, scale, proj_func)
        if polygon then
            polygon.fillColor, polygon.outlineColor = getAirportSurfaceColors(pavement.surfaceType, false)
            polygon.tiny = airportSurfacePolygonIsTiny(polygon.outlines[1])
            cache.pavements[#cache.pavements + 1] = polygon
        end
    end
end

function airportSurfaceBuildCacheEntryRunways(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
                                              proj_type)
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    for _, runway in ipairs(airport.runways or {}) do
        local px1, py1 = proj_func(center_lat, center_lon, runway.lat1, runway.lon1, map_center_x, map_center_y, scale)
        local px2, py2 = proj_func(center_lat, center_lon, runway.lat2, runway.lon2, map_center_x, map_center_y, scale)
        if px1 and py1 and px2 and py2 then
            local dx = px2 - px1
            local dy = py2 - py1
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 0.001 then
                local half_width_px = math.max(((runway.width_m or 0) / 1000) * scale * 0.5, 1.0)
                local nx = -dy / len
                local ny = dx / len
                local c1x = px1 + nx * half_width_px
                local c1y = py1 + ny * half_width_px
                local c2x = px1 - nx * half_width_px
                local c2y = py1 - ny * half_width_px
                local c3x = px2 - nx * half_width_px
                local c3y = py2 - ny * half_width_px
                local c4x = px2 + nx * half_width_px
                local c4y = py2 + ny * half_width_px
                local fillColor, outlineColor = getAirportSurfaceColors(runway.surfaceType, true)

                local runway_entry = {
                    fillColor = fillColor,
                    outlineColor = outlineColor,
                    centerlineColor = (runway.lightingCode or 0) > 0 and AIRPORT_RUNWAY_CENTERLINE or
                        AIRPORT_RUNWAY_CENTERLINE_UNLIT,
                    outlines = {
                        { c1x, c1y, c2x, c2y, c3x, c3y, c4x, c4y, c1x, c1y },
                    },
                    triangles = {
                        { c1x, c1y, c2x, c2y, c3x, c3y },
                        { c1x, c1y, c3x, c3y, c4x, c4y },
                    },
                    centerline_segments = (runway.length or 0) >= 1200 and
                        airportSurfaceBuildCenterlineSegments(px1, py1, px2,
                            py2) or {},
                    anchor_lat = (runway.lat1 + runway.lat2) * 0.5,
                    anchor_lon = (runway.lon1 + runway.lon2) * 0.5,
                    runway = runway,
                }
                cache.runways[#cache.runways + 1] = runway_entry
                cache.hit_targets[#cache.hit_targets + 1] = {
                    kind = "airport_surface_runway",
                    priority = 1,
                    lat = runway_entry.anchor_lat,
                    lon = runway_entry.anchor_lon,
                    airport = airport,
                    runway = runway,
                    outline = runway_entry.outlines[1],
                }

                if map_view.range_km <= AIRPORT_SURFACE_RUNWAY_MARKINGS_MAX_RANGE_KM then
                    local mux = dx / len
                    local muy = dy / len
                    local px_per_m = scale / 1000
                    runway_entry.displaced_bars = {}
                    runway_entry.displaced_fills = {}
                    runway_entry.stopway_chevrons = {}
                    airportSurfaceBuildRunwayEndMarkings(runway_entry, px1, py1, mux, muy, nx, ny, half_width_px,
                        c1x, c1y, c2x, c2y, runway.displaced1_m, runway.stopway1_m, px_per_m)
                    airportSurfaceBuildRunwayEndMarkings(runway_entry, px2, py2, -mux, -muy, nx, ny, half_width_px,
                        c4x, c4y, c3x, c3y, runway.displaced2_m, runway.stopway2_m, px_per_m)
                end

                -- Designators sit upright just beyond each runway end (chart style), clear
                -- of the threshold markings and of the runway's own fixes.
                if len >= AIRPORT_SURFACE_RUNWAY_LABEL_MIN_LENGTH_PX then
                    local ux = dx / len
                    local uy = dy / len
                    local function placeEndLabel(text, end_x, end_y, out_x, out_y)
                        local text_w = sasl.gl.measureText(font, text, RUNWAY_LABEL_SIZE * 1.5, true, false)
                        local text_h = RUNWAY_LABEL_SIZE * 1.5 * 0.7
                        local gap = 5 + 0.5 * (math.abs(out_x) * text_w + math.abs(out_y) * text_h)
                        airportSurfaceTryAddLabel(cache.raw_runway_labels, {}, text, end_x + out_x * gap,
                            end_y + out_y * gap - text_h * 0.5, RUNWAY_LABEL_SIZE, TEXT_ALIGN_CENTER,
                            AIRPORT_RUNWAY_LABEL, nil)
                    end
                    placeEndLabel(runway.id1 or "", px1, py1, -ux, -uy)
                    placeEndLabel(runway.id2 or "", px2, py2, ux, uy)
                end
            end
        end
    end
end

function airportSurfaceBuildCacheEntryTaxi(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
                                           proj_type, yield_batch)
    -- Zoomed out, the taxi network is a scribble inside the pavement outline.
    if map_view.range_km > AIRPORT_SURFACE_TAXI_MAX_RANGE_KM then
        return
    end
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    for index, edge in ipairs((airport.taxi_routes and airport.taxi_routes.edges) or {}) do
        if yield_batch and index % 64 == 0 then yield_batch() end
        local start_node = airport.taxi_routes.node_by_id[edge.start_id]
        local end_node = airport.taxi_routes.node_by_id[edge.end_id]
        if start_node and end_node then
            local px1, py1 = proj_func(center_lat, center_lon, start_node.lat, start_node.lon, map_center_x, map_center_y,
                scale)
            local px2, py2 = proj_func(center_lat, center_lon, end_node.lat, end_node.lon, map_center_x, map_center_y,
                scale)
            if px1 and py1 and px2 and py2 then
                local dx = px2 - px1
                local dy = py2 - py1
                local len = math.sqrt(dx * dx + dy * dy)
                -- Taxi-network edges that run along a runway duplicate the runway's own
                -- centreline: keep them pickable for the info tool, but don't draw them.
                local route = {
                    points = { px1, py1, px2, py2 },
                    color = AIRPORT_TAXI_LINE,
                    hidden = edge.isRunway == true,
                    arrow = airportSurfaceBuildArrow(px1, py1, px2, py2, airportSurfaceIsDirected(edge.direction)),
                    airport = airport,
                    edge = edge,
                    anchor_lat = (start_node.lat + end_node.lat) * 0.5,
                    anchor_lon = (start_node.lon + end_node.lon) * 0.5,
                }
                cache.taxi_routes[#cache.taxi_routes + 1] = route
                cache.hit_targets[#cache.hit_targets + 1] = {
                    kind = "airport_surface_taxiway",
                    priority = 3,
                    lat = route.anchor_lat,
                    lon = route.anchor_lon,
                    airport = airport,
                    edge = edge,
                    route = route,
                }

                local label_name = normalizeAirportTaxiLabel(edge)
                if label_name and map_view.range_km <= AIRPORT_SURFACE_TAXI_LABEL_MAX_RANGE_KM and
                    len >= AIRPORT_SURFACE_TAXI_LABEL_MIN_LENGTH_PX then
                    local existing = cache.taxi_label_candidates[label_name]
                    if not existing or len > existing.len then
                        cache.taxi_label_candidates[label_name] = {
                            text = label_name,
                            x = (px1 + px2) * 0.5,
                            y = (py1 + py2) * 0.5,
                            len = len,
                        }
                    end
                end
            end
        end
    end
end

function airportSurfaceBuildCacheEntryParking(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
                                              proj_type, yield_batch)
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    for index, stand in ipairs(airport.parking_stands or {}) do
        if yield_batch and index % 64 == 0 then yield_batch() end
        if map_view.range_km <= AIRPORT_SURFACE_PARKING_MARKER_MAX_RANGE_KM then
            local px, py = proj_func(center_lat, center_lon, stand.lat, stand.lon, map_center_x, map_center_y, scale)
            if px and py then
                local heading_rad = math.rad((90 - (stand.heading or 0)) % 360)
                local size = airportSurfaceStandSize(stand)
                local tick_len = 5 + size
                local marker = {
                    x = px,
                    y = py,
                    tick_x = px + math.cos(heading_rad) * tick_len,
                    tick_y = py + math.sin(heading_rad) * tick_len,
                    color = AIRPORT_STAND_COLOR,
                    shape = airportSurfaceStandShape(stand),
                    size = size,
                    stand = stand,
                    airport = airport,
                }
                marker.polygon = airportSurfaceMarkerPolygon(px, py, marker.shape, marker.size)
                cache.parking_markers[#cache.parking_markers + 1] = marker
                cache.hit_targets[#cache.hit_targets + 1] = {
                    kind = "airport_surface_stand",
                    priority = 2,
                    lat = stand.lat,
                    lon = stand.lon,
                    airport = airport,
                    stand = stand,
                    marker = marker,
                }

                if map_view.range_km <= AIRPORT_SURFACE_PARKING_LABEL_MAX_RANGE_KM then
                    airportSurfaceTryAddLabel(cache.raw_parking_labels, {}, stand.name or "", px + 4 + marker.size,
                        py + 3, 7.5, TEXT_ALIGN_LEFT, AIRPORT_STAND_LABEL, nil)
                end
            end
        end
    end
end

function airportSurfaceBuildCacheEntryHoldLines(cache, airport, center_lat, center_lon, map_center_x, map_center_y,
                                                scale, proj_type, yield_batch)
    if map_view.range_km > AIRPORT_SURFACE_HOLD_LINE_MAX_RANGE_KM then
        return
    end
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    for index, hold in ipairs(airport.hold_lines or {}) do
        if yield_batch and index % 32 == 0 then yield_batch() end
        local polyline = {}
        local valid = true
        for _, coord in ipairs(hold.coords or {}) do
            local px, py = proj_func(center_lat, center_lon, coord[2], coord[1], map_center_x, map_center_y, scale)
            if not px or not py then
                valid = false
                break
            end
            polyline[#polyline + 1] = px
            polyline[#polyline + 1] = py
        end
        if valid and #polyline >= 4 then
            cache.hold_lines[#cache.hold_lines + 1] = {
                points = polyline,
                color = airportSurfaceHoldLineColor(hold.holdType),
            }
        end
    end
end

function airportSurfaceFinalizeTaxiLabels(cache)
    for _, candidate in pairs(cache.taxi_label_candidates or {}) do
        airportSurfaceTryAddLabel(cache.raw_taxiway_labels, {}, candidate.text, candidate.x, candidate.y, 8.5,
            TEXT_ALIGN_CENTER, AIRPORT_TAXI_LABEL, nil)
    end
    cache.taxi_label_candidates = nil
end

function airportSurfaceBuildCacheEntry(airport, center_lat, center_lon, map_center_x, map_center_y, scale,
                                       proj_type)
    local cache = airportSurfaceCreateCacheEntry(airport, center_lat, center_lon, map_center_x, map_center_y, scale,
        proj_type)
    if not airport then
        return cache
    end

    airportSurfaceBuildCacheEntryPavements(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
        proj_type)
    airportSurfaceBuildCacheEntryRunways(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
        proj_type)
    airportSurfaceBuildCacheEntryTaxi(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
        proj_type)
    airportSurfaceFinalizeTaxiLabels(cache)
    airportSurfaceBuildCacheEntryParking(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
        proj_type)
    airportSurfaceBuildCacheEntryHoldLines(cache, airport, center_lat, center_lon, map_center_x, map_center_y, scale,
        proj_type)
    return cache
end

function airportSurfaceApplyGlobalLabelDeclutter(airports, visible_order)
    local placed_boxes = {}
    for _, icao in ipairs(visible_order or {}) do
        local cache = airports[icao]
        if cache then
            cache.runway_labels = {}
            cache.taxiway_labels = {}
            cache.parking_labels = {}
            for _, label in ipairs(cache.raw_runway_labels or {}) do
                airportSurfaceTryAddLabel(cache.runway_labels, placed_boxes, label.text, label.x, label.y, label.size,
                    label.align, label.color, label.background, label.angle)
            end
            for _, label in ipairs(cache.raw_taxiway_labels or {}) do
                airportSurfaceTryAddLabel(cache.taxiway_labels, placed_boxes, label.text, label.x, label.y, label.size,
                    label.align, label.color, label.background, label.angle)
            end
            for _, label in ipairs(cache.raw_parking_labels or {}) do
                airportSurfaceTryAddLabel(cache.parking_labels, placed_boxes, label.text, label.x, label.y, label.size,
                    label.align, label.color, label.background, label.angle)
            end
        end
    end
end

function airportSurfaceCacheMatches(cache, airport, fingerprint)
    return cache and cache.valid and cache.airport == airport and cache.source_version == (airport and airport.version or 0) and
        cache.fingerprint == fingerprint
end

function airportSurfaceCurrentScreenCacheMatches(fingerprint, visible_airports, visible_order)
    if not airport_surface_screen_cache.valid or airport_surface_screen_cache.fingerprint ~= fingerprint then
        return false
    end
    if #(visible_order or {}) ~= #(airport_surface_screen_cache.visible_order or {}) then
        return false
    end

    for index, icao in ipairs(visible_order or {}) do
        local airport = visible_airports and visible_airports[icao] or nil
        local existing_icao = airport_surface_screen_cache.visible_order[index]
        local existing = airport_surface_screen_cache.airports and airport_surface_screen_cache.airports[icao] or nil
        if existing_icao ~= icao or not airportSurfaceCacheMatches(existing, airport, fingerprint) then
            return false
        end
    end

    return true
end

function airportSurfaceCreateRebuildRequest(visible_airports, visible_order, center_lat, center_lon, map_center_x,
                                            map_center_y, scale, proj_type)
    return {
        fingerprint = buildAirportSurfaceFingerprint(center_lat, center_lon, scale, proj_type),
        visible_airports = visible_airports or {},
        visible_order = visible_order or {},
        center_lat = center_lat,
        center_lon = center_lon,
        map_center_x = map_center_x,
        map_center_y = map_center_y,
        scale = scale,
        proj_type = proj_type,
        range_km = map_view.range_km,
        projkey = buildStaticMapProjectionKey(),
        source_generation = airport_surface_state.published_generation or 0,
    }
end

function airportSurfaceClearScreenCache()
    airport_surface_screen_cache.valid = true
    airport_surface_screen_cache.airports = {}
    airport_surface_screen_cache.visible_order = {}
    airport_surface_screen_cache.fingerprint = airport_surface_rebuild_state.fingerprint
    airport_surface_screen_cache.projection_type = airport_surface_rebuild_state.request and
        airport_surface_rebuild_state.request.proj_type or nil
    airport_surface_screen_cache.range_km = airport_surface_rebuild_state.request and
        airport_surface_rebuild_state.request.range_km or nil
    airport_surface_screen_cache.projkey = airport_surface_rebuild_state.request and
        airport_surface_rebuild_state.request.projkey or nil
end

-- The screen cache was projected for the current range and projection.
local function airportSurfaceScreenCacheIsCurrent()
    return airport_surface_screen_cache.valid and airport_surface_screen_cache.range_km == map_view.range_km and
        airport_surface_screen_cache.projkey == buildStaticMapProjectionKey()
end

-- When the current hold on the base bake began, and the view it began for (false = not
-- holding). A new view restarts the clock, so one timed-out hold does not disable the next.
local airport_surface_hold_started_at = false
local airport_surface_hold_view = false

-- base layer hold_bake: an airport is (or was) shown but its geometry is not yet projected
-- for the current range. Capped at AIRPORT_SURFACE_BASE_HOLD_MAX_SEC so a rebuild that
-- keeps restarting never freezes the backdrop; the rebuild bumps base when it lands.
function isAirportSurfaceBehindView()
    -- A pending airport has no pixels to preserve. Let the base map zoom
    -- immediately and rebake when its first real geometry arrives.
    local shown = false
    for _, icao in ipairs(airport_surface_state.visible_order or {}) do
        if (airport_surface_state.visible_airports[icao].version or 0) > 0 then
            shown = true
            break
        end
    end
    if not shown or airportSurfaceScreenCacheIsCurrent() then
        airport_surface_hold_started_at = false
        return false
    end
    local now = os.clock()
    local view = tostring(map_view.range_km) .. "|" .. buildStaticMapProjectionKey()
    if not airport_surface_hold_started_at or airport_surface_hold_view ~= view then
        airport_surface_hold_started_at = now
        airport_surface_hold_view = view
    end
    return (now - airport_surface_hold_started_at) < AIRPORT_SURFACE_BASE_HOLD_MAX_SEC
end

function airportSurfaceRebuildWorker(request, generation)
    local previous = airport_surface_screen_cache.airports or {}
    local rebuilt = {}

    for _, icao in ipairs(request.visible_order or {}) do
        if airport_surface_rebuild_state.active_generation ~= generation then
            return false
        end

        local airport = request.visible_airports[icao]
        local cache = previous[icao]
        if not airportSurfaceCacheMatches(cache, airport, request.fingerprint) then
            cache = airportSurfaceCreateCacheEntry(airport, request.center_lat, request.center_lon, request.map_center_x,
                request.map_center_y, request.scale, request.proj_type)
            if airport then
                airportSurfaceBuildCacheEntryPavements(cache, airport, request.center_lat, request.center_lon,
                    request.map_center_x, request.map_center_y, request.scale, request.proj_type, coroutine.yield)
                coroutine.yield()
                if airport_surface_rebuild_state.active_generation ~= generation then
                    return false
                end

                airportSurfaceBuildCacheEntryRunways(cache, airport, request.center_lat, request.center_lon,
                    request.map_center_x, request.map_center_y, request.scale, request.proj_type)
                coroutine.yield()
                if airport_surface_rebuild_state.active_generation ~= generation then
                    return false
                end

                airportSurfaceBuildCacheEntryTaxi(cache, airport, request.center_lat, request.center_lon,
                    request.map_center_x, request.map_center_y, request.scale, request.proj_type, coroutine.yield)
                airportSurfaceFinalizeTaxiLabels(cache)
                coroutine.yield()
                if airport_surface_rebuild_state.active_generation ~= generation then
                    return false
                end

                airportSurfaceBuildCacheEntryParking(cache, airport, request.center_lat, request.center_lon,
                    request.map_center_x, request.map_center_y, request.scale, request.proj_type, coroutine.yield)
                coroutine.yield()
                if airport_surface_rebuild_state.active_generation ~= generation then
                    return false
                end

                airportSurfaceBuildCacheEntryHoldLines(cache, airport, request.center_lat, request.center_lon,
                    request.map_center_x, request.map_center_y, request.scale, request.proj_type, coroutine.yield)
                coroutine.yield()
                if airport_surface_rebuild_state.active_generation ~= generation then
                    return false
                end
            end
        end
        rebuilt[icao] = cache
    end

    airportSurfaceApplyGlobalLabelDeclutter(rebuilt, request.visible_order)
    coroutine.yield()
    if airport_surface_rebuild_state.active_generation ~= generation then
        return false
    end

    airport_surface_screen_cache.valid = true
    airport_surface_screen_cache.airports = rebuilt
    airport_surface_screen_cache.visible_order = request.visible_order or {}
    airport_surface_screen_cache.fingerprint = request.fingerprint
    airport_surface_screen_cache.projection_type = request.proj_type
    airport_surface_screen_cache.range_km = request.range_km
    airport_surface_screen_cache.projkey = request.projkey
    return true
end

function ensureAirportSurfaceRebuildScheduled(center_lat, center_lon, map_center_x, map_center_y, scale, proj_type)
    local visible_airports = airport_surface_state.visible_airports or {}
    local visible_order = airport_surface_state.visible_order or {}
    local request = airportSurfaceCreateRebuildRequest(visible_airports, visible_order, center_lat, center_lon,
        map_center_x, map_center_y, scale, proj_type)

    if #visible_order == 0 then
        if airport_surface_screen_cache.valid and #(airport_surface_screen_cache.visible_order or {}) == 0 and
            airport_surface_screen_cache.fingerprint == request.fingerprint then
            return
        end

        local had_content = next(airport_surface_screen_cache.airports or {}) ~= nil
        resetAirportSurfaceRebuildWorker()
        airport_surface_rebuild_state.fingerprint = request.fingerprint
        airport_surface_rebuild_state.request = request
        -- Built-empty (cache stays valid): only the base layer needs rebaking, and only if
        -- it was drawing a surface (an empty -> empty refingerprint on every zoom step
        -- would otherwise cancel the in-flight layer bakes for nothing).
        airportSurfaceClearScreenCache()
        if had_content then
            invalidateMapCaches({ "layer:base" }, "airport_surface_empty")
        end
        return
    end

    if airportSurfaceCurrentScreenCacheMatches(request.fingerprint, visible_airports, visible_order) then
        return
    end

    if airport_surface_rebuild_state.worker and
        airport_surface_rebuild_state.fingerprint == request.fingerprint and
        airport_surface_rebuild_state.source_generation == request.source_generation then
        return
    end

    airport_surface_rebuild_state.generation = (airport_surface_rebuild_state.generation or 0) + 1
    airport_surface_rebuild_state.active_generation = airport_surface_rebuild_state.generation
    airport_surface_rebuild_state.fingerprint = request.fingerprint
    airport_surface_rebuild_state.source_generation = request.source_generation
    airport_surface_rebuild_state.request = request
    airport_surface_rebuild_state.progressed = false
    local generation = airport_surface_rebuild_state.active_generation
    airport_surface_rebuild_state.worker = coroutine.create(function()
        return airportSurfaceRebuildWorker(request, generation)
    end)
end

function resumeAirportSurfaceRebuildWorker()
    local start_time = os.clock()
    while airport_surface_rebuild_state.worker and (os.clock() - start_time) < AIRPORT_SURFACE_REBUILD_BUDGET_SEC do
        local worker = airport_surface_rebuild_state.worker
        local ok, finished = coroutine.resume(worker)
        if not ok then
            logError("Airport surface rebuild worker failed: " .. tostring(finished))
            resetAirportSurfaceRebuildWorker()
            return false
        end

        airport_surface_rebuild_state.progressed = true
        if coroutine.status(worker) == "dead" then
            airport_surface_rebuild_state.worker = nil
            airport_surface_rebuild_state.progressed = false
            if finished == true then
                -- Airport surface lives in the base layer; rebake just that layer (no full
                -- cache-worker rebuild) so the new surface geometry shows.
                bumpLayerGen("base")
            end
            return finished == true
        end
    end
    return false
end

function drawAirportSurfaceLabels(labels, pan_offset_px_x, pan_offset_px_y)
    for _, label in ipairs(labels or {}) do
        if label.background then
            local bounds = label.bounds
            sasl.gl.drawRectangle(bounds.left + pan_offset_px_x, bounds.bottom + pan_offset_px_y,
                bounds.right - bounds.left, bounds.top - bounds.bottom, label.background)
        end
        if label.angle and math.abs(label.angle) > 0.001 then
            sasl.gl.drawRotatedText(font, label.x + pan_offset_px_x, label.y + pan_offset_px_y,
                label.x + pan_offset_px_x, label.y + pan_offset_px_y, label.angle, label.text, label.size, false,
                false, label.align, label.color)
        elseif label.background then
            drawMapText(font, label.x + pan_offset_px_x, label.y + pan_offset_px_y, label.text, label.size, false, false,
                label.align, label.color)
        else
            drawMapLabel(font, label.x + pan_offset_px_x, label.y + pan_offset_px_y, label.text, label.size, true, false,
                label.align, label.color)
        end
    end
end

function drawAirportSurfaceMarker(marker, pan_offset_px_x, pan_offset_px_y)
    local mx = marker.x + pan_offset_px_x
    local my = marker.y + pan_offset_px_y
    if marker.shape == "circle" then
        sasl.gl.drawCircle(mx, my, marker.size, false, marker.color)
        sasl.gl.drawCircle(mx, my, math.max(1, marker.size * 0.35), true, marker.color)
    else
        local poly = {}
        for i = 1, #(marker.polygon or {}), 2 do
            poly[#poly + 1] = marker.polygon[i] + pan_offset_px_x
            poly[#poly + 1] = marker.polygon[i + 1] + pan_offset_px_y
        end
        if #poly >= 8 then
            sasl.gl.drawPolyLine(poly, marker.color)
        end
    end
    sasl.gl.drawLine(mx, my, marker.tick_x + pan_offset_px_x, marker.tick_y + pan_offset_px_y, marker.color)
end

-- Reused scratch buffer for offsetting outline vertex arrays before drawPolyLine,
-- so the per-frame pan path allocates nothing. .n tracks the live length so stale
-- trailing entries from a longer previous outline can be cleared (keeps #scratch == n).
local airport_surface_polyline_scratch = { n = 0 }

function drawAirportSurfacePolyline(outline, offset_x, offset_y, color)
    if not outline or #outline < 4 then
        return
    end
    if offset_x == 0 and offset_y == 0 then
        sasl.gl.drawPolyLine(outline, color)
        return
    end

    local scratch = airport_surface_polyline_scratch
    local n = #outline
    for i = 1, n, 2 do
        scratch[i] = outline[i] + offset_x
        scratch[i + 1] = outline[i + 1] + offset_y
    end
    for i = n + 1, scratch.n do
        scratch[i] = nil
    end
    scratch.n = n
    sasl.gl.drawPolyLine(scratch, color)
end

function drawAirportSurfaceFilledPolygon(triangles, outlines, fillColor, outlineColor, offset_x, offset_y)
    if offset_x == 0 and offset_y == 0 then
        for _, tri in ipairs(triangles or {}) do
            sasl.gl.drawTriangle(tri[1], tri[2], tri[3], tri[4], tri[5], tri[6], fillColor)
        end
    else
        for _, tri in ipairs(triangles or {}) do
            sasl.gl.drawTriangle(
                tri[1] + offset_x, tri[2] + offset_y,
                tri[3] + offset_x, tri[4] + offset_y,
                tri[5] + offset_x, tri[6] + offset_y,
                fillColor)
        end
    end

    for _, outline in ipairs(outlines or {}) do
        drawAirportSurfacePolyline(outline, offset_x, offset_y, outlineColor)
    end
end

-- Render-time constants for chart markings (file-local upvalues; allocated once).
local AIRPORT_SURFACE_DISPLACED_FILL_COLOR = { 0.92, 0.93, 0.98, 0.13 }
local AIRPORT_SURFACE_THRESHOLD_BAR_COLOR  = { 0.96, 0.98, 1.00, 0.95 }
local AIRPORT_SURFACE_STOPWAY_COLOR        = { 0.98, 0.80, 0.26, 0.88 }

function renderAirportSurfaceScreenCache(pan_offset_px_x, pan_offset_px_y)
    -- Geometry from another range would land at the wrong scale in this bake.
    if not airportSurfaceScreenCacheIsCurrent() then
        return
    end

    local totals = { pavements = 0, runways = 0, taxi = 0, stands = 0 }
    for _, icao in ipairs(airport_surface_screen_cache.visible_order or {}) do
        local cache = airport_surface_screen_cache.airports[icao]
        if cache then
            for _, polygon in ipairs(cache.pavements or {}) do
                if not polygon.tiny then
                    drawAirportSurfaceFilledPolygon(polygon.triangles, polygon.outlines, polygon.fillColor,
                        polygon.outlineColor, pan_offset_px_x, pan_offset_px_y)
                end
            end

            for _, runway in ipairs(cache.runways or {}) do
                drawAirportSurfaceFilledPolygon(runway.triangles, runway.outlines, runway.fillColor,
                    runway.outlineColor, pan_offset_px_x, pan_offset_px_y)
                for _, seg in ipairs(runway.centerline_segments or {}) do
                    sasl.gl.drawLine(seg[1] + pan_offset_px_x, seg[2] + pan_offset_px_y, seg[3] + pan_offset_px_x,
                        seg[4] + pan_offset_px_y, runway.centerlineColor)
                end
                -- Chart markings: shaded displaced region, threshold bar, blast-pad chevrons.
                for _, fill in ipairs(runway.displaced_fills or {}) do
                    sasl.gl.drawTriangle(
                        fill[1] + pan_offset_px_x, fill[2] + pan_offset_px_y,
                        fill[3] + pan_offset_px_x, fill[4] + pan_offset_px_y,
                        fill[5] + pan_offset_px_x, fill[6] + pan_offset_px_y,
                        AIRPORT_SURFACE_DISPLACED_FILL_COLOR)
                end
                for _, bar in ipairs(runway.displaced_bars or {}) do
                    sasl.gl.drawLine(bar[1] + pan_offset_px_x, bar[2] + pan_offset_px_y,
                        bar[3] + pan_offset_px_x, bar[4] + pan_offset_px_y, AIRPORT_SURFACE_THRESHOLD_BAR_COLOR)
                end
                for _, chevron in ipairs(runway.stopway_chevrons or {}) do
                    drawAirportSurfacePolyline(chevron, pan_offset_px_x, pan_offset_px_y, AIRPORT_SURFACE_STOPWAY_COLOR)
                end
            end

            for _, route in ipairs(cache.taxi_routes or {}) do
                if not route.hidden then
                    local p = route.points
                    sasl.gl.drawLine(p[1] + pan_offset_px_x, p[2] + pan_offset_px_y, p[3] + pan_offset_px_x,
                        p[4] + pan_offset_px_y, route.color)
                    if route.arrow then
                        sasl.gl.drawTriangle(
                            route.arrow[1] + pan_offset_px_x, route.arrow[2] + pan_offset_px_y,
                            route.arrow[3] + pan_offset_px_x, route.arrow[4] + pan_offset_px_y,
                            route.arrow[5] + pan_offset_px_x, route.arrow[6] + pan_offset_px_y,
                            route.color
                        )
                    end
                end
            end

            -- Hold-position lines sit on top of the taxi network they cross.
            if cache.hold_lines and #cache.hold_lines > 0 then
                sasl.gl.saveInternalLineState()
                sasl.gl.setInternalLineWidth(2)
                for _, hold in ipairs(cache.hold_lines) do
                    drawAirportSurfacePolyline(hold.points, pan_offset_px_x, pan_offset_px_y, hold.color)
                end
                sasl.gl.restoreInternalLineState()
            end

            for _, marker in ipairs(cache.parking_markers or {}) do
                drawAirportSurfaceMarker(marker, pan_offset_px_x, pan_offset_px_y)
            end

            drawAirportSurfaceLabels(cache.runway_labels, pan_offset_px_x, pan_offset_px_y)
            drawAirportSurfaceLabels(cache.taxiway_labels, pan_offset_px_x, pan_offset_px_y)
            drawAirportSurfaceLabels(cache.parking_labels, pan_offset_px_x, pan_offset_px_y)

            totals.pavements = totals.pavements + #(cache.pavements or {})
            totals.runways = totals.runways + #(cache.runways or {})
            totals.taxi = totals.taxi + #(cache.taxi_routes or {})
            totals.stands = totals.stands + #(cache.parking_markers or {})
        end
    end

    local render_key = string.format("%d:%d:%d:%d:%d", #(airport_surface_screen_cache.visible_order or {}),
        totals.pavements, totals.runways, totals.taxi, totals.stands)
    if airport_surface_log_state.render_key ~= render_key then
        airport_surface_log_state.render_key = render_key
        --sasl.logInfo(string.format(
        --    "FPLN AirportSurface: render airports=%d pavements=%d runways=%d taxi_edges=%d stands=%d",
        --    #(airport_surface_screen_cache.visible_order or {}), totals.pavements, totals.runways, totals.taxi,
        --    totals.stands))
    end
end

function updateAirportSurfaceAsyncState(x, y, w, h, ac_lat, ac_lon)
    -- Build on the enlarged static canvas (viewport + margin) with the scale pinned to
    -- the viewport, matching computeStaticMapRefreshRequest / the RT render. The airport
    -- surface screen cache is drawn via the RT, so it must be baked in the same
    -- enlarged (RT-center) space or it would thrash against the worker and misalign.
    local view_w, view_h = w, h
    local _, _, rt_w, rt_h = getStaticCanvasParams(view_w, view_h)
    local ctx = buildMapRenderContext(0, 0, rt_w, rt_h, ac_lat, ac_lon, view_w, view_h)
    local reverse_proj = getReverseProjectionFunc(map_view.projection)
    local screen_center_x = rt_w / 2
    local screen_center_y = rt_h / 2
    local view_center_lat, view_center_lon = reverse_proj(ctx.center_lat, ctx.center_lon, screen_center_x,
        screen_center_y, ctx.eff_center_x, ctx.eff_center_y, ctx.scale)

    if not view_center_lat or not view_center_lon then
        local pan_deg_x = (map_view.pan_x or 0) / 111
        local pan_deg_y = (map_view.pan_y or 0) / 111
        view_center_lat = ctx.center_lat - pan_deg_y
        view_center_lon = ctx.center_lon - pan_deg_x
    end

    local query_context = buildAirportSurfaceQueryContext(view_center_lat, view_center_lon, map_view.range_km, ctx,
        reverse_proj, map_view.projection)
    scheduleAirportSurfaceQuery(query_context)
    resumeAirportSurfaceQueryWorker()
    -- Do not advance the old queue while a replacement query is running.
    -- A cache miss initially publishes a lightweight candidate. Swap in the
    -- finished object even if another consumer pumped the shared loader.
    if not airport_surface_state.pending and #airport_surface_state.visible_order > 0 then
        airport_geometry.pumpAirportGeometryJobs(AIRPORT_GEOMETRY_PUMP_BUDGET_SEC)
        local visible = airport_surface_state.visible_airports
        for _, icao in ipairs(airport_surface_state.visible_order) do
            local airport, status = airport_geometry.getAirportGeometry(icao)
            if status == "ok" and airport ~= visible[icao] then
                visible[icao] = airportSurfaceMergeAirportIdentity(airport, visible[icao])
            end
        end
    end
    ensureAirportSurfaceRebuildScheduled(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
        map_view.projection)
    resumeAirportSurfaceRebuildWorker()
end
