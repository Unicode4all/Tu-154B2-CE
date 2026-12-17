--------------------------------------------------------------------------------
-- Flight Planner Map - info tool and route infobox
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The right-click info picker (any tool; input.lua turns a right click into selectInfoAt,
-- a right drag into a pan). A click collects EVERY feature under the cursor (navaids, FPLN
-- waypoints, airway segments, procedure legs, NOTAMs, airport-surface elements), nearest
-- first, into info_state.candidates; clicking the same spot again (or the card's arrows)
-- steps through them; a click on empty map clears the card. Hover (pan tool only) rings
-- the feature a click would pick.
--
-- The selection is shown in a docked card under the top-right corner (left of the
-- toolbar), never over the feature itself. The card has a header (ident, kind, close), a subtitle, a candidate stepper, a scrollable body of sections (key/value rows
-- and wrapped paragraphs) and action buttons (centre map, add to / remove from the
-- flight plan, copy coordinates).
--
-- Highlights are projected live from each target's lat/lon every frame, so they stay on
-- the feature through pans, zooms and cache rebuilds.
--
-- collectInfoCandidates / selectInfoAt / clearInfoSelection / cycleInfoCandidate
-- buildInfoModel : target -> { badge, title, subtitle, sections, lat, lon, actions }
-- drawInfoHighlight (masked live overlay) / drawInfoCard (top chrome, from draw())
-- handleInfoCardMouseDown / Wheel / updateInfoCardHover : input.lua delegates here
-- route_info_state.draw (state.lua table, method attached here) : the collapsible NVU infobox.
--------------------------------------------------------------------------------

info_groundspeed_ref = globalPropertyf("sim/flightmodel/position/groundspeed")

local FT_PER_M = 3.28084
local KM_PER_NM = 1.852

--------------------------------------------------------------------------------
-- Route infobox (NVU summary, top-right corner)
--------------------------------------------------------------------------------

route_info_state.formatCoord = function(lat, lon)
    if lat == nil or lon == nil then
        return "-"
    end
    local lat_hem = lat >= 0 and "N" or "S"
    local lon_hem = lon >= 0 and "E" or "W"
    return string.format("%.3f%s %.3f%s", math.abs(lat), lat_hem, math.abs(lon), lon_hem)
end

route_info_state.formatDeg = function(value)
    if value == nil then
        return "-"
    end
    return string.format("%.2f°", value)
end

route_info_state.getStats = function()
    local legs = (nvu_navplan and nvu_navplan.Legs) or nil
    local leg_count = legs and #legs or 0
    local total_distance_km = 0
    if legs then
        for _, leg in ipairs(legs) do
            total_distance_km = total_distance_km + (tonumber(leg.S) or 0)
        end
    end

    local ac_lat = get(latitude)
    local ac_lon = get(longitude)
    local start_lat, start_lon = resolveNVURouteStart(legs, ac_lat, ac_lon)

    local end_lat, end_lon
    if legs and #legs > 0 then
        local last_leg = legs[#legs]
        if last_leg.endLat and last_leg.endLon then
            end_lat = last_leg.endLat
            end_lon = last_leg.endLon
        elseif normal_fpln and normal_fpln.waypoints and normal_fpln.waypoints[#normal_fpln.waypoints] then
            local wp = normal_fpln.waypoints[#normal_fpln.waypoints]
            end_lat = wp.lat
            end_lon = wp.lon
        end
    elseif normal_fpln and normal_fpln.waypoints and normal_fpln.waypoints[#normal_fpln.waypoints] then
        local wp = normal_fpln.waypoints[#normal_fpln.waypoints]
        end_lat = wp.lat
        end_lon = wp.lon
    end

    local calc_mode = (nvu_navplan and nvu_navplan.calcMode) or "soviet"
    if calc_mode ~= "xnvu" then
        calc_mode = "soviet"
    end

    return {
        leg_count = leg_count,
        total_distance_km = total_distance_km,
        start_lat = start_lat,
        start_lon = start_lon,
        end_lat = end_lat,
        end_lon = end_lon,
        calc_mode = calc_mode,
        vilka = nvu_navplan and nvu_navplan.vilka or nil,
        total_sigma = nvu_navplan and nvu_navplan.total_sigma or nil,
        magvar_departure = nvu_navplan and nvu_navplan.magvar_departure or nil,
        magvar_arrival = nvu_navplan and nvu_navplan.magvar_arrival or nil,
    }
end

--------------------------------------------------------------------------------
-- Formatting (metres first, feet / NM / kt in parentheses)
--------------------------------------------------------------------------------

local function normDeg(deg)
    return (deg % 360 + 360) % 360
end

-- Magnetic variation at a point, east positive (X-Plane reports it west positive).
local function eastVariation(lat, lon)
    return -(sasl.getMagneticVariation(lat, lon) or 0)
end

local function fmtCourse(true_deg, east_var)
    local mag = normDeg(true_deg - (east_var or 0))
    return string.format("%03.0f° %s  ·  %03.0f° %s", mag, t("map.info.mag"), normDeg(true_deg), t("map.info.true"))
end

local function fmtVariation(east_var)
    return string.format("%.1f° %s", math.abs(east_var), east_var >= 0 and t("map.info.east") or t("map.info.west"))
end

local function fmtKm(km)
    if km < 10 then
        return string.format("%.2f km  (%.2f NM)", km, km / KM_PER_NM)
    end
    return string.format("%.1f km  (%.1f NM)", km, km / KM_PER_NM)
end

local function fmtMetres(m)
    return string.format("%d m  (%d ft)", math.floor(m + 0.5), math.floor(m * FT_PER_M + 0.5))
end

local function fmtFeetAsMetres(ft)
    return string.format("%d m  (%d ft)", math.floor(ft / FT_PER_M + 0.5), math.floor(ft + 0.5))
end

local function fmtFrequency(nav, nav_type)
    local freq = tonumber(nav.freq) or 0
    if freq <= 0 then return nil end
    if nav_type == NAV_VOR then
        -- X-Plane stores VHF frequencies in 10 kHz units (11430 = 114.30 MHz)
        return string.format("%.2f MHz", freq > 1000 and freq / 100 or freq)
    elseif nav_type == NAV_VLF_ALPHA or nav_type == NAV_VLF_OMEGA then
        return string.format("%.2f kHz", freq)
    elseif nav_type == NAV_RSBN then
        return nil -- RSBN is tuned by channel
    end
    return string.format("%d kHz", math.floor(freq + 0.5))
end

local function fmtCoordValues(lat, lon)
    local lines = formatCursorCoords(lat, lon) or {}
    local function strip(s) return s and (string.gsub(s, "^%a+:%s*", "")) or "-" end
    return strip(lines[1]), strip(lines[2])
end

local function fmtAltitudeConstraint(constraints)
    local desc = tostring(constraints.altitudeDescriptor or "")
    local a1, a2 = tonumber(constraints.altitude1), tonumber(constraints.altitude2)
    if a1 and a2 then
        return string.format("%s – %s", fmtFeetAsMetres(math.min(a1, a2)), fmtFeetAsMetres(math.max(a1, a2)))
    end
    local alt = a1 or a2
    if not alt then return nil end
    local prefix = ""
    if desc == "+" then
        prefix = t("map.info.at_or_above") .. " "
    elseif desc == "-" then
        prefix = t("map.info.at_or_below") .. " "
    end
    return prefix .. fmtFeetAsMetres(alt)
end

local function trimText(s)
    return notamTrim(s)
end

local function navTypeBadge(nav_type, nav)
    if nav_type == NAV_VOR then return (nav and nav.hasDME) and "VOR/DME" or "VOR" end
    if nav_type == NAV_NDB then return "NDB" end
    if nav_type == NAV_FIX then return "FIX" end
    if nav_type == NAV_AIRPORT then return t("map.info.badge.apt") end
    if nav_type == NAV_RSBN then return t("map.info.badge.rsbn") end
    if nav_type == NAV_VLF_ALPHA then return "ALPHA" end
    if nav_type == NAV_VLF_OMEGA then return "OMEGA" end
    return "NAV"
end


local SURFACE_TYPE_KEYS = { [1] = "asphalt", [2] = "concrete", [3] = "grass", [4] = "dirt", [5] = "gravel",
    [12] = "lakebed", [13] = "water" }

local function surfaceTypeText(code)
    local key = SURFACE_TYPE_KEYS[tonumber(code) or -1]
    return key and t("map.info.surface_type." .. key) or airportSurfaceTypeText(code)
end

local function lightingText(code)
    code = tonumber(code) or 0
    if code <= 2 then
        return t("map.info.lighting_type." .. math.max(0, code))
    end
    return airportSurfaceLightingText(code)
end

local function directionText(direction)
    local value = string.lower(tostring(direction or ""))
    if not airportSurfaceIsDirected(direction) then
        return t("map.info.dir.both")
    elseif value == "reverse" or value == "backward" then
        return t("map.info.dir.reverse")
    elseif value == "oneway" or value == "one_way" or value == "forward" then
        return t("map.info.dir.oneway")
    end
    return tostring(direction)
end

--------------------------------------------------------------------------------
-- Info model: one target -> card content
--------------------------------------------------------------------------------
-- rows: { k = key, v = value } | { para = text } | { para = text, dim = true }

local function addRow(rows, key, value)
    if value ~= nil and value ~= "" then
        rows[#rows + 1] = { k = t(key), v = tostring(value) }
    end
end

local function addSection(model, title_key, rows, raw_title)
    if rows and #rows > 0 then
        model.sections[#model.sections + 1] = { title = raw_title or t(title_key), rows = rows }
    end
end

local function airportLine(airport)
    local icao = tostring(airport.icao or "")
    local name = trimText(airport.name)
    if name ~= "" and name ~= icao then
        return string.format("%s  ·  %s", icao, name)
    end
    return icao
end

-- Bearing / distance / ETE from the aircraft, and the radial for a VOR.
local function aircraftSection(model, lat, lon, vor_east_var)
    local ac_lat, ac_lon = get(latitude), get(longitude)
    if not ac_lat or not ac_lon or not lat or not lon then return end
    local dist_km = geodesic.haversineDistance(ac_lat, ac_lon, lat, lon) or 0
    local rows = {}
    if dist_km >= 0.05 then
        local brg = initialBearing(ac_lat, ac_lon, lat, lon) or 0
        addRow(rows, "map.info.brg", fmtCourse(brg, eastVariation(ac_lat, ac_lon)))
        if vor_east_var then
            local qdr = initialBearing(lat, lon, ac_lat, ac_lon) or 0
            addRow(rows, "map.info.radial", string.format("%03.0f°", normDeg(qdr - vor_east_var)))
        end
    end
    addRow(rows, "map.info.dist", fmtKm(dist_km))
    local gs = get(info_groundspeed_ref) or 0 -- m/s
    if gs > 30 and dist_km >= 0.5 then
        local minutes = dist_km * 1000 / gs / 60
        addRow(rows, "map.info.ete", string.format("%d:%02d", math.floor(minutes / 60), math.floor(minutes % 60)))
    end
    addSection(model, "map.info.section.aircraft", rows)
end

local function positionSection(model, lat, lon)
    if not lat or not lon then return end
    local lat_s, lon_s = fmtCoordValues(lat, lon)
    local rows = {}
    addRow(rows, "map.info.lat", lat_s)
    addRow(rows, "map.info.lon", lon_s)
    addRow(rows, "map.info.var", fmtVariation(eastVariation(lat, lon)))
    addSection(model, "map.info.section.position", rows)
end

local function buildNavaidModel(model, target)
    local nav = target.nav or {}
    local nav_type = nav.type or target.nav_type
    model.badge = navTypeBadge(nav_type, nav)
    model.title = tostring(nav.id or target.id or "?")
    model.subtitle = trimText(nav.name) ~= model.title and trimText(nav.name) or ""
    model.lat, model.lon = nav.lat or target.lat, nav.lon or target.lon
    model.ident = model.title

    local rows = {}
    addRow(rows, "map.info.freq", fmtFrequency(nav, nav_type))
    if nav_type == NAV_RSBN then
        addRow(rows, "map.info.channel", nav.channel or nav.freq)
    end
    if nav_type == NAV_VOR then
        addRow(rows, "map.info.dme", nav.hasDME and t("map.info.yes") or t("map.info.no"))
    end
    local alt = tonumber(nav.alt)
    if alt and alt ~= 0 then
        -- XPLMGetNavAidInfo heights and the RSBN catalogue are metres; only airports the
        -- navaid database parsed itself from custom-scenery apt.dat headers are feet
        addRow(rows, "map.info.elev", nav.source == "custom_scenery" and fmtFeetAsMetres(alt) or fmtMetres(alt))
    end
    local vor_east_var = nil
    if nav_type == NAV_VOR then
        -- earth_nav.dat keeps the VOR's slaved variation (east positive) in `heading`
        local slaved = tonumber(nav.heading)
        vor_east_var = (slaved and slaved ~= 0) and slaved or eastVariation(model.lat, model.lon)
        addRow(rows, "map.info.slaved_var", fmtVariation(vor_east_var))
    end
    if nav.power then
        addRow(rows, "map.info.power", string.format("%s kW", tostring(nav.power)))
    end
    addSection(model, "map.info.section.station", rows)
    aircraftSection(model, model.lat, model.lon, vor_east_var)
    positionSection(model, model.lat, model.lon)
    model.actions = { "center", "add_fpln", "copy" }
end

local function buildFplnWaypointModel(model, target)
    local wps = (normal_fpln and normal_fpln.waypoints) or {}
    local idx = tonumber(target.wp_index) or 0
    local wp = wps[idx]
    if not wp or wp.lat ~= target.lat or wp.lon ~= target.lon then
        wp = { name = target.name, lat = target.lat, lon = target.lon }
        idx = 0
    end
    model.badge = t("map.info.badge.wpt")
    model.title = tostring(wp.name or "?")
    model.subtitle = idx > 0 and t("map.info.wp_of", { i = idx, n = #wps }) or ""
    model.lat, model.lon = wp.lat, wp.lon
    model.ident = model.title

    local rows = {}
    local prev, nxt = idx > 1 and wps[idx - 1] or nil, idx > 0 and wps[idx + 1] or nil
    if prev and prev.lat and prev.lon then
        local crs = initialBearing(prev.lat, prev.lon, wp.lat, wp.lon) or 0
        addRow(rows, "map.info.from", tostring(prev.name or idx - 1))
        addRow(rows, "map.info.via", trimText(wp.via))
        addRow(rows, "map.info.course", fmtCourse(crs, eastVariation(prev.lat, prev.lon)))
        addRow(rows, "map.info.length", fmtKm(geodesic.haversineDistance(prev.lat, prev.lon, wp.lat, wp.lon) or 0))
    end
    if idx > 1 then
        local cum = 0
        for i = 2, idx do
            local a, b = wps[i - 1], wps[i]
            if a.lat and b.lat then
                cum = cum + (geodesic.haversineDistance(a.lat, a.lon, b.lat, b.lon) or 0)
            end
        end
        addRow(rows, "map.info.cum_dist", fmtKm(cum))
    end
    addSection(model, "map.info.section.inbound", rows)

    rows = {}
    if nxt and nxt.lat and nxt.lon then
        local crs = initialBearing(wp.lat, wp.lon, nxt.lat, nxt.lon) or 0
        addRow(rows, "map.info.to", tostring(nxt.name or idx + 1))
        addRow(rows, "map.info.via", trimText(nxt.via))
        addRow(rows, "map.info.course", fmtCourse(crs, eastVariation(wp.lat, wp.lon)))
        addRow(rows, "map.info.length", fmtKm(geodesic.haversineDistance(wp.lat, wp.lon, nxt.lat, nxt.lon) or 0))
    end
    addSection(model, "map.info.section.outbound", rows)

    aircraftSection(model, model.lat, model.lon)
    positionSection(model, model.lat, model.lon)
    model.wp_index = idx
    model.actions = idx > 0 and { "center", "remove_fpln", "copy" } or { "center", "copy" }
end

local function buildAirwayModel(model, target)
    local seg = target.seg or {}
    model.badge = t("map.info.badge.awy")
    model.title = trimText(seg.airwayNames) ~= "" and trimText(seg.airwayNames) or t("map.info.badge.awy")
    model.subtitle = seg.level == 2 and t("map.info.airway_high") or t("map.info.airway_low")

    local rows = {}
    addRow(rows, "map.info.from", seg.startId)
    addRow(rows, "map.info.to", seg.endId)
    if seg.startLat and seg.startLon and seg.endLat and seg.endLon then
        local crs = initialBearing(seg.startLat, seg.startLon, seg.endLat, seg.endLon) or 0
        local back = initialBearing(seg.endLat, seg.endLon, seg.startLat, seg.startLon) or 0
        addRow(rows, "map.info.course", fmtCourse(crs, eastVariation(seg.startLat, seg.startLon)))
        addRow(rows, "map.info.reverse_course", fmtCourse(back, eastVariation(seg.endLat, seg.endLon)))
        addRow(rows, "map.info.length", fmtKm(geodesic.haversineDistance(seg.startLat, seg.startLon,
            seg.endLat, seg.endLon) or 0))
        model.lat = (seg.startLat + seg.endLat) * 0.5
        model.lon = (seg.startLon + seg.endLon) * 0.5
    end
    if seg.direction and seg.direction ~= "" and seg.direction ~= "N" then
        addRow(rows, "map.info.direction", tostring(seg.direction) == "F" and
            t("map.info.dir.oneway") or tostring(seg.direction) == "B" and t("map.info.dir.reverse") or
            tostring(seg.direction))
    end
    addSection(model, "map.info.section.segment", rows)
    model.actions = { "center", "copy" }
end

local function buildProcedureLegModel(model, target)
    local leg = target.leg or {}
    local raw = leg.raw or {}
    local procedure = target.procedure or leg.procedure or {}
    model.badge = trimText(procedure.kind) ~= "" and string.upper(trimText(procedure.kind)) or
        t("map.info.badge.proc")
    model.title = tostring(procedure.ident or "?")
    local path = tostring(leg.pathTerminator or raw.pathTerminator or "")
    local fix = trimText(leg.fix)
    model.subtitle = (target.missed and (t("map.info.missed") .. "  ·  ") or "") ..
        path .. (fix ~= "" and ("  →  " .. fix) or "")

    local rows = {}
    addRow(rows, "map.info.path", path)
    addRow(rows, "map.info.fix", fix)
    addRow(rows, "map.info.navaid", trimText(leg.navaid))
    if tonumber(leg.course) then
        addRow(rows, "map.info.course", string.format("%03.0f° %s", normDeg(tonumber(leg.course)), t("map.info.mag")))
    end
    if tonumber(leg.distance) then
        addRow(rows, "map.info.length", fmtKm(tonumber(leg.distance) * KM_PER_NM))
    end
    local constraints = leg.constraints or {}
    addRow(rows, "map.info.altitude", fmtAltitudeConstraint(constraints))
    if tonumber(constraints.speedLimit) then
        local kt = tonumber(constraints.speedLimit)
        addRow(rows, "map.info.speed", string.format("%d km/h  (%d kt)", math.floor(kt * KM_PER_NM + 0.5), kt))
    end
    if tonumber(constraints.verticalAngle) then
        addRow(rows, "map.info.vpa", string.format("%.1f°", math.abs(tonumber(constraints.verticalAngle))))
    end
    addRow(rows, "map.info.nav_spec", (procedure.isRNAV or raw.routeType == "5") and "RNAV / RNP" or
        tostring(procedure.classification or t("map.info.conventional")))
    addSection(model, "map.info.section.leg", rows)

    model.lat, model.lon = target.lat, target.lon
    local fix_point = leg.geometry and leg.geometry.points and leg.geometry.points[#leg.geometry.points]
    if fix_point and fix_point.lat and fix_point.lon then
        model.lat, model.lon = fix_point.lat, fix_point.lon
    end
    model.ident = fix ~= "" and fix or nil
    aircraftSection(model, model.lat, model.lon)
    positionSection(model, model.lat, model.lon)
    model.actions = { "center", "copy" }
end

local function buildRunwayModel(model, target)
    local airport = target.airport or {}
    local runway = target.runway or {}
    model.badge = t("map.info.badge.rwy")
    model.title = string.format("%s / %s", tostring(runway.id1 or "?"), tostring(runway.id2 or "?"))
    model.subtitle = airportLine(airport)
    model.lat, model.lon = target.lat, target.lon

    local rows = {}
    addRow(rows, "map.info.length", fmtMetres(tonumber(runway.length) or 0))
    addRow(rows, "map.info.width", fmtMetres(tonumber(runway.width_m) or 0))
    addRow(rows, "map.info.surface", surfaceTypeText(runway.surfaceType))
    if runway.lat1 and runway.lon1 and runway.lat2 and runway.lon2 then
        local crs = initialBearing(runway.lat1, runway.lon1, runway.lat2, runway.lon2) or 0
        addRow(rows, "map.info.heading", fmtCourse(crs, eastVariation(runway.lat1, runway.lon1)))
    elseif tonumber(runway.heading) then
        addRow(rows, "map.info.heading", string.format("%03.0f° %s", tonumber(runway.heading), t("map.info.true")))
    end
    addRow(rows, "map.info.lighting", lightingText(runway.lightingCode))
    if (runway.displaced1_m or 0) > 0 or (runway.displaced2_m or 0) > 0 then
        addRow(rows, "map.info.displaced", string.format("%d / %d m",
            math.floor(tonumber(runway.displaced1_m) or 0), math.floor(tonumber(runway.displaced2_m) or 0)))
    end
    if (runway.stopway1_m or 0) > 0 or (runway.stopway2_m or 0) > 0 then
        addRow(rows, "map.info.stopway", string.format("%d / %d m",
            math.floor(tonumber(runway.stopway1_m) or 0), math.floor(tonumber(runway.stopway2_m) or 0)))
    end
    addSection(model, "map.info.section.runway", rows)
    aircraftSection(model, model.lat, model.lon)
    model.actions = { "center", "copy" }
end

local function buildTaxiwayModel(model, target)
    local airport = target.airport or {}
    local edge = target.edge or {}
    model.badge = edge.isRunway and t("map.info.badge.rwy") or t("map.info.badge.twy")
    model.title = trimText(edge.name) ~= "" and trimText(edge.name) or t("map.info.badge.twy")
    model.subtitle = airportLine(airport)
    model.lat, model.lon = target.lat, target.lon

    local rows = {}
    addRow(rows, "map.info.type", trimText(edge.edgeType))
    addRow(rows, "map.info.direction", directionText(edge.direction))
    if edge.isRunway then
        rows[#rows + 1] = { para = t("map.info.runway_segment"), dim = true }
    end
    for _, restriction in ipairs(edge.active or {}) do
        addRow(rows, "map.info.restriction", string.format("%s: %s", tostring(restriction.mode or "?"),
            tostring(restriction.runways or "")))
    end
    addSection(model, "map.info.section.details", rows)
    model.actions = { "center", "copy" }
end

local function buildStandModel(model, target)
    local airport = target.airport or {}
    local stand = target.stand or {}
    model.badge = t("map.info.badge.stand")
    model.title = trimText(stand.name) ~= "" and trimText(stand.name) or "—"
    model.subtitle = airportLine(airport)
    model.lat, model.lon = target.lat, target.lon

    local rows = {}
    addRow(rows, "map.info.type", trimText(stand.parkingType))
    addRow(rows, "map.info.size", trimText(stand.sizeCode))
    addRow(rows, "map.info.ops", trimText(stand.operationType))
    addRow(rows, "map.info.classes", trimText(stand.aircraftClasses))
    addRow(rows, "map.info.airlines", trimText(stand.airlines))
    if tonumber(stand.heading) then
        addRow(rows, "map.info.heading", fmtCourse(tonumber(stand.heading), eastVariation(model.lat, model.lon)))
    end
    addSection(model, "map.info.section.details", rows)
    positionSection(model, model.lat, model.lon)
    model.actions = { "center", "copy" }
end

local function notamRecordRows(record, default_icao)
    local rows = {}
    local meta = buildNotamMetaLine(record, default_icao)
    if meta ~= "" then rows[#rows + 1] = { para = meta, dim = true } end
    local window = trimText(record.display_window)
    if window ~= "" then rows[#rows + 1] = { para = window, dim = true } end
    addRow(rows, "map.info.schedule", trimText(record.schedule))
    local text = trimText(record.text)
    if text == "" then text = trimText(record.raw) end
    if text ~= "" then rows[#rows + 1] = { para = text } end
    return rows
end

local function buildNotamAirportModel(model, target)
    local airport = target.airport or {}
    local icao = trimText(airport.icao)
    model.badge = "NOTAM"
    model.title = icao ~= "" and icao or "NOTAM"
    model.subtitle = trimText(airport.name) ~= icao and trimText(airport.name) or ""
    model.lat, model.lon = target.lat, target.lon

    local rows = {}
    addRow(rows, "map.info.records", tonumber(target.count) or #(airport.records or {}))
    addRow(rows, "map.info.severity", getNotamSeverityLabel(target.severity or airport.highest_severity))
    addSection(model, "map.info.section.summary", rows)
    for _, record in ipairs(airport.records or {}) do
        local header = trimText(record.display_title)
        if header == "" then header = trimText(record.id) end
        if header == "" then header = "NOTAM" end
        addSection(model, nil, notamRecordRows(record, icao),
            string.format("%s  [%s]", header, getNotamSeverityLabel(record.severity)))
    end
    model.actions = { "center", "copy" }
end

local function buildNotamAreaModel(model, target)
    local record = target.record or {}
    model.badge = "NOTAM"
    model.title = trimText(record.id) ~= "" and trimText(record.id) or "NOTAM"
    model.subtitle = trimText(record.display_title)
    model.lat, model.lon = target.lat, target.lon

    local rows = {}
    addRow(rows, "map.info.severity", getNotamSeverityLabel(record.severity))
    for _, row in ipairs(notamRecordRows(record, record.icao)) do
        rows[#rows + 1] = row
    end
    addSection(model, "map.info.section.notam", rows)
    model.actions = { "center", "copy" }
end

local MODEL_BUILDERS = {
    navaid = buildNavaidModel,
    fpln_wp = buildFplnWaypointModel,
    airway = buildAirwayModel,
    procedure_leg = buildProcedureLegModel,
    airport_surface_runway = buildRunwayModel,
    airport_surface_taxiway = buildTaxiwayModel,
    airport_surface_stand = buildStandModel,
    notam_airport = buildNotamAirportModel,
    notam_area = buildNotamAreaModel,
}

function buildInfoModel(target)
    local model = { badge = "", title = "", subtitle = "", sections = {}, actions = {} }
    local builder = target and MODEL_BUILDERS[target.kind]
    if builder then
        builder(model, target)
    end
    return model
end

-- One-line label for a candidate (stepper row).
local function candidateLabel(target)
    local model = buildInfoModel(target)
    return model.badge .. "  " .. model.title
end

--------------------------------------------------------------------------------
-- Candidate picking
--------------------------------------------------------------------------------

local function addPoint(out, cand, px, py, mx, my, radius)
    if not isValidPoint(px, py) then return end
    local d = pointDistance(px, py, mx, my)
    if d <= radius then
        cand.dist, cand.sort_d, cand.px, cand.py = d, d, px, py
        out[#out + 1] = cand
    end
end

-- Identity of a candidate, so re-clicking the same spot can step through the list and a
-- hover over the selected feature does not draw a second ring.
function infoTargetKey(target)
    if not target then return "" end
    local k = target.kind
    if k == "navaid" then
        return string.format("nav:%s:%s:%.5f:%.5f", tostring(target.nav_type), tostring(target.id),
            target.lat or 0, target.lon or 0)
    elseif k == "fpln_wp" then
        return string.format("wp:%s:%.5f:%.5f", tostring(target.wp_index), target.lat or 0, target.lon or 0)
    elseif k == "airway" then
        local s = target.seg or {}
        return string.format("awy:%s:%s:%s", tostring(s.startId), tostring(s.endId), tostring(s.level))
    elseif k == "procedure_leg" then
        return "proc:" .. tostring(target.leg)
    elseif k == "airport_surface_runway" then
        return "rwy:" .. tostring(target.runway)
    elseif k == "airport_surface_taxiway" then
        return "twy:" .. tostring(target.edge)
    elseif k == "airport_surface_stand" then
        return "stand:" .. tostring(target.stand)
    elseif k == "notam_airport" then
        return "notam_apt:" .. tostring(target.airport)
    elseif k == "notam_area" then
        return "notam_area:" .. tostring(target.record)
    end
    return tostring(k)
end

function collectInfoCandidates(mx, my)
    local out = {}
    if isProjectedCacheInteractionSuppressed() then
        return out
    end
    local _, _, scale = getProjectionParams()
    local ox, oy = getStaticCacheScreenOffsets(scale)

    collectAirportSurfaceTargets(mx, my, out)

    if navaid_screen_cache.valid then
        for _, layer in pairs(navaid_screen_cache.layers or {}) do
            for _, item in ipairs(layer.items or {}) do
                if item.px and item.py and item.lat and item.lon then
                    addPoint(out, {
                        kind = "navaid", lat = item.lat, lon = item.lon, id = item.id,
                        nav_type = item.type, nav = item.nav or {},
                    }, item.px + ox, item.py + oy, mx, my, INFO_PICK_RADIUS_PX)
                end
            end
        end
    end

    if route_screen_cache.valid and (route_screen_cache.waypoint_count or 0) > 0 then
        for i, leg in pairs(route_screen_cache.legs) do
            if leg and leg.wp_px and leg.wp_py and leg.wp_lat and leg.wp_lon then
                addPoint(out, { kind = "fpln_wp", lat = leg.wp_lat, lon = leg.wp_lon, name = leg.wp_name, wp_index = i },
                    leg.wp_px + ox, leg.wp_py + oy, mx, my, INFO_PICK_RADIUS_PX)
            end
        end
    end

    -- Procedure segments are cached in routes-layer bake coordinates, which already
    -- include the pan at bake time: swap it for the current pan.
    local routes_layer = map_layers.routes
    local bake_dx = routes_layer and routes_layer.baked_pan_x and routes_layer.baked_pan_x * scale or 0
    local bake_dy = routes_layer and routes_layer.baked_pan_y and routes_layer.baked_pan_y * scale or 0
    local seen_legs = {}
    for _, seg in ipairs((procedure_screen_cache and procedure_screen_cache.segments) or {}) do
        if seg.x1 and seg.leg then
            local d = pointToSegmentDistance(mx, my, seg.x1 + ox - bake_dx, seg.y1 + oy - bake_dy,
                seg.x2 + ox - bake_dx, seg.y2 + oy - bake_dy)
            if d <= INFO_SEGMENT_RADIUS_PX then
                local prev = seen_legs[seg.leg]
                if not prev or d < prev.dist then
                    local cand = prev or {}
                    cand.kind, cand.leg, cand.procedure, cand.missed = "procedure_leg", seg.leg, seg.procedure,
                        seg.missed == true
                    cand.lat, cand.lon = seg.mid_lat, seg.mid_lon
                    cand.dist, cand.sort_d = d, d + INFO_LINE_PENALTY_PX
                    if not prev then
                        seen_legs[seg.leg] = cand
                        out[#out + 1] = cand
                    end
                end
            end
        end
    end

    if airway_screen_cache.valid then
        local seen = {}
        for _, layer in pairs(airway_screen_cache.layers or {}) do
            for _, seg in ipairs(layer.segments or {}) do
                local d = pointToSegmentDistance(mx, my, seg.x1 + ox, seg.y1 + oy, seg.x2 + ox, seg.y2 + oy)
                if d <= INFO_SEGMENT_RADIUS_PX then
                    local cand = { kind = "airway", seg = seg, dist = d, sort_d = d + INFO_LINE_PENALTY_PX }
                    local key = infoTargetKey(cand)
                    if not seen[key] then
                        seen[key] = true
                        out[#out + 1] = cand
                    end
                end
            end
        end
    end

    local notam_layer = getNotamLayer("simbrief_notams")
    if notam_layer and notam_layer.enabled and notam_screen_cache.valid then
        for _, item in ipairs(notam_screen_cache.airports or {}) do
            addPoint(out, {
                kind = "notam_airport", lat = item.lat, lon = item.lon, airport = item.airport,
                count = item.count, severity = item.severity,
            }, item.px + ox, item.py + oy, mx, my, INFO_PICK_RADIUS_PX)
        end
        for _, item in ipairs(notam_screen_cache.areas or {}) do
            addPoint(out, { kind = "notam_area", lat = item.lat, lon = item.lon, record = item.record,
                severity = item.severity }, item.px + ox, item.py + oy, mx, my, INFO_PICK_RADIUS_PX)
        end
    end

    table.sort(out, function(a, b) return (a.sort_d or a.dist or 0) < (b.sort_d or b.dist or 0) end)
    while #out > INFO_MAX_CANDIDATES do
        table.remove(out)
    end
    return out
end

local function resetInfoCard()
    info_state.scroll = 0
    info_state.layout = false
    info_state.layout_key = false
end

local function setInfoIndex(index)
    local n = #info_state.candidates
    if n == 0 then
        clearInfoSelection()
        return
    end
    info_state.index = ((index - 1) % n) + 1
    info_state.target = info_state.candidates[info_state.index]
    info_state.active = true
    resetInfoCard()
end

-- Clear the selection; with kind_prefix, only if the shown target is of that kind
-- (e.g. "airport_surface_" when the surface layer is switched off).
function clearInfoSelection(kind_prefix)
    local target = info_state.target
    if kind_prefix and not (target and string.sub(tostring(target.kind), 1, #kind_prefix) == kind_prefix) then
        return
    end
    info_state.active = false
    info_state.target = false
    info_state.candidates = {}
    info_state.index = 1
    info_state.hover = false
    resetInfoCard()
end

function cycleInfoCandidate(delta)
    if #info_state.candidates > 1 then
        setInfoIndex(info_state.index + delta)
    end
end

-- Right click at (mx, my). A second click on the same spot steps to the next
-- overlapping feature instead of re-picking the nearest.
function selectInfoAt(mx, my)
    if info_state.active and #info_state.candidates > 1 and
        pointDistance(mx, my, info_state.click_x, info_state.click_y) <= 3 then
        cycleInfoCandidate(1)
        return
    end
    info_state.click_x, info_state.click_y = mx, my
    info_state.candidates = collectInfoCandidates(mx, my)
    info_state.hover = false
    setInfoIndex(1)
end

-- Hover ring under the cursor (pan tool only). Skips the rescan for sub-2 px moves.
function updateInfoHover(mx, my)
    if pointDistance(mx, my, info_state.hover_x, info_state.hover_y) < 2 then
        return
    end
    info_state.hover_x, info_state.hover_y = mx, my
    local list = collectInfoCandidates(mx, my)
    info_state.hover = list[1] or false
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------

local function infoStatus(text)
    local set_status = rawget(_G, "setStatusLine")
    if set_status then
        set_status(text)
    end
end

local function copyInfoCoordinates(model)
    local lat_s, lon_s = fmtCoordValues(model.lat, model.lon)
    local text = string.format("%s %s", lat_s, lon_s)
    if model.ident and model.ident ~= "" then
        text = model.ident .. " " .. text
    end
    if sasl.setClipboardText then
        sasl.setClipboardText(text)
    end
    infoStatus(t("map.info.copied", { text = text }))
end

function runInfoAction(action_id)
    local target = info_state.target
    if not target then return end
    local model = buildInfoModel(target)
    if action_id == "center" and model.lat and model.lon then
        centerMapOnPoint(model.lat, model.lon)
    elseif action_id == "copy" and model.lat and model.lon then
        copyInfoCoordinates(model)
    elseif action_id == "add_fpln" and model.lat and model.lon then
        appendFplnWaypoint(model.ident, model.lat, model.lon)
    elseif action_id == "remove_fpln" and (model.wp_index or 0) > 0 then
        local wps = normal_fpln.waypoints
        local removed = table.remove(wps, model.wp_index)
        local updateVia = rawget(_G, "updateFplnViaFields")
        if updateVia then
            updateVia()
        end
        infoStatus(t("map.info.removed", { name = tostring(removed and removed.name or "") }))
        clearInfoSelection()
        markStaticMapDirty()
    end
end

--------------------------------------------------------------------------------
-- Highlight (live overlay, projected from lat/lon every frame)
--------------------------------------------------------------------------------

local function projectLatLon(lat, lon)
    if not lat or not lon then return nil end
    local center_lat, center_lon, scale, eff_x, eff_y, _, _, _, _, proj_func = getProjectionParams()
    local px, py = proj_func(center_lat, center_lon, lat, lon, eff_x, eff_y, scale)
    if px and py and isValidPoint(px, py) then
        return px, py
    end
    return nil
end

local function drawProjectedPath(points, width, color)
    local prev_x, prev_y
    for _, p in ipairs(points) do
        local px, py = projectLatLon(p.lat, p.lon)
        if px and prev_x then
            sasl.gl.drawWideLine(prev_x, prev_y, px, py, width, color)
        end
        prev_x, prev_y = px, py
    end
end

local function drawGreatCircle(lat1, lon1, lat2, lon2, width, color)
    local n = math.max(2, math.min(48, getArcSegments(lat1, lon1, lat2, lon2) or 8))
    drawProjectedPath(subdivideGreatCircle(lat1, lon1, lat2, lon2, n), width, color)
end

local function drawRing(lat, lon, color, r)
    local px, py = projectLatLon(lat, lon)
    if not px then return end
    sasl.gl.drawCircle(px, py, r, false, color)
    sasl.gl.drawCircle(px, py, r + 1, false, color)
end

local function drawTargetShape(tgt, color, width, ring_r)
    local k = tgt.kind
    if k == "airway" and tgt.seg and tgt.seg.startLat and tgt.seg.endLat then
        local s = tgt.seg
        drawGreatCircle(s.startLat, s.startLon, s.endLat, s.endLon, width, color)
    elseif k == "procedure_leg" and tgt.leg then
        local arc = tgt.leg.kind == "arc" and gis.buildArcRenderPoints and gis.buildArcRenderPoints(tgt.leg)
        local points = (arc and arc.points) or (tgt.leg.geometry and tgt.leg.geometry.points) or {}
        if #points >= 2 then
            drawProjectedPath(points, width, color)
        else
            drawRing(tgt.lat, tgt.lon, color, ring_r)
        end
    elseif k == "airport_surface_runway" and tgt.runway and tgt.runway.lat1 then
        local rw = tgt.runway
        local x1, y1 = projectLatLon(rw.lat1, rw.lon1)
        local x2, y2 = projectLatLon(rw.lat2, rw.lon2)
        if x1 and x2 then
            local _, _, scale = getProjectionParams()
            local len = math.max(1e-6, math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2))
            local half = math.max(3, (tonumber(rw.width_m) or 45) * 0.5 * scale / 1000 + 3)
            local nx, ny = -(y2 - y1) / len * half, (x2 - x1) / len * half
            local c = { x1 + nx, y1 + ny, x2 + nx, y2 + ny, x2 - nx, y2 - ny, x1 - nx, y1 - ny }
            for i = 1, 8, 2 do
                local j = (i + 1) % 8 + 1
                sasl.gl.drawWideLine(c[i], c[i + 1], c[j], c[j + 1], width - 1, color)
            end
        end
    elseif k == "airport_surface_taxiway" and tgt.edge and tgt.airport and tgt.airport.taxi_routes then
        local nodes = tgt.airport.taxi_routes.node_by_id or {}
        local a, b = nodes[tgt.edge.start_id], nodes[tgt.edge.end_id]
        if a and b then
            drawProjectedPath({ a, b }, width, color)
        end
    else
        drawRing(tgt.lat, tgt.lon, color, ring_r)
    end
end

function drawInfoHighlight()
    local hover = info_state.hover
    if hover and toolbar_state.active_tool == "pan" and
        not (info_state.target and infoTargetKey(hover) == infoTargetKey(info_state.target)) then
        drawTargetShape(hover, INFO_HOVER_COLOR, 2, 9)
    end
    if info_state.active and info_state.target then
        drawTargetShape(info_state.target, INFO_HIGHLIGHT_COLOR, 4, 10)
    end
end

--------------------------------------------------------------------------------
-- Docked card
--------------------------------------------------------------------------------

local function textW(text, size)
    return sasl.gl.measureText(font, text, size * 1.5, false, false)
end

local function inRect(r, mx, my)
    return r and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
end

-- Lay the body out once per target/language (refreshed twice a second for the live
-- aircraft-relative rows): a list of items with y measured down from the body top.
local function layoutInfoBody(model, inner_w)
    local items = {}
    local y = 0
    local line_h = INFO_CARD_LINE_H
    for si, section in ipairs(model.sections) do
        if si > 1 then y = y + 4 end
        local title_lines = wrapMapText(section.title, INFO_CARD_SMALL_SIZE, inner_w)
        items[#items + 1] = { kind = "section", lines = title_lines, y = y }
        y = y + INFO_CARD_SECTION_H + (#title_lines - 1) * (line_h - 2)

        local key_w = 0
        for _, row in ipairs(section.rows) do
            if row.k then key_w = math.max(key_w, textW(row.k, INFO_CARD_TEXT_SIZE)) end
        end
        local key_col = math.min(math.max(key_w + 12, 70), math.floor(inner_w * 0.45))
        for _, row in ipairs(section.rows) do
            if row.k then
                local v_lines = wrapMapText(row.v, INFO_CARD_TEXT_SIZE, inner_w - key_col)
                if #v_lines == 0 then v_lines = { "" } end
                items[#items + 1] = { kind = "kv", k = row.k, v_lines = v_lines, key_col = key_col, y = y }
                y = y + #v_lines * line_h
            else
                local lines = wrapMapText(row.para, INFO_CARD_TEXT_SIZE, inner_w)
                items[#items + 1] = { kind = "para", lines = lines, dim = row.dim, y = y }
                y = y + #lines * line_h + 2
            end
        end
    end
    return { items = items, h = y + 4 }
end

local ACTION_KEYS = {
    center = "map.info.action.center",
    add_fpln = "map.info.action.add",
    remove_fpln = "map.info.action.remove",
    copy = "map.info.action.copy",
}

local function getInfoCardModel(inner_w)
    local target = info_state.target
    local key = infoTargetKey(target) .. "|" .. t("map.info.mag") .. "|" .. inner_w
    local now = os.clock()
    if info_state.layout and info_state.layout_key == key and now - info_state.layout_at < 0.5 then
        return info_state.layout
    end
    local model = buildInfoModel(target)
    model.body = layoutInfoBody(model, inner_w)
    if #info_state.candidates > 1 then
        model.cycle_label = string.format("%d / %d", info_state.index, #info_state.candidates)
        local nxt = info_state.candidates[(info_state.index % #info_state.candidates) + 1]
        model.next_label = nxt and candidateLabel(nxt) or ""
    end
    info_state.layout = model
    info_state.layout_key = key
    info_state.layout_at = now
    return model
end

local function drawCardButton(rect, label, hovered, enabled)
    sasl.gl.drawRectangle(rect.x, rect.y, rect.w, rect.h, hovered and INFO_CARD_BUTTON_HOVER_BG or INFO_CARD_BUTTON_BG)
    sasl.gl.drawFrame(rect.x, rect.y, rect.w, rect.h, theme.colors.border)
    if label then
        drawMapText(font, rect.x + rect.w / 2, rect.y + (rect.h - INFO_CARD_TEXT_SIZE * 1.5) / 2 + 3, label,
            INFO_CARD_TEXT_SIZE, false, false, TEXT_ALIGN_CENTER,
            enabled == false and withAlpha(theme.colors.text, 0.4) or theme.colors.text)
    end
end

local function drawChevron(cx, cy, dir, color)
    sasl.gl.drawWideLine(cx + 3 * dir, cy + 5, cx - 2 * dir, cy, 2, color)
    sasl.gl.drawWideLine(cx - 2 * dir, cy, cx + 3 * dir, cy - 5, 2, color)
end

-- Card rect: hangs below the route infobox, right-aligned left of the toolbar, and stops
-- above the projection widget / view hint.
local function getInfoCardFrame(map_x, map_y, map_w, map_h, content_h)
    local L = getMapChromeLayout(map_x, map_y, map_w, map_h)
    local right = L.toolbar.x - CHROME_MARGIN
    local w = math.min(INFO_CARD_W, right - map_x - CHROME_MARGIN)
    local top = map_y + map_h - CHROME_MARGIN
    if route_info_state.box_y then
        top = math.min(top, route_info_state.box_y - 6)
    end
    local bottom_limit = L.hint.y + 20
    local h = math.min(content_h, top - bottom_limit)
    return right - w, top - h, w, h
end

function drawInfoCard(map_x, map_y, map_w, map_h)
    local R = info_state.rects
    R.card, R.body, R.close, R.prev, R.next = false, false, false, false, false
    R.actions = {}
    if not info_state.active or not info_state.target then return end

    local pad = INFO_CARD_PAD
    local inner_w = INFO_CARD_W - pad * 2 - 6
    local model = getInfoCardModel(inner_w)
    local has_sub = model.subtitle ~= ""
    local has_cycle = model.cycle_label ~= nil
    local chrome_h = INFO_CARD_HEADER_H + (has_sub and INFO_CARD_SUBTITLE_H or 0) +
        (has_cycle and INFO_CARD_CYCLE_H or 0) + INFO_CARD_FOOTER_H
    local x, y, w, h = getInfoCardFrame(map_x, map_y, map_w, map_h, chrome_h + model.body.h + pad + 3)
    if h < chrome_h + INFO_CARD_LINE_H then return end
    R.card = { x = x, y = y, w = w, h = h }
    local top = y + h
    local hover_btn = info_state.hover_btn

    -- Frame + header: plain panel like the legend; the feature kind is a dim word
    sasl.gl.drawRectangle(x, y, w, h, INFO_CARD_BG)
    sasl.gl.drawFrame(x, y, w, h, theme.colors.border)
    sasl.gl.drawLine(x + 1, top - INFO_CARD_HEADER_H, x + w - 1, top - INFO_CARD_HEADER_H, theme.colors.grid)

    R.close = { x = x + w - 24, y = top - INFO_CARD_HEADER_H + 4, w = 20, h = 20 }
    local close_color = hover_btn == "close" and theme.colors.text or theme.colors.label
    local cx, cy = R.close.x + 10, R.close.y + 10
    sasl.gl.drawLine(cx - 4, cy - 4, cx + 4, cy + 4, close_color)
    sasl.gl.drawLine(cx - 4, cy + 4, cx + 4, cy - 4, close_color)

    local kind_w = textW(model.badge, INFO_CARD_SMALL_SIZE)
    drawMapText(font, R.close.x - 4, top - INFO_CARD_HEADER_H + 9, model.badge, INFO_CARD_SMALL_SIZE, false, false,
        TEXT_ALIGN_RIGHT, theme.colors.label)

    local title_x = x + pad
    local title = model.title
    local title_max = R.close.x - 4 - kind_w - 10 - title_x
    while #title > 1 and textW(title, INFO_CARD_TITLE_SIZE) > title_max do
        title = string.sub(title, 1, #title - 1)
    end
    drawMapText(font, title_x, top - INFO_CARD_HEADER_H + 7, title, INFO_CARD_TITLE_SIZE, true, false,
        TEXT_ALIGN_LEFT, theme.colors.text)

    local cursor_y = top - INFO_CARD_HEADER_H
    if has_sub then
        local sub = wrapMapText(model.subtitle, INFO_CARD_SMALL_SIZE, w - pad * 2)[1] or ""
        drawMapText(font, x + pad, cursor_y - INFO_CARD_SUBTITLE_H + 5, sub, INFO_CARD_SMALL_SIZE, false, false,
            TEXT_ALIGN_LEFT, theme.colors.label)
        cursor_y = cursor_y - INFO_CARD_SUBTITLE_H
    end

    -- Candidate stepper: ‹ 2 / 4 ›  next: VOR UUEE
    if has_cycle then
        local row_y = cursor_y - INFO_CARD_CYCLE_H
        sasl.gl.drawLine(x + 1, cursor_y, x + w - 1, cursor_y, theme.colors.grid)
        R.prev = { x = x + pad, y = row_y + 3, w = 18, h = 16 }
        R.next = { x = x + pad + 58, y = row_y + 3, w = 18, h = 16 }
        drawCardButton(R.prev, nil, hover_btn == "prev")
        drawCardButton(R.next, nil, hover_btn == "next")
        drawChevron(R.prev.x + 9, R.prev.y + 8, 1, theme.colors.text)
        drawChevron(R.next.x + 9, R.next.y + 8, -1, theme.colors.text)
        drawMapText(font, x + pad + 38, row_y + 7, model.cycle_label, INFO_CARD_SMALL_SIZE, false, false,
            TEXT_ALIGN_CENTER, theme.colors.text)
        local next_text = t("map.info.next") .. ": " .. model.next_label
        local max_w = w - (pad + 84) - pad
        while #next_text > 1 and textW(next_text, INFO_CARD_SMALL_SIZE) > max_w do
            next_text = string.sub(next_text, 1, #next_text - 1)
        end
        drawMapText(font, x + pad + 84, row_y + 7, next_text, INFO_CARD_SMALL_SIZE, false, false,
            TEXT_ALIGN_LEFT, theme.colors.label)
        cursor_y = row_y
    end

    -- Footer: action buttons
    local n = #model.actions
    if n > 0 then
        local gap = 6
        local bw = (w - pad * 2 - gap * (n - 1)) / n
        for i, id in ipairs(model.actions) do
            local r = { x = x + pad + (i - 1) * (bw + gap), y = y + 5, w = bw, h = INFO_CARD_FOOTER_H - 10, id = id }
            R.actions[#R.actions + 1] = r
            drawCardButton(r, t(ACTION_KEYS[id]), hover_btn == id)
        end
    end
    sasl.gl.drawLine(x + 1, y + INFO_CARD_FOOTER_H, x + w - 1, y + INFO_CARD_FOOTER_H, theme.colors.grid)

    -- Scrollable body
    local body = { x = x + 1, y = y + INFO_CARD_FOOTER_H + 1, w = w - 2, h = cursor_y - (y + INFO_CARD_FOOTER_H) - 2 }
    R.body = body
    local content_h = model.body.h + pad
    local max_scroll = math.max(0, content_h - body.h)
    info_state.scroll = math.max(0, math.min(info_state.scroll, max_scroll))
    local origin = body.y + body.h - pad + info_state.scroll -- y of body content top
    local text_x = x + pad
    local line_h = INFO_CARD_LINE_H

    sasl.gl.setClipArea(body.x, body.y, body.w, body.h)
    for _, item in ipairs(model.body.items) do
        local iy = origin - item.y
        if iy > body.y - 60 and iy - 60 < body.y + body.h then
            if item.kind == "section" then
                for li, line in ipairs(item.lines) do
                    drawMapText(font, text_x, iy - 13 - (li - 1) * (line_h - 2), line, INFO_CARD_SMALL_SIZE, false,
                        false, TEXT_ALIGN_LEFT, theme.colors.label)
                end
                local ly = iy - INFO_CARD_SECTION_H - (#item.lines - 1) * (line_h - 2) + 4
                sasl.gl.drawLine(text_x, ly, text_x + inner_w, ly, theme.colors.grid)
            elseif item.kind == "kv" then
                drawMapText(font, text_x, iy - line_h + 4, item.k, INFO_CARD_TEXT_SIZE, false, false,
                    TEXT_ALIGN_LEFT, theme.colors.label)
                for li, line in ipairs(item.v_lines) do
                    drawMapText(font, text_x + item.key_col, iy - li * line_h + 4, line, INFO_CARD_TEXT_SIZE, false,
                        false, TEXT_ALIGN_LEFT, theme.colors.text)
                end
            else
                local color = item.dim and theme.colors.label or theme.colors.text
                for li, line in ipairs(item.lines) do
                    drawMapText(font, text_x, iy - li * line_h + 4, line, INFO_CARD_TEXT_SIZE, false, false,
                        TEXT_ALIGN_LEFT, color)
                end
            end
        end
    end
    sasl.gl.resetClipArea()

    if max_scroll > 0 then
        local track_x = x + w - 5
        local thumb_h = math.max(16, body.h * body.h / content_h)
        local thumb_y = body.y + (body.h - thumb_h) * (1 - info_state.scroll / max_scroll)
        sasl.gl.drawRectangle(track_x, body.y + 2, 2, body.h - 4, theme.colors.grid)
        sasl.gl.drawRectangle(track_x - 1, thumb_y, 4, thumb_h, withAlpha(theme.colors.text, 0.55))
    end
end

-- Card input. Each returns true when the event landed on the card (consumed).
function handleInfoCardMouseDown(mx, my, button)
    local R = info_state.rects
    if not inRect(R.card, mx, my) then return false end
    if button ~= MB_LEFT then return true end
    if inRect(R.close, mx, my) then
        clearInfoSelection()
    elseif inRect(R.prev, mx, my) then
        cycleInfoCandidate(-1)
    elseif inRect(R.next, mx, my) then
        cycleInfoCandidate(1)
    else
        for _, r in ipairs(R.actions) do
            if inRect(r, mx, my) then
                runInfoAction(r.id)
                break
            end
        end
    end
    return true
end

function handleInfoCardWheel(mx, my, value)
    if not inRect(info_state.rects.card, mx, my) then return false end
    info_state.scroll = math.max(0, info_state.scroll - (value > 0 and 1 or -1) * INFO_CARD_SCROLL_STEP)
    return true
end

function updateInfoCardHover(mx, my)
    local R = info_state.rects
    info_state.hover_btn = false
    if not inRect(R.card, mx, my) then return false end
    if inRect(R.close, mx, my) then
        info_state.hover_btn = "close"
    elseif inRect(R.prev, mx, my) then
        info_state.hover_btn = "prev"
    elseif inRect(R.next, mx, my) then
        info_state.hover_btn = "next"
    else
        for _, r in ipairs(R.actions) do
            if inRect(r, mx, my) then
                info_state.hover_btn = r.id
                break
            end
        end
    end
    info_state.hover = false
    return true
end

--------------------------------------------------------------------------------
-- Route infobox draw
--------------------------------------------------------------------------------

route_info_state.draw = function(map_x, map_y, map_w, map_h)
    local stats = route_info_state.getStats()
    local has_route = stats.leg_count > 0

    local header_icon = route_info_state.collapsed and "> " or "v "
    local header_text = header_icon .. t("map.nvu_info.title")
    local header_font = 10
    local header_w = sasl.gl.measureText(font, header_text, header_font, false, false)

    local lines = {}
    if has_route then
        lines[#lines + 1] = string.format("%s: %d", t("map.nvu_info.legs"), stats.leg_count)
        lines[#lines + 1] = string.format("%s: %.1f km", t("map.nvu_info.distance"), stats.total_distance_km)
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.start"),
            route_info_state.formatCoord(stats.start_lat, stats.start_lon))
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.end"),
            route_info_state.formatCoord(stats.end_lat, stats.end_lon))
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.calc_mode"),
            stats.calc_mode == "xnvu" and "XNVU" or "Soviet")
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.fork"), route_info_state.formatDeg(stats.vilka))
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.total_sigma"),
            route_info_state.formatDeg(stats.total_sigma))
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.magvar_dep"),
            route_info_state.formatDeg(stats.magvar_departure))
        lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.magvar_arr"),
            route_info_state.formatDeg(stats.magvar_arrival))
    else
        lines[#lines + 1] = t("map.nvu_info.no_route")
    end

    lines[#lines + 1] = string.format("%s: %s km", t("map.nvu_info.map_range"), formatMapRangeKm(map_view.range_km))
    lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.projection"), map_view.projection)
    lines[#lines + 1] = string.format("%s: %s", t("map.nvu_info.center"), map_view.center_mode)
    lines[#lines + 1] = string.format("%s: %.0f, %.0f km", t("map.nvu_info.pan"), map_view.pan_x, map_view.pan_y)

    local max_w = header_w
    local body_font = 9
    for _, line in ipairs(lines) do
        local w = sasl.gl.measureText(font, line, body_font, false, false)
        if w > max_w then
            max_w = w
        end
    end

    local body_h = route_info_state.collapsed and 0 or
        (#lines * route_info_state.line_h + route_info_state.pad * 2)
    local box_w = math.max(route_info_state.min_w, max_w + route_info_state.pad * 2)
    local box_h = route_info_state.header_h + body_h

    local box_x = map_x + map_w - route_info_state.margin - box_w
    local box_y = map_y + map_h - route_info_state.margin - box_h

    if box_x < map_x then box_x = map_x end
    if box_y < map_y then box_y = map_y end

    local header_y = box_y + box_h - route_info_state.header_h
    route_info_state.rect = { x = box_x, y = header_y, w = box_w, h = route_info_state.header_h }
    route_info_state.box_y = box_y -- the info card hangs below this

    -- Header
    sasl.gl.drawRectangle(box_x, header_y, box_w, route_info_state.header_h, { 0.07, 0.09, 0.11, 0.95 })
    sasl.gl.drawFrame(box_x, header_y, box_w, route_info_state.header_h, theme.colors.border)
    local header_text_y = header_y + (route_info_state.header_h - header_font) / 2
    drawMapText(font, box_x + route_info_state.pad, header_text_y, header_text, header_font, false, false,
        TEXT_ALIGN_LEFT, theme.colors.text)

    if body_h > 0 then
        sasl.gl.drawRectangle(box_x, box_y, box_w, body_h, { 0.05, 0.07, 0.09, 0.85 })
        sasl.gl.drawFrame(box_x, box_y, box_w, body_h, theme.colors.border)

        local text_y = box_y + body_h - route_info_state.pad - route_info_state.line_h + 1
        for _, line in ipairs(lines) do
            drawMapText(font, box_x + route_info_state.pad, text_y, line, body_font, false, false,
                TEXT_ALIGN_LEFT, theme.colors.text)
            text_y = text_y - route_info_state.line_h
        end
    end
end
