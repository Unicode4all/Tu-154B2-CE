--------------------------------------------------------------------------------
-- Flight Planner Map - NOTAM cache, rendering and picking
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Draws SimBrief-sourced NOTAMs (payload via helpers.getSimBriefPayload): airport
-- point markers and area circles, colored by severity (closed > hazard > limited >
-- advisory > info; see config.notam_layers.severityColors).
--
-- ensureNotamScreenCache : (re)project the payload into airports/areas when the payload
--   or view key changes. drawNotamLayers : draw from the cache with a pan offset.
-- findNearestNotamTarget : hit-test for the info tool. getNotamSeverity* / chooseNotam
--   Severity : severity ranking helpers. toggle/get/invalidateNotamLayer : layer state.
--------------------------------------------------------------------------------


function notamTrim(value)
    if type(value) ~= "string" then
        return ""
    end
    return string.match(value, "^%s*(.-)%s*$") or ""
end

function logNotamMap(message)
    sasl.logDebug("[Map NOTAM] " .. tostring(message))
end

function getNotamSeverityRank(severity)
    return notam_severity_ranks[notamTrim(severity)] or 0
end

function getNotamSeverityLabel(severity)
    return notam_severity_labels[notamTrim(severity)] or "Info"
end

function chooseNotamSeverity(current, candidate)
    if getNotamSeverityRank(candidate) > getNotamSeverityRank(current) then
        return candidate
    end
    return current
end

function getNotamSeverityPalette(layer, severity)
    layer = type(layer) == "table" and layer or {}
    local severity_colors = type(layer.severityColors) == "table" and layer.severityColors or {}
    local palette = severity_colors[notamTrim(severity)] or severity_colors.info or {}
    return {
        line = palette.line or layer.areaColor or layer.color,
        fill = palette.fill or layer.areaFillColor or layer.color,
        marker = palette.marker or layer.airportColor or layer.color,
        label = palette.label or layer.labelColor or layer.airportColor or layer.color,
    }
end

function buildNotamMetaLine(record, default_icao)
    record = type(record) == "table" and record or {}
    local parts = {}
    local qcode = notamTrim(record.qcode)
    local scope = notamTrim(record.scope)
    local icao = notamTrim(record.icao)
    if qcode ~= "" then
        parts[#parts + 1] = qcode
    end
    if scope ~= "" then
        parts[#parts + 1] = "scope " .. scope
    end
    if icao == "" then
        icao = notamTrim(default_icao)
    end
    if icao ~= "" then
        parts[#parts + 1] = icao
    end
    return table.concat(parts, " | ")
end

function buildNotamViewKey(center_lat, center_lon, map_center_x, map_center_y, scale)
    return table.concat({
        tostring(center_lat),
        tostring(center_lon),
        tostring(map_center_x),
        tostring(map_center_y),
        tostring(scale),
        tostring(map_view.range_km),
        tostring(map_view.projection),
        tostring(map_view.grid_rot),
    }, "|")
end

function buildNotamCirclePoints(proj_func, center_lat, center_lon, map_center_x, map_center_y, scale, record)
    local points = {}
    local radius_km = (tonumber(record.radius_nm) or 0) * 1.852
    if radius_km <= 0 then
        return points
    end

    for bearing = 0, 360, 12 do
        local sample_lat, sample_lon = geodesic.destinationPoint(record.center_lat, record.center_lon, bearing, radius_km)
        local px, py = proj_func(center_lat, center_lon, sample_lat, sample_lon, map_center_x, map_center_y, scale)
        if px and py then
            points[#points + 1] = px
            points[#points + 1] = py
        end
    end

    return points
end

function ensureNotamScreenCache(center_lat, center_lon, map_center_x, map_center_y, scale)
    local payload = getSimBriefPayload()
    local payload_key = tostring(payload)
    local view_key = buildNotamViewKey(center_lat, center_lon, map_center_x, map_center_y, scale)

    if notam_screen_cache.valid and notam_screen_cache.payload_key == payload_key and notam_screen_cache.view_key == view_key then
        return
    end

    notam_screen_cache.valid = true
    notam_screen_cache.payload_key = payload_key
    notam_screen_cache.view_key = view_key
    notam_screen_cache.airports = {}
    notam_screen_cache.areas = {}

    if type(payload) ~= "table" or type(payload.notams) ~= "table" then
        return
    end

    local proj_func = map_view.projection == "mercator" and geoToMapMercator or geoToMap
    local airport_groups = {
        payload.notams.airports and payload.notams.airports.origin or nil,
        payload.notams.airports and payload.notams.airports.destination or nil,
    }
    local payload_airport_records = 0
    local payload_area_records = 0
    local payload_route_relevant_areas = 0
    local projected_airports = 0
    local projected_areas = 0

    for _, airport in ipairs(airport_groups) do
        local records = type(airport) == "table" and airport.records or nil
        if type(records) == "table" and #records > 0 and airport.lat ~= nil and airport.lon ~= nil then
            logNotamMap(string.format(
                "ensureNotamScreenCache: airport center=%.3f,%.3f",
                tonumber(airport.lat) or 0,
                tonumber(airport.lon) or 0
            ))
            payload_airport_records = payload_airport_records + #records
            local highest_severity = notamTrim(airport.highest_severity)
            if highest_severity == "" then
                highest_severity = "info"
                for _, record in ipairs(records) do
                    highest_severity = chooseNotamSeverity(highest_severity, record.severity)
                end
            end
            local px, py = proj_func(center_lat, center_lon, airport.lat, airport.lon, map_center_x, map_center_y, scale)
            if px and py then
                notam_screen_cache.airports[#notam_screen_cache.airports + 1] = {
                    kind = "notam_airport",
                    lat = airport.lat,
                    lon = airport.lon,
                    px = px,
                    py = py,
                    airport = airport,
                    count = #records,
                    severity = highest_severity,
                }
                projected_airports = projected_airports + 1
            end
        end
    end

    for _, record in ipairs(payload.notams.areas or {}) do
        payload_area_records = payload_area_records + 1
        if record.matches_route and record.center_lat ~= nil and record.center_lon ~= nil then
            payload_route_relevant_areas = payload_route_relevant_areas + 1
            local px, py = proj_func(center_lat, center_lon, record.center_lat, record.center_lon, map_center_x,
                map_center_y, scale)
            if px and py then
                notam_screen_cache.areas[#notam_screen_cache.areas + 1] = {
                    kind = "notam_area",
                    lat = record.center_lat,
                    lon = record.center_lon,
                    px = px,
                    py = py,
                    severity = notamTrim(record.severity) ~= "" and record.severity or "info",
                    record = record,
                    points = buildNotamCirclePoints(proj_func, center_lat, center_lon, map_center_x, map_center_y, scale,
                        record),
                }
                projected_areas = projected_areas + 1
            end
        end
    end

    if notam_log_state.payload_key ~= payload_key or notam_log_state.view_key ~= view_key then
        logNotamMap(string.format(
            "cache_build: proj=%s center=%.3f,%.3f range_km=%.1f payload_airport_records=%d payload_areas=%d route_relevant_areas=%d projected_airports=%d projected_areas=%d",
            tostring(map_view.projection),
            tonumber(center_lat) or 0,
            tonumber(center_lon) or 0,
            tonumber(map_view.range_km) or 0,
            payload_airport_records,
            payload_area_records,
            payload_route_relevant_areas,
            projected_airports,
            projected_areas
        ))
        notam_log_state.payload_key = payload_key
        notam_log_state.view_key = view_key
    end
end

function drawNotamLayers(center_lat, center_lon, map_center_x, map_center_y, scale, pan_offset_px_x, pan_offset_px_y,
                         allow_cache_build)
    local layer = getNotamLayer("simbrief_notams")
    if not layer or not layer.enabled then
        return
    end

    if allow_cache_build == false then
        if not notam_screen_cache.valid then
            return
        end
    else
        ensureNotamScreenCache(center_lat, center_lon, map_center_x, map_center_y, scale)
    end

    for _, item in ipairs(notam_screen_cache.areas or {}) do
        local palette = getNotamSeverityPalette(layer, item.severity)
        local shifted = {}
        for index = 1, #(item.points or {}), 2 do
            shifted[#shifted + 1] = item.points[index] + pan_offset_px_x
            shifted[#shifted + 1] = item.points[index + 1] + pan_offset_px_y
        end
        if #shifted >= 6 and palette.fill then
            sasl.gl.drawConvexPolygon(shifted, true, 1, palette.fill)
        end
        if #shifted >= 4 then
            sasl.gl.drawPolyLine(shifted, palette.line)
        end

        local px = item.px + pan_offset_px_x
        local py = item.py + pan_offset_px_y
        sasl.gl.drawCircle(px, py, 5, false, palette.line)
        sasl.gl.drawCircle(px, py, 2, true, palette.line)
    end

    for _, item in ipairs(notam_screen_cache.airports or {}) do
        local palette = getNotamSeverityPalette(layer, item.severity)
        local px = item.px + pan_offset_px_x
        local py = item.py + pan_offset_px_y
        sasl.gl.drawCircle(px, py, 7, false, palette.marker)
        sasl.gl.drawCircle(px, py, 2, true, palette.marker)
        drawMapText(font, px + 10, py + 4, string.format("%s (%d)", item.airport.icao or "APT", item.count), 9,
            false, false,
            TEXT_ALIGN_LEFT, palette.label)
    end
end

function findNearestNotamTarget(mx, my, max_dist)
    if isProjectedCacheInteractionSuppressed() then
        return nil
    end
    local layer = getNotamLayer("simbrief_notams")
    if not layer or not layer.enabled or not notam_screen_cache.valid then
        return nil
    end

    local _, _, scale = getProjectionParams()
    local offset_x, offset_y = getStaticCacheScreenOffsets(scale)
    local best = nil
    local best_d = max_dist or 20

    for _, item in ipairs(notam_screen_cache.airports or {}) do
        local px = item.px + offset_x
        local py = item.py + offset_y
        local d = pointDistance(px, py, mx, my)
        if d < best_d then
            best_d = d
            best = {
                kind = "notam_airport",
                lat = item.lat,
                lon = item.lon,
                airport = item.airport,
                count = item.count,
                severity = item.severity,
                px = px,
                py = py,
            }
        end
    end

    for _, item in ipairs(notam_screen_cache.areas or {}) do
        local px = item.px + offset_x
        local py = item.py + offset_y
        local d = pointDistance(px, py, mx, my)
        if d < best_d then
            best_d = d
            best = {
                kind = "notam_area",
                lat = item.lat,
                lon = item.lon,
                record = item.record,
                severity = item.severity,
                px = px,
                py = py,
            }
        end
    end

    return best
end

function getNotamLayer(layer_id)
    for _, layer in ipairs(notam_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end

function toggleNotamLayer(layer_id)
    local layer = getNotamLayer(layer_id)
    if not layer then
        return nil
    end
    layer.enabled = not layer.enabled
    invalidateMapCaches({ "notam_screen" })
    return layer.enabled
end
