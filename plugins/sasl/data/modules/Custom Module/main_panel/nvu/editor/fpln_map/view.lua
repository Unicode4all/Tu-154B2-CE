--------------------------------------------------------------------------------
-- Flight Planner Map - view-state setters
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Single write path for map_view (declared in state.lua). Every setter normalises
-- its values, keeps derived fields in sync and does the matching invalidation, so
-- callers never touch caches or the dirty flag for a view change themselves.
--
-- Invalidation levels:
--   pan        : markStaticMapDirty(reason). Screen caches are pan-independent; the
--                pan offset is applied at blit time.
--   projection : markStaticMapDirty(reason). computeStaticMapRefreshRequest diffs the
--                view against cached_view_state and rebuilds only what changed.
--   hard       : invalidateAllCaches(). Flushes every projection cache (recenter /
--                fallback paths that change several fields at once).
-- `reason` is passed straight to markStaticMapDirty: nil (keep pending reason),
-- "pan" / "zoom" (debounced), "projection".
--
-- Direct writes to map_view are reserved for the projection pipeline: the derived
-- grid_rot (derived from the route meridian) and the bake-time pan freeze (pumpLayerBake).
--
-- setMapPan / resetPan : pan. setMapRange : range. setPolarRotation /
-- setEquatorialRotation / setPerspectiveCenter : viewpoint. setMapProjection :
-- projection + center mode. setMapViewHard : several fields at once + full flush.
--------------------------------------------------------------------------------

local function wrapDeg360(deg)
    while deg >= 360 do deg = deg - 360 end
    while deg < 0 do deg = deg + 360 end
    return deg
end

local function clampViewLat(lat)
    return math.max(-89, math.min(89, lat))
end

local function clampRange(km)
    return math.max(MAP_RANGE_KM_MIN, math.min(MAP_RANGE_KM_MAX, km))
end

local function identity(v)
    return v
end

-- Writable fields and their normalisers. persp_alt_km and grid_rot are derived and
-- deliberately absent. normalizeLongitude180 lives in projection.lua (resolved at call
-- time in the shared scope, so wrapped rather than captured at include time).
local function wrapLon180(lon)
    return normalizeLongitude180(lon)
end

local view_field_normalizers = {
    range_km = clampRange,
    center_mode = identity,
    projection = identity,
    grid_ref = identity,
    pan_x = identity,
    pan_y = identity,
    polar_rot = wrapDeg360,
    eq_rot = wrapLon180,
    start_lat = identity, -- manual gnomonic centre or fixed Grid tangent point
    start_lon = identity,
    persp_lat = clampViewLat,
    persp_lon = wrapLon180,
}

-- Apply normalised fields to map_view and keep the perspective altitude in step with
-- range/projection. Returns true when anything changed.
local function applyViewFields(fields)
    local changed = false
    local altitude_inputs_changed = false
    for key, value in pairs(fields) do
        local normalize = view_field_normalizers[key]
        if not normalize then
            sasl.logWarning("FPLN Map: ignoring write to unknown/derived view field '" .. tostring(key) .. "'")
        else
            value = normalize(value)
            if map_view[key] ~= value then
                map_view[key] = value
                changed = true
                if key == "range_km" or key == "projection" then
                    altitude_inputs_changed = true
                end
            end
        end
    end
    if altitude_inputs_changed and map_view.projection == "perspective" then
        map_view.persp_alt_km = computePerspectiveAltitude(map_view.range_km)
    end
    return changed
end

function setMapPan(x, y, reason)
    if not applyViewFields({ pan_x = x, pan_y = y }) then
        return false
    end
    markStaticMapDirty(reason)
    return true
end

-- Reset pan to center on origin
function resetPan()
    return setMapPan(0, 0)
end

-- Keep the cursor's projected point fixed. Pan is in km, measured from the
-- viewport centre, so only the change in km per pixel affects existing pan.
local function zoomPan(range, mx, my)
    local x, y, w, h = getMapViewportRect()
    local radius = math.min(w, h) / 2
    if radius <= 0 then return end
    local dx, dy = mx - (x + w / 2), my - (y + h / 2)
    local old_range = map_view.range_km
    local delta = (range - old_range) / radius
    local px = map_view.pan_x + dx * delta
    local py = map_view.pan_y + dy * delta

    -- Perspective also changes altitude. Correct for the resulting displacement
    -- when the point is visible at both altitudes, otherwise keep planar zoom.
    if map_view.projection == "perspective" then
        local lat0, lon0 = map_view.persp_lat, map_view.persp_lon
        local ax = dx * old_range / radius - map_view.pan_x
        local ay = dy * old_range / radius - map_view.pan_y
        local lat, lon = projections.perspectiveToGeo(lat0, lon0, ax, ay, 0, 0, 1, map_view.persp_alt_km)
        if lat then
            local bx, by = projections.geoToPerspective(lat0, lon0, lat, lon, 0, 0, 1, computePerspectiveAltitude(range))
            local ox, oy = projections.geoToPerspective(lat0, lon0, lat, lon, 0, 0, 1, map_view.persp_alt_km)
            if bx and ox then return px + (ox - bx), py + (oy - by) end
        end
    end
    return px, py
end

-- reason "zoom" also starts the zoom preview (the last bake is scaled while the new one
-- builds); other callers rebuild without the preview.
function setMapRange(km, reason, mx, my)
    local previous_range_km = map_view.range_km
    local fields = { range_km = clampRange(km) }
    if fields.range_km == previous_range_km then return false end
    if mx and my then
        fields.pan_x, fields.pan_y = zoomPan(fields.range_km, mx, my)
    end
    applyViewFields(fields)
    if reason == "zoom" then
        startZoomPreview(previous_range_km)
    end
    markStaticMapDirty(reason)
    return true
end

function setPolarRotation(deg, reason)
    if not applyViewFields({ polar_rot = deg }) then
        return false
    end
    markStaticMapDirty(reason)
    return true
end

function setEquatorialRotation(deg, reason)
    if not applyViewFields({ eq_rot = deg }) then
        return false
    end
    markStaticMapDirty(reason)
    return true
end

-- Move the perspective sub-satellite point.
function setPerspectiveCenter(lat, lon, reason)
    if not applyViewFields({ persp_lat = lat, persp_lon = lon }) then
        return false
    end
    markStaticMapDirty(reason)
    return true
end

-- Where a freshly selected perspective view looks: the route start, else the aircraft.
local function getPerspectiveSeed()
    local waypoints = normal_fpln and normal_fpln.waypoints
    local first = waypoints and waypoints[1]
    if first and first.lat and first.lon then
        return first.lat, first.lon
    end
    return get(latitude), get(longitude)
end

function setStartCenter(lat, lon)
    if applyViewFields({ start_lat = clampViewLat(lat), start_lon = wrapLon180(lon) }) then
        markStaticMapDirty("projection")
    end
end

-- Use the same coordinate pair for the projection, the reference line and NVU legs.
-- Never combine a latitude and longitude from different sources.
function getMapRouteOrigin(legs)
    local init = nvu_navplan and nvu_navplan.init_pos
    if init and init[1] and init[2] then return init[1], init[2] end
    legs = legs or (nvu_navplan and nvu_navplan.Legs)
    local leg = legs and legs[1]
    if leg and leg.startLat and leg.startLon then return leg.startLat, leg.startLon end
    if normal_fpln and normal_fpln.initPosLat and normal_fpln.initPosLon then
        return normal_fpln.initPosLat, normal_fpln.initPosLon
    end
    local wp = normal_fpln and normal_fpln.waypoints and normal_fpln.waypoints[1]
    if wp and wp.lat and wp.lon then return wp.lat, wp.lon end
end

-- Match the arrival shown in the route summary, including plans without NVU legs.
function getMapRouteArrival()
    local legs = nvu_navplan and nvu_navplan.Legs
    local leg = legs and legs[#legs]
    if leg and leg.endLat and leg.endLon then return leg.endLat, leg.endLon end
    local waypoints = normal_fpln and normal_fpln.waypoints
    local wp = waypoints and waypoints[#waypoints]
    if wp and wp.lat and wp.lon then return wp.lat, wp.lon end
end

-- Grid orientation and the optional reference line must use the same endpoint.
-- Other projections and NVU course calculations keep their departure reference.
function getMapReferenceMeridian(view)
    if view.projection ~= "grid" then return getMapRouteOrigin() end
    local lat, lon, variation
    if view.grid_ref == "arr" then
        lat, lon = getMapRouteArrival()
        local legs = nvu_navplan and nvu_navplan.Legs
        local last = legs and legs[#legs]
        if last and last.endLat and last.endLon then variation = nvu_navplan.magvar_arrival end
    else
        lat, lon = getMapRouteOrigin()
        variation = nvu_navplan and nvu_navplan.magvar_departure
    end
    if lat then return lat, lon, tonumber(variation) or getMagVarEast(lat, lon) end
end

-- Projection reference point (lat, lon) for a projection + center mode; the same choice
-- buildMapRenderContext makes. Perspective projects about persp_lat/lon itself.
function getProjectionReference(projection, center_mode, view, ac_lat, ac_lon)
    if projection == "mercator" or center_mode == "equatorial" then
        return 0, view.eq_rot
    elseif projection == "perspective" then
        return view.persp_lat, view.persp_lon
    elseif center_mode == "polar" then
        return 90, view.polar_rot
    elseif view.start_lat then
        return view.start_lat, view.start_lon
    elseif projection == "gnomonic" then
        local lat, lon = getMapRouteOrigin()
        if lat then return lat, lon end
    end
    return ac_lat or get(latitude), ac_lon or get(longitude)
end

local reference_lat, reference_lon, reference_variation
local function updateGridRotation()
    reference_lat, reference_lon, reference_variation = getMapReferenceMeridian(map_view)
    if map_view.projection == "grid" then
        local lat, lon = getProjectionReference("grid", "start", map_view)
        map_view.grid_rot = projections.gridRotationDeg(lat, lon, reference_lon, reference_lat, reference_variation)
    else
        map_view.grid_rot = 0
    end
end

-- Either endpoint can change in place without replacing the route tables.
function updateRouteProjection()
    local lat, lon, variation = getMapReferenceMeridian(map_view)
    if lat == reference_lat and lon == reference_lon and variation == reference_variation then return end
    reference_lat, reference_lon, reference_variation = lat, lon, variation
    if map_view.projection == "gnomonic" and map_view.center_mode == "start" then
        applyViewFields({ start_lat = false, start_lon = false })
    elseif map_view.projection == "grid" then
        local center_lat, center_lon = getViewCenterGeo()
        updateGridRotation()
        if center_lat then
            local x, y = getPanCenteringPoint(map_view, center_lat, center_lon)
            if x then applyViewFields({ pan_x = x, pan_y = y }) end
        end
    else
        return
    end
    invalidateAllCaches()
end

local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Geographic point under the viewport centre in the current view, or nil. Works in km
-- (scale 1, origin 0): the projection centre sits at +pan, so the viewport centre is
-- at -pan relative to it.
function getViewCenterGeo()
    local ref_lat, ref_lon = getProjectionReference(map_view.projection, map_view.center_mode, map_view)
    local reverse = getReverseProjectionFunc(map_view.projection)
    local lat, lon = reverse(ref_lat, ref_lon, -map_view.pan_x, -map_view.pan_y, 0, 0, 1)
    if not (isFiniteNumber(lat) and isFiniteNumber(lon)) then
        return nil
    end
    return lat, normalizeLongitude180(lon)
end

-- Pan (km) that puts (lat, lon) at the viewport centre of the view described by
-- `fields` (projection, center_mode, rotations already chosen), or nil when the point
-- is not projectable there (e.g. beyond the gnomonic limit).
function getPanCenteringPoint(fields, lat, lon)
    local view = setmetatable({}, { __index = function(_, k)
        if fields[k] ~= nil then return fields[k] end
        return map_view[k]
    end })
    local ref_lat, ref_lon = getProjectionReference(fields.projection, fields.center_mode, view)
    local px, py
    if fields.projection == "grid" then
        -- The old view is still active while computing the new pan.
        local mlat, mlon, variation = getMapReferenceMeridian(view)
        local angle = projections.gridRotationDeg(ref_lat, ref_lon, mlon, mlat, variation)
        px, py = projections.geoToGrid(ref_lat, ref_lon, lat, lon, 0, 0, 1, angle)
    else
        px, py = getProjectionFunc(fields.projection)(ref_lat, ref_lon, lat, lon, 0, 0, 1)
    end
    if not (isFiniteNumber(px) and isFiniteNumber(py)) then
        return nil
    end
    -- Gnomonic-family views are masked to a disk (getProjectionDiskPx); a point outside
    -- it would leave the viewport centred on blank space.
    if fields.projection ~= "mercator" then
        local max_ang = fields.center_mode == "polar" and (90 - MIN_LAT)
            or (projections.GNOMONIC_MAX_ANGULAR_DIST or 70)
        if px * px + py * py > (EARTH_RADIUS_KM * math.tan(math.rad(max_ang))) ^ 2 then
            return nil
        end
    end
    -- Snap round-off to 0 so an on-axis point reads as unpanned (not "-0 km").
    local function snap(v) return math.abs(v) < 1e-6 and 0 or v end
    return snap(-px), snap(-py)
end

-- Switch projection + center mode (the projection widget). The geographic point at the
-- viewport centre stays centred: equatorial/mercator rotate to its longitude, a
-- perspective view looks straight at it, the other modes pan to it. When the point
-- can't be shown in the new projection (beyond the gnomonic limit, southern hemisphere
-- in polar) the view falls back to the projection's own centre. Polar resets its
-- rotation (north-up about 0°) and enforces the polar minimum range.
function setMapProjection(projection, center_mode, grid_ref)
    local view_lat, view_lon = getViewCenterGeo()
    local fields = {
        projection = projection,
        start_lat = false, start_lon = false,
        center_mode = center_mode,
        pan_x = 0,
        pan_y = 0,
    }
    if projection == "mercator" or center_mode == "equatorial" then
        fields.eq_rot = view_lon or 0
    elseif projection == "grid" then
        fields.grid_ref = grid_ref or "dep"
        -- Freeze the aircraft position on entry. Switching meridians rotates the
        -- same chart even if the aircraft has moved since then.
        if map_view.projection == "grid" and map_view.start_lat then
            fields.start_lat, fields.start_lon = map_view.start_lat, map_view.start_lon
        else
            fields.start_lat, fields.start_lon = get(latitude), get(longitude)
        end
    elseif center_mode == "polar" then
        fields.polar_rot = 0
        if map_view.range_km < MAP_RANGE_KM_POLAR_MIN then
            fields.range_km = MAP_RANGE_KM_POLAR_MIN
        end
    end
    if projection == "perspective" then
        if view_lat then
            fields.persp_lat, fields.persp_lon = view_lat, view_lon
        else
            fields.persp_lat, fields.persp_lon = getPerspectiveSeed()
        end
    elseif view_lat then
        local pan_x, pan_y = getPanCenteringPoint(fields, view_lat, view_lon)
        if pan_x then
            fields.pan_x, fields.pan_y = pan_x, pan_y
        end
    end
    applyViewFields(fields)
    updateGridRotation()
    -- Re-selecting the current projection still refreshes, matching the widget's
    -- previous behaviour (the altitude also re-syncs for perspective).
    if projection == "perspective" then
        map_view.persp_alt_km = computePerspectiveAltitude(map_view.range_km)
    end
    markStaticMapDirty()
end

-- Apply several fields at once and flush every projection cache.
function setMapViewHard(fields)
    applyViewFields(fields)
    updateGridRotation()
    invalidateAllCaches()
end
