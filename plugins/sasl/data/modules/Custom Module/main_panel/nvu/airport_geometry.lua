-- Shared airport geometry loader for NVU maps.
-- Uses the native apt.dat bridge to locate one airport block, then progressively
-- parses runway + pavement geometry in Lua for map rendering.

local gis = request("gis/init.lua")
local apt_dat = require("apt_dat")
local simplify = request("gis/simplify.lua")
local scenery_paths = request("gis/scenery_paths.lua")
local airport_surface_async = request("main_panel/nvu/editor/editor_tab_fpln_map_airport_surface.lua")
local airport_geo_cache = request("main_panel/nvu/airport_geo_cache.lua")

local geodesic = gis.geodesic
local computeBoundingBox = gis.computeBoundingBox

local M = {}

local APT_DAT_PATHS = scenery_paths.getAptDatPaths()
local has_global_base = #APT_DAT_PATHS > 1 and APT_DAT_PATHS[#APT_DAT_PATHS] == scenery_paths.getGlobalAptDatPath()

local airport_records = {}
local airport_candidate_cache = {}
local nearest_airport_log_key = nil
local bridge_log_key = nil
local apt_dat_paths_log_key = nil
local native_gis = nil
local native_gis_checked = false
local native_gis_log_key = nil
local logNativeGISOnce
local ensureNativeGIS

local MIN_BEZIER_SEGMENTS = 6
local MAX_BEZIER_SEGMENTS = 24
local GEO_EPSILON = 1e-9
local MAX_PAVEMENT_RING_POINTS = 220
local PAVEMENT_SIMPLIFY_EPSILONS = {
    0.00001,
    0.00002,
    0.00005,
    0.0001,
    0.0002,
    0.0005,
}

local PRIORITY_LOW = 0
local PRIORITY_NORMAL = 1
local PRIORITY_HIGH = 2

local STATUS_QUEUED = "queued"
local STATUS_LOADING_BLOCK = "loading_block"
local STATUS_PARSING = "parsing"
local STATUS_PARTIAL = "partial"
local STATUS_READY = "ready"
local STATUS_ERROR = "error"
local STATUS_NOT_FOUND = "not_found"

local createAirportObject

local function candidateRangeRefreshThresholdKm(range_km)
    return math.max(0.1, math.min(10, (tonumber(range_km) or 0) * 0.1))
end

local function candidateCenterRefreshThresholdDeg(range_km)
    return math.max(0.01, math.min(2.5, ((tonumber(range_km) or 0) / 111) * 0.35))
end

local function buildAirportCandidateQueryKey(lat, lon, radius_km)
    return airport_surface_async.build_query_key(
        lat,
        lon,
        radius_km,
        "airport_surface_candidates",
        true,
        candidateCenterRefreshThresholdDeg(radius_km),
        candidateRangeRefreshThresholdKm(radius_km))
end

local function cloneAirportCandidate(candidate)
    local copy = {}
    for key, value in pairs(candidate or {}) do
        copy[key] = value
    end
    return copy
end

local function cloneAirportCandidateList(candidates)
    local copy = {}
    for index, candidate in ipairs(candidates or {}) do
        copy[index] = cloneAirportCandidate(candidate)
    end
    return copy
end

local function splitFields(line)
    local fields = {}
    for field in string.gmatch(line or "", "%S+") do
        fields[#fields + 1] = field
    end
    return fields
end

local function runwayIdWithZero(id)
    if not id then
        return ""
    end
    if #id < 2 then
        return "0" .. id
    end
    if #id < 3 and tonumber(string.sub(id, -1)) == nil then
        return "0" .. id
    end
    return id
end

local function appendBBoxPoint(points, lon, lat)
    points[#points + 1] = { lon, lat }
end

local function sameCoord(a, b)
    return a and b and math.abs((a[1] or 0) - (b[1] or 0)) <= GEO_EPSILON and
        math.abs((a[2] or 0) - (b[2] or 0)) <= GEO_EPSILON
end

local function copyCoord(coord)
    return { coord[1], coord[2] }
end

local function sanitizeRing(coords)
    local out = {}
    local last = nil

    for _, coord in ipairs(coords or {}) do
        if type(coord) == "table" and type(coord[1]) == "number" and type(coord[2]) == "number" then
            if not last or not sameCoord(last, coord) then
                out[#out + 1] = copyCoord(coord)
                last = out[#out]
            end
        end
    end

    if #out >= 2 and sameCoord(out[1], out[#out]) then
        table.remove(out, #out)
    end

    return out
end

local function ringSignedArea(coords)
    local area = 0
    local count = #coords
    if count < 3 then
        return 0
    end

    for i = 1, count do
        local a = coords[i]
        local b = coords[(i % count) + 1]
        area = area + (a[1] * b[2] - b[1] * a[2])
    end

    return area * 0.5
end

local function cloneReversedRing(coords)
    local out = {}
    for i = #coords, 1, -1 do
        out[#out + 1] = copyCoord(coords[i])
    end
    return out
end

local function normalizeRingWinding(coords, want_clockwise)
    coords = sanitizeRing(coords)
    if #coords < 3 then
        return coords
    end

    local is_clockwise = ringSignedArea(coords) < 0
    if want_clockwise ~= is_clockwise then
        return cloneReversedRing(coords)
    end
    return coords
end

local function normalizePavementRings(sampled_boundaries)
    if not sampled_boundaries or #sampled_boundaries < 1 then
        return nil, {}, false
    end

    local outer_index = 1
    local outer_abs_area = 0
    for i, ring in ipairs(sampled_boundaries) do
        local abs_area = math.abs(ringSignedArea(ring))
        if abs_area > outer_abs_area then
            outer_abs_area = abs_area
            outer_index = i
        end
    end

    local outer_ring = normalizeRingWinding(sampled_boundaries[outer_index], false)
    if #outer_ring < 3 then
        return nil, {}, false
    end

    local hole_rings = {}
    for i, ring in ipairs(sampled_boundaries) do
        if i ~= outer_index then
            local normalized = normalizeRingWinding(ring, true)
            if #normalized >= 3 then
                hole_rings[#hole_rings + 1] = normalized
            end
        end
    end

    table.sort(hole_rings, function(a, b)
        return math.abs(ringSignedArea(a)) > math.abs(ringSignedArea(b))
    end)

    return outer_ring, hole_rings, true
end

local function triangulatePavementRingsNative(outer_ring, hole_rings)
    if not outer_ring or #outer_ring < 3 or not ensureNativeGIS() then
        return nil, nil
    end

    local rings = { outer_ring }
    for _, hole_ring in ipairs(hole_rings or {}) do
        if hole_ring and #hole_ring >= 3 then
            rings[#rings + 1] = hole_ring
        end
    end

    local mesh, err = native_gis.triangulateRings(rings, true)
    if type(mesh) == "function" then return nil, nil, mesh end
    if not mesh then
        logNativeGISOnce("triangulate_failed:" .. tostring(err),
            "native GEOS pavement triangulation failed: " .. tostring(err))
        return nil, nil
    end

    return mesh.coords or {}, mesh.triangles or {}
end

local function estimateBezierSegments(node, next_node)
    local approx_len_km =
        geodesic.haversineDistance(node.lat, node.lon, node.ctrl_lat, node.ctrl_lon) +
        geodesic.haversineDistance(node.ctrl_lat, node.ctrl_lon, next_node.lat, next_node.lon)
    local segments = math.ceil(approx_len_km / 0.05)
    if segments < MIN_BEZIER_SEGMENTS then
        segments = MIN_BEZIER_SEGMENTS
    elseif segments > MAX_BEZIER_SEGMENTS then
        segments = MAX_BEZIER_SEGMENTS
    end
    return segments
end

local function quadraticBezier(a, b, c, t)
    local mt = 1 - t
    return mt * mt * a + 2 * mt * t * b + t * t * c
end

local function sampleBoundary(nodes, closed)
    if not nodes or #nodes < 2 then
        return nil
    end

    local coords = {}
    local node_count = #nodes

    for i = 1, node_count do
        local node = nodes[i]
        coords[#coords + 1] = { node.lon, node.lat }

        local next_index = i + 1
        if next_index > node_count then
            if closed then
                next_index = 1
            else
                next_index = nil
            end
        end

        if next_index then
            local next_node = nodes[next_index]
            if node.ctrl_lat and node.ctrl_lon then
                local segments = estimateBezierSegments(node, next_node)
                for step = 1, segments - 1 do
                    local t = step / segments
                    coords[#coords + 1] = {
                        quadraticBezier(node.lon, node.ctrl_lon, next_node.lon, t),
                        quadraticBezier(node.lat, node.ctrl_lat, next_node.lat, t),
                    }
                end
            end
        end
    end

    return coords
end

-- Pumps run serially on the SASL thread. Read the current deadline after
-- each resume, since a suspended worker may span several frames.
local slice_deadline
local function checkpoint()
    if os.clock() >= slice_deadline then coroutine.yield() end
end

local function simplifyRingForPavement(coords, max_points)
    coords = sanitizeRing(coords)
    if #coords <= max_points then
        return coords
    end

    -- RDP point count is monotonically non-increasing in epsilon, so binary
    -- search the (ascending) epsilon list for the gentlest epsilon whose result
    -- still fits in [3, max_points]. This keeps the best-fidelity result while
    -- running ~log2(n) simplify passes instead of escalating through all of them.
    local epsilons = PAVEMENT_SIMPLIFY_EPSILONS
    local lo, hi = 1, #epsilons
    local best = coords
    local best_fits = false
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        checkpoint()
        local simplified = sanitizeRing(simplify.simplifyLine(coords, epsilons[mid]))
        if #simplified < 3 then
            hi = mid - 1                 -- collapsed: epsilon too coarse, go gentler
        elseif #simplified <= max_points then
            best = simplified
            best_fits = true
            hi = mid - 1                 -- fits: try a gentler epsilon for fidelity
        else
            lo = mid + 1                 -- too many points: go coarser
        end
    end

    if not best_fits then
        -- Nothing fit cleanly; fall back to the coarsest epsilon, then stride.
        checkpoint()
        local coarse = sanitizeRing(simplify.simplifyLine(coords, epsilons[#epsilons]))
        if #coarse >= 3 then
            best = coarse
        end
    end

    if #best > max_points then
        local stepped = {}
        local step = math.max(1, math.ceil(#best / max_points))
        for i = 1, #best, step do
            stepped[#stepped + 1] = best[i]
        end
        if #stepped >= 3 then
            best = sanitizeRing(stepped)
        end
    end

    return best
end

local function buildRunwayPolygon(lat1, lon1, lat2, lon2, width_m)
    local heading = geodesic.initialBearing(lat1, lon1, lat2, lon2)
    local half_width_km = math.max(tonumber(width_m) or 0, 1) / 2000
    local left_bearing = (heading - 90) % 360
    local right_bearing = (heading + 90) % 360

    local lat1_left, lon1_left = geodesic.destinationPoint(lat1, lon1, left_bearing, half_width_km)
    local lat1_right, lon1_right = geodesic.destinationPoint(lat1, lon1, right_bearing, half_width_km)
    local lat2_right, lon2_right = geodesic.destinationPoint(lat2, lon2, right_bearing, half_width_km)
    local lat2_left, lon2_left = geodesic.destinationPoint(lat2, lon2, left_bearing, half_width_km)

    return {
        { lon1_left, lat1_left },
        { lon1_right, lat1_right },
        { lon2_right, lat2_right },
        { lon2_left, lat2_left },
    }, heading
end

local function lookupAirportMetadata(icao)
    if not icao or icao == "" then
        return nil
    end

    if gis.isCacheLoaded() and gis.getAirportById then
        local cached = gis.getAirportById(icao)
        if cached and cached.lat and cached.lon then
            return {
                id = cached.id or icao,
                lat = cached.lat,
                lon = cached.lon,
                altitude = cached.alt or 0,
                name = cached.name or "",
                source = cached.source,
                source_path = cached.source_path,
            }
        end
    end

    local ref = findNavAid(nil, icao, nil, nil, nil, NAV_AIRPORT)
    if ref == NAV_NOT_FOUND then
        return nil
    end

    local nType, lat, lon, alt, freq, heading, id, nav_name = getNavAidInfo(ref)
    if nType ~= NAV_AIRPORT or not lat or not lon or not id or string.upper(id) ~= string.upper(icao) then
        return nil
    end

    return {
        id = id,
        lat = lat,
        lon = lon,
        altitude = alt or 0,
        name = nav_name or "",
    }
end

local function buildValidatedAirportCandidate(airport_nav)
    if not airport_nav or not airport_nav.id or airport_nav.id == "" then
        return nil
    end

    local metadata = lookupAirportMetadata(airport_nav.id)
    if not metadata or not metadata.id or metadata.id == "" then
        return nil
    end

    if airport_nav.lat and airport_nav.lon and metadata.lat and metadata.lon then
        local dist_km = geodesic.haversineDistance(airport_nav.lat, airport_nav.lon, metadata.lat, metadata.lon)
        if dist_km > 5 then
            return nil
        end
    end

    local candidate = createAirportObject(string.upper(metadata.id))
    candidate.lat = metadata.lat or airport_nav.lat
    candidate.lon = metadata.lon or airport_nav.lon
    candidate.name = metadata.name or airport_nav.name or candidate.icao
    candidate.elevation = metadata.altitude or 0
    candidate.status = "partial"
    candidate.version = 0
    return candidate
end

local function logBridgeStatusOnce(key, message)
    if bridge_log_key == key then
        return
    end
    bridge_log_key = key
    sasl.logInfo("Airport geometry: " .. message)
end

function logNativeGISOnce(key, message)
    if native_gis_log_key == key then
        return
    end
    native_gis_log_key = key
    sasl.logInfo("Airport geometry: " .. message)
end

function ensureNativeGIS()
    if native_gis_checked then
        return native_gis ~= nil
    end
    native_gis_checked = true

    local ok, mod_or_err = pcall(require, "t154_gis_native")
    if not ok or not mod_or_err then
        logNativeGISOnce("native_missing:" .. tostring(mod_or_err),
            "native GIS bridge unavailable for pavement triangulation: " .. tostring(mod_or_err))
        return false
    end

    local init_ok, init_err = mod_or_err.init()
    if not init_ok then
        logNativeGISOnce("native_init:" .. tostring(init_err),
            "native GIS bridge failed for pavement triangulation: " .. tostring(init_err))
        return false
    end

    native_gis = mod_or_err
    logNativeGISOnce("native_ok", "native GEOS pavement triangulation ready")
    return true
end

local function beginBridgePrewarm()
    local paths_key = table.concat(APT_DAT_PATHS or {}, "\n")
    if apt_dat_paths_log_key ~= paths_key then
        apt_dat_paths_log_key = paths_key
        sasl.logInfo("Airport geometry: apt.dat bridge load order (" .. tostring(#(APT_DAT_PATHS or {})) .. ")")
        for index, path in ipairs(APT_DAT_PATHS or {}) do
            sasl.logInfo(string.format("Airport geometry:   %02d: %s", index, tostring(path)))
        end
    end

    local ok, err = apt_dat.beginPrewarm(APT_DAT_PATHS)
    if not ok then
        logBridgeStatusOnce("bridge_error:" .. tostring(err), "native apt.dat bridge unavailable: " .. tostring(err))
        return false, err
    end
    return true
end

local function nextBlockLine(raw_block, pos)
    if not raw_block or not pos or pos > #raw_block then
        return nil, pos
    end

    local next_nl = string.find(raw_block, "\n", pos, true)
    local line
    if next_nl then
        line = string.sub(raw_block, pos, next_nl - 1)
        pos = next_nl + 1
    else
        line = string.sub(raw_block, pos)
        pos = #raw_block + 1
    end

    if string.sub(line, -1) == "\r" then
        line = string.sub(line, 1, -2)
    end

    return line, pos
end

createAirportObject = function(icao)
    return {
        icao = icao,
        name = icao,
        lat = nil,
        lon = nil,
        elevation = 0,
        runways = {},
        pavements = {},
        taxi_routes = {
            nodes = {},
            node_by_id = {},
            edges = {},
        },
        parking_stands = {},
        hold_lines = {},
        bbox = nil,
        ready = {
            runways = false,
            taxi_routes = false,
            parking_stands = false,
            pavements = false,
            hold_lines = false,
        },
        status = "partial",
        version = 0,
    }
end

local function touchAirport(airport)
    if not airport then
        return
    end
    airport.version = (airport.version or 0) + 1
end

local function updateAirportStatus(airport)
    if not airport then
        return
    end

    local ready = airport.ready or {}
    if ready.runways and ready.taxi_routes and ready.parking_stands and ready.pavements and ready.hold_lines then
        airport.status = "ok"
    else
        airport.status = "partial"
    end
end

local function applyAirportMetadata(airport, metadata)
    if not airport or not metadata then
        return
    end

    if metadata.lat then
        airport.lat = metadata.lat
    end
    if metadata.lon then
        airport.lon = metadata.lon
    end
    if metadata.name and metadata.name ~= "" then
        airport.name = metadata.name
    end
    if metadata.altitude then
        airport.elevation = metadata.altitude
    end
end

local function ensureAirportName(airport)
    if airport and (airport.name == nil or airport.name == "") then
        airport.name = airport.icao or ""
    end
end

--------------------------------------------------------------------------------
-- Disk cache for fully parsed airport geometry (skips the apt.dat parse +
-- Bezier sample + RDP simplify + GEOS triangulate pipeline on warm sessions).
--------------------------------------------------------------------------------

local geo_store = nil
local store_worker
local function geoCacheFilePath()
    return sasl.getAircraftPath() .. "/plugins/sasl/data/output/fpln_apt_geo_cache.dat"
end

local function fileSize(path)
    local f = io.open(path, "rb")
    if not f then
        return 0
    end
    local size = f:seek("end") or 0
    f:close()
    return size
end

-- Fingerprint of every apt.dat the geometry derives from. Any change to a source
-- file flips this and invalidates the on-disk cache (mirrors the navaid cache).
local function computeAptGeoFingerprint()
    local parts = { "schema=geo" }
    if has_global_base and apt_dat.hasFallbackLookup() then
        parts[#parts + 1] = "global-pavements=1"
    end
    for _, path in ipairs(APT_DAT_PATHS or {}) do
        checkpoint()
        parts[#parts + 1] = "apt:" .. path .. "=" .. fileSize(path)
    end
    return table.concat(parts, "|")
end

-- Scenery paths are fixed until invalidation. Share one incremental scan
-- across all requests, including when a pan changes the nearest airport.
local function openGeoStore()
    geo_store = airport_geo_cache.open(geoCacheFilePath(), computeAptGeoFingerprint(), checkpoint)
end

local function loadAirportFromDiskCache(icao)
    local store = geo_store
    if not airport_geo_cache.has(store, icao) then
        return nil
    end

    local airport = airport_geo_cache.read(store, icao, checkpoint)
    if not airport then
        return nil
    end

    -- Refresh identity from the live nav DB in case AIRAC moved the reference.
    applyAirportMetadata(airport, lookupAirportMetadata(icao))
    ensureAirportName(airport)
    return airport
end

local function persistAirportRecord(record)
    if not record or record.persisted then
        return
    end
    local airport = record.airport
    if not airport or record.status ~= STATUS_READY then
        return
    end
    if airport_geo_cache.write(geo_store, airport, checkpoint) then
        record.persisted = true
    end
end

local function finalizeAirportBounds(record)
    local airport = record and record.airport or nil
    if not airport then
        return
    end

    if #(record.bbox_points or {}) >= 3 then
        airport.bbox = computeBoundingBox(record.bbox_points)
        if airport.bbox then
            airport.lat = airport.lat or ((airport.bbox.min_lat + airport.bbox.max_lat) * 0.5)
            airport.lon = airport.lon or ((airport.bbox.min_lon + airport.bbox.max_lon) * 0.5)
        end
    end
    ensureAirportName(airport)
end

local function finalizePavement(airport, pavement)
    if not airport or not pavement then
        return false
    end

    local sampled_boundaries = {}
    for _, boundary in ipairs(pavement.boundaries or {}) do
        checkpoint()
        if boundary.closed then
            local sampled = sampleBoundary(boundary.nodes, true)
            if sampled and #sampled >= 3 then
                sampled = simplifyRingForPavement(sampled, MAX_PAVEMENT_RING_POINTS)
                sampled_boundaries[#sampled_boundaries + 1] = sampled
            end
        end
    end

    local outer_ring, hole_rings = normalizePavementRings(sampled_boundaries)
    if not outer_ring or #outer_ring < 3 then
        return false
    end

    outer_ring = simplifyRingForPavement(outer_ring, MAX_PAVEMENT_RING_POINTS)
    for i = 1, #hole_rings do
        hole_rings[i] = simplifyRingForPavement(hole_rings[i], MAX_PAVEMENT_RING_POINTS)
    end

    local bbox_points = {}
    for _, ring in ipairs(sampled_boundaries) do
        for _, coord in ipairs(ring) do
            bbox_points[#bbox_points + 1] = coord
        end
    end

    checkpoint()
    local mesh_coords, triangles, collect_mesh = triangulatePavementRingsNative(outer_ring, hole_rings)
    if not mesh_coords or #mesh_coords < 3 then
        mesh_coords = outer_ring
        triangles = {}
    end

    airport.pavements[#airport.pavements + 1] = {
        surfaceType = pavement.surfaceType,
        smoothness = pavement.smoothness,
        textureHeading = pavement.textureHeading,
        description = pavement.description,
        collect_mesh = collect_mesh,
        coords = mesh_coords,
        outline_rings = { outer_ring, unpack(hole_rings) },
        holes = hole_rings,
        triangles = triangles,
        bbox = computeBoundingBox(bbox_points),
        mergedFill = #triangles > 0,
    }

    return true
end

local function normalizePriority(priority)
    if priority == nil then
        return PRIORITY_NORMAL
    end
    if type(priority) == "string" then
        local lowered = string.lower(priority)
        if lowered == "high" then
            return PRIORITY_HIGH
        elseif lowered == "low" then
            return PRIORITY_LOW
        end
        return PRIORITY_NORMAL
    end
    if priority >= PRIORITY_HIGH then
        return PRIORITY_HIGH
    end
    if priority <= PRIORITY_LOW then
        return PRIORITY_LOW
    end
    return PRIORITY_NORMAL
end

local function getOrCreateRecord(icao)
    local record = airport_records[icao]
    if record then
        return record
    end

    record = {
        icao = icao,
        priority = PRIORITY_NORMAL,
        status = STATUS_QUEUED,
        airport = nil,
        error = nil,
        raw_block = nil,
        scan_pos = 1,
        header_parsed = false,
        bbox_points = {},
        current_pavement = nil,
        current_boundary = nil,
        current_linear_feature = nil,
        last_taxi_edge = nil,
        last_parking_stand = nil,
        pending_pavements = {},
        pavement_index = 1,
        metadata_applied = false,
        changed = false,
        persisted = false,
    }

    airport_records[icao] = record
    return record
end

local function queueFinishedBoundary(record)
    if record.current_boundary and record.current_pavement then
        record.current_pavement.boundaries[#record.current_pavement.boundaries + 1] = record.current_boundary
        record.current_boundary = nil
    end
end

local function queueFinishedPavement(record)
    queueFinishedBoundary(record)
    if record.current_pavement then
        record.pending_pavements[#record.pending_pavements + 1] = record.current_pavement
        record.current_pavement = nil
    end
end

local function markRecordChanged(record)
    if record then
        record.changed = true
    end
end

-- apt.dat painted-line-type codes that denote a runway/ILS/taxiway hold position
-- (4 = runway hold, 5 = ILS/CAT hold, 6 = taxiway-intersection hold). Linear
-- features painted with any other code are not hold markings and are discarded.
local HOLD_LINE_TYPES = { [4] = true, [5] = true, [6] = true }

-- Close out an open row-120 linear feature. Only features carrying a hold paint
-- code are kept; their (Bezier-sampled) geometry lands in airport.hold_lines.
local function queueFinishedLinearFeature(record)
    local feature = record.current_linear_feature
    record.current_linear_feature = nil
    if not feature or not HOLD_LINE_TYPES[feature.line_type] then
        return
    end

    local airport = record.airport
    if not airport then
        return
    end

    local sampled = sampleBoundary(feature.nodes, feature.closed == true)
    if not sampled or #sampled < 2 then
        return
    end

    airport.hold_lines[#airport.hold_lines + 1] = {
        coords = sampled,
        holdType = feature.line_type,
    }
    for _, coord in ipairs(sampled) do
        appendBBoxPoint(record.bbox_points, coord[1], coord[2])
    end
    markRecordChanged(record)
end

local function processAirportDataLine(record, line)
    local airport = record.airport
    local fields = splitFields(line)
    local row_code = tonumber(fields[1])
    if not row_code then
        return false
    end

    -- A row-120 linear feature is a contiguous run of node rows (111-116); the
    -- first non-node row after it terminates the feature. Flush before handling
    -- any structural row so hold lines are captured exactly once.
    if record.current_linear_feature and not (row_code >= 111 and row_code <= 116) then
        queueFinishedLinearFeature(record)
    end

    if row_code == 1 or row_code == 16 or row_code == 17 then
        queueFinishedPavement(record)
        record.scan_pos = math.huge
        return true
    end

    if row_code == 100 then
        local width_m = tonumber(fields[2])
        local surface_type = tonumber(fields[3]) or 0
        local lat1 = tonumber(fields[10])
        local lon1 = tonumber(fields[11])
        local lat2 = tonumber(fields[19])
        local lon2 = tonumber(fields[20])
        -- Per-end displaced threshold + overrun/blast-pad lengths (apt.dat 1000
        -- spec): end 1 = fields 12/13, end 2 = fields 21/22.
        local displaced1_m = tonumber(fields[12]) or 0
        local stopway1_m = tonumber(fields[13]) or 0
        local displaced2_m = tonumber(fields[21]) or 0
        local stopway2_m = tonumber(fields[22]) or 0

        if width_m and lat1 and lon1 and lat2 and lon2 then
            local polygon, heading = buildRunwayPolygon(lat1, lon1, lat2, lon2, width_m)
            local length_km = geodesic.haversineDistance(lat1, lon1, lat2, lon2)
            airport.runways[#airport.runways + 1] = {
                id1 = runwayIdWithZero(fields[9]),
                lat1 = lat1,
                lon1 = lon1,
                id2 = runwayIdWithZero(fields[18]),
                lat2 = lat2,
                lon2 = lon2,
                width_m = width_m,
                length = math.floor(length_km * 1000),
                heading = heading,
                surfaceType = surface_type,
                lightingCode = tonumber(fields[6]) or 0,
                displaced1_m = displaced1_m,
                stopway1_m = stopway1_m,
                displaced2_m = displaced2_m,
                stopway2_m = stopway2_m,
                coords = polygon,
                triangles = { { 1, 2, 3 }, { 1, 3, 4 } },
                bbox = computeBoundingBox(polygon),
            }

            appendBBoxPoint(record.bbox_points, lon1, lat1)
            appendBBoxPoint(record.bbox_points, lon2, lat2)
            for _, coord in ipairs(polygon) do
                appendBBoxPoint(record.bbox_points, coord[1], coord[2])
            end
            markRecordChanged(record)
        end
    elseif row_code == 110 then
        queueFinishedPavement(record)
        record.current_pavement = {
            surfaceType = tonumber(fields[2]) or 0,
            smoothness = tonumber(fields[3]) or 0.25,
            textureHeading = tonumber(fields[4]) or 0,
            description = table.concat(fields, " ", 5),
            boundaries = {},
        }
    elseif record.current_pavement and (row_code >= 111 and row_code <= 116) then
        if record.current_boundary == nil then
            record.current_boundary = { nodes = {}, closed = false }
        end

        local node = {
            lat = tonumber(fields[2]),
            lon = tonumber(fields[3]),
        }
        if row_code == 112 or row_code == 114 or row_code == 116 then
            node.ctrl_lat = tonumber(fields[4])
            node.ctrl_lon = tonumber(fields[5])
        end

        if node.lat and node.lon then
            record.current_boundary.nodes[#record.current_boundary.nodes + 1] = node
            appendBBoxPoint(record.bbox_points, node.lon, node.lat)
        end

        if row_code == 113 or row_code == 114 or row_code == 115 or row_code == 116 then
            record.current_boundary.closed = (row_code == 113 or row_code == 114)
            record.current_pavement.boundaries[#record.current_pavement.boundaries + 1] = record.current_boundary
            record.current_boundary = nil
        end
    elseif row_code == 120 then
        -- Close any still-open pavement so its 111-116 branch doesn't swallow the
        -- linear feature's node rows (that branch precedes this one in the chain).
        queueFinishedPavement(record)
        record.current_linear_feature = { nodes = {}, line_type = 0, closed = false }
    elseif record.current_linear_feature and (row_code >= 111 and row_code <= 116) then
        local node = {
            lat = tonumber(fields[2]),
            lon = tonumber(fields[3]),
        }
        -- Painted line type rides after the coords: field 4 for plain nodes
        -- (111/113/115), field 6 for Bezier nodes (112/114/116). End nodes
        -- (115/116) terminate the string and carry no paint code.
        local line_type
        if row_code == 112 or row_code == 114 or row_code == 116 then
            node.ctrl_lat = tonumber(fields[4])
            node.ctrl_lon = tonumber(fields[5])
            line_type = tonumber(fields[6])
        else
            line_type = tonumber(fields[4])
        end
        if line_type and line_type > 0 then
            record.current_linear_feature.line_type = line_type
        end

        if node.lat and node.lon then
            record.current_linear_feature.nodes[#record.current_linear_feature.nodes + 1] = node
        end

        if row_code == 113 or row_code == 114 then
            record.current_linear_feature.closed = true
        end
    elseif row_code == 1201 then
        local node_id = tonumber(fields[5]) or fields[5]
        local lat = tonumber(fields[2])
        local lon = tonumber(fields[3])
        if node_id ~= nil and lat and lon then
            local node = {
                id = node_id,
                lat = lat,
                lon = lon,
                usage = fields[4],
            }
            airport.taxi_routes.nodes[#airport.taxi_routes.nodes + 1] = node
            airport.taxi_routes.node_by_id[node_id] = node
            appendBBoxPoint(record.bbox_points, lon, lat)
            markRecordChanged(record)
        end
        record.last_taxi_edge = nil
    elseif row_code == 1202 then
        local edge_type = fields[5] or ""
        airport.taxi_routes.edges[#airport.taxi_routes.edges + 1] = {
            start_id = tonumber(fields[2]) or fields[2],
            end_id = tonumber(fields[3]) or fields[3],
            direction = fields[4] or "",
            edgeType = edge_type,
            name = table.concat(fields, " ", 6),
            isRunway = string.find(edge_type, "runway", 1, true) ~= nil,
            active = {},
        }
        record.last_taxi_edge = airport.taxi_routes.edges[#airport.taxi_routes.edges]
        markRecordChanged(record)
    elseif row_code == 1204 then
        if record.last_taxi_edge then
            record.last_taxi_edge.active[#record.last_taxi_edge.active + 1] = {
                mode = fields[2],
                runways = table.concat(fields, " ", 3),
            }
            markRecordChanged(record)
        end
    elseif row_code == 1300 then
        local lat = tonumber(fields[2])
        local lon = tonumber(fields[3])
        local heading = tonumber(fields[4]) or 0
        if lat and lon then
            record.last_parking_stand = {
                lat = lat,
                lon = lon,
                heading = heading,
                parkingType = fields[5] or "",
                aircraftClasses = fields[6] or "",
                name = table.concat(fields, " ", 7),
            }
            airport.parking_stands[#airport.parking_stands + 1] = record.last_parking_stand
            appendBBoxPoint(record.bbox_points, lon, lat)
            markRecordChanged(record)
        else
            record.last_parking_stand = nil
        end
    elseif row_code == 1301 then
        if record.last_parking_stand then
            record.last_parking_stand.sizeCode = fields[2] or ""
            record.last_parking_stand.operationType = fields[3] or ""
            record.last_parking_stand.airlines = table.concat(fields, " ", 4)
            markRecordChanged(record)
        end
    elseif row_code == 1302 and fields[2] == "icao_code" and (airport.name == nil or airport.name == "") then
        airport.name = table.concat(fields, " ", 4)
        markRecordChanged(record)
    end

    return true
end

-- Custom scenery can draw its pavement with scenery objects and omit every
-- row 110. Only borrow stock polygons if the two layouts share a runway.
local RUNWAY_END_TOLERANCE_KM = 0.1
local function sharesRunway(primary, base)
    local function near(lat, lon, other_lat, other_lon)
        return geodesic.haversineDistance(lat, lon, other_lat, other_lon) <= RUNWAY_END_TOLERANCE_KM
    end
    for _, a in ipairs(primary) do
        for _, b in ipairs(base) do
            if (near(a.lat1, a.lon1, b.lat1, b.lon1) and near(a.lat2, a.lon2, b.lat2, b.lon2)) or
                (near(a.lat1, a.lon1, b.lat2, b.lon2) and near(a.lat2, a.lon2, b.lat1, b.lon1)) then
                return true
            end
        end
    end
    return false
end

local function loadBasePavements(record)
    if not has_global_base or #record.pending_pavements > 0 or #record.airport.runways == 0 then return end
    local block = apt_dat.getAirportBlock(record.icao, true)
    if not block then return end

    -- Isolate stock runways (used for alignment only), routes and stands from
    -- the custom record. Node codes are also used by lines and boundaries.
    local pavement_points = {}
    local base = { airport = createAirportObject(record.icao), pending_pavements = {} }
    local pos = 1
    while pos <= #block do
        checkpoint()
        local line
        line, pos = nextBlockLine(block, pos)
        local code = tonumber(line:match("^%s*(%d+)"))
        local node = code and code >= 111 and code <= 116
        if code and not node then queueFinishedPavement(base) end
        if code == 100 or code == 110 or (node and base.current_pavement) then
            base.bbox_points = code == 100 and {} or pavement_points
            processAirportDataLine(base, line)
        end
    end
    queueFinishedPavement(base)
    if #base.pending_pavements == 0 or not sharesRunway(record.airport.runways, base.airport.runways) then return end
    record.pending_pavements = base.pending_pavements
    for i, point in ipairs(pavement_points) do
        if i % 256 == 0 then checkpoint() end
        record.bbox_points[#record.bbox_points + 1] = point
    end
end

local function finalizeParsedRecord(record)
    local airport = record.airport
    if not airport then
        return
    end

    queueFinishedPavement(record)
    queueFinishedLinearFeature(record)
    loadBasePavements(record)
    airport.ready.runways = true
    airport.ready.taxi_routes = true
    airport.ready.parking_stands = true
    airport.ready.hold_lines = true
    finalizeAirportBounds(record)

    if not record.metadata_applied then
        applyAirportMetadata(airport, lookupAirportMetadata(record.icao))
        record.metadata_applied = true
    end
    ensureAirportName(airport)

    if #record.pending_pavements == 0 then
        airport.ready.pavements = true
        record.status = STATUS_READY
    else
        airport.ready.pavements = false
        record.status = STATUS_PARTIAL
    end

    updateAirportStatus(airport)
    touchAirport(airport)
    record.raw_block = nil
    persistAirportRecord(record)
end

local function selectNextAirportRecord()
    local best = nil
    for _, record in pairs(airport_records) do
        local status = record.status
        local has_pending_pavements = record.pending_pavements and record.pavement_index <= #record.pending_pavements
        local selectable = status == STATUS_LOADING_BLOCK or status == STATUS_QUEUED or status == STATUS_PARSING or
            (status == STATUS_PARTIAL and has_pending_pavements)
        if selectable or record.worker then
            if not best or record.priority > best.priority or
                (record.priority == best.priority and (record.surface_rank or math.huge) < (best.surface_rank or math.huge)) then
                best = record
            end
        end
    end
    return best
end

local function loadAirportBlockForRecord(record)
    local bridge_status, bridge_detail = apt_dat.getStatus()
    if bridge_status == "building" or bridge_status == "idle" then
        logBridgeStatusOnce("bridge_building", "native apt.dat bridge building airport lookup")
        return false
    end
    if bridge_status == "error" then
        record.status = STATUS_ERROR
        record.error = tostring(bridge_detail)
        logBridgeStatusOnce("bridge_error_status:" .. tostring(bridge_detail),
            "native apt.dat bridge error: " .. tostring(bridge_detail))
        return true
    end

    local raw_block, reason = apt_dat.getAirportBlock(record.icao)
    if not raw_block then
        if reason == "not_found" then
            record.status = STATUS_NOT_FOUND
        elseif reason == "error" then
            record.status = STATUS_ERROR
            local _, detail = apt_dat.getStatus()
            record.error = tostring(detail)
            logBridgeStatusOnce("bridge_lookup_error:" .. tostring(detail),
                "native apt.dat bridge lookup error: " .. tostring(detail))
        end
        return true
    end

    record.raw_block = raw_block
    record.scan_pos = 1
    record.header_parsed = false
    record.status = STATUS_PARSING
    return true
end

local function beginAirportParse(record)
    local header_line, next_pos = nextBlockLine(record.raw_block, record.scan_pos)
    if not header_line then
        record.status = STATUS_ERROR
        record.error = "empty airport block"
        return
    end

    record.scan_pos = next_pos
    local header_fields = splitFields(header_line)
    local header_row = tonumber(header_fields[1])
    local header_icao = header_fields[5]
    if not (header_row == 1 or header_row == 16 or header_row == 17) or header_icao ~= record.icao then
        record.status = STATUS_ERROR
        record.error = string.format("airport block verification failed for %s", tostring(record.icao))
        sasl.logWarning(string.format(
            "Airport geometry: airport block verification failed for %s (saw row=%s icao=%s)",
            tostring(record.icao), tostring(header_row), tostring(header_icao)))
        return
    end

    record.airport = createAirportObject(record.icao)
    record.airport.elevation = tonumber(header_fields[2]) or 0
    record.airport.name = table.concat(header_fields, " ", 6)
    applyAirportMetadata(record.airport, lookupAirportMetadata(record.icao))
    record.metadata_applied = true
    ensureAirportName(record.airport)
    record.header_parsed = true
    record.changed = true
end

local function processAirportParseSlice(record, deadline)
    if not record.header_parsed then
        beginAirportParse(record)
        if record.status == STATUS_ERROR then
            return
        end
    end

    local processed_lines = 0
    local line, next_pos
    while record.raw_block and record.scan_pos <= #record.raw_block and os.clock() < deadline do
        line, next_pos = nextBlockLine(record.raw_block, record.scan_pos)
        if not line then
            record.scan_pos = #record.raw_block + 1
            break
        end

        record.scan_pos = next_pos
        processAirportDataLine(record, line)
        processed_lines = processed_lines + 1

        if processed_lines % 32 == 0 and os.clock() >= deadline then
            break
        end
    end

    if record.changed and record.airport then
        updateAirportStatus(record.airport)
        touchAirport(record.airport)
        record.changed = false
    end

    if not record.raw_block or record.scan_pos > #record.raw_block or record.scan_pos == math.huge then
        finalizeParsedRecord(record)
        sasl.logInfo(string.format(
            "Airport geometry: parsed shell %s runways=%d pavements_pending=%d taxi_edges=%d stands=%d",
            tostring(record.icao),
            #(record.airport and record.airport.runways or {}),
            math.max(0, #record.pending_pavements - record.pavement_index + 1),
            #(record.airport and record.airport.taxi_routes and record.airport.taxi_routes.edges or {}),
            #(record.airport and record.airport.parking_stands or {})))
    end
end

local function processPendingPavements(record, deadline)
    local airport = record.airport
    if not airport then
        record.status = STATUS_ERROR
        record.error = "missing airport state"
        return
    end

    local processed_any = false
    while record.pavement_index <= #record.pending_pavements and os.clock() < deadline do
        local pavement = record.pending_pavements[record.pavement_index]
        finalizePavement(airport, pavement)
        record.pavement_index = record.pavement_index + 1
        processed_any = true
    end

    if processed_any then
        updateAirportStatus(airport)
        touchAirport(airport)
    end

    if record.pavement_index > #record.pending_pavements then
        -- Collect in source order so drawing and disk encoding stay deterministic.
        -- Keep the outline fallback if GEOS could not triangulate a ring.
        for _, pavement in ipairs(airport.pavements) do
            if pavement.collect_mesh then
                checkpoint()
                local mesh = pavement.collect_mesh()
                pavement.collect_mesh = nil
                if mesh then
                    pavement.coords = mesh.coords
                    pavement.triangles = mesh.triangles
                    pavement.mergedFill = true
                end
            end
        end
        record.pending_pavements = {}
        airport.ready.pavements = true
        updateAirportStatus(airport)
        touchAirport(airport)
        record.status = STATUS_READY
        persistAirportRecord(record)
        sasl.logInfo(string.format(
            "Airport geometry: ready %s runways=%d pavements=%d taxi_edges=%d stands=%d center=%s,%s",
            tostring(record.icao), #(airport.runways or {}), #(airport.pavements or {}),
            #(airport.taxi_routes.edges or {}), #(airport.parking_stands or {}),
            tostring(airport.lat), tostring(airport.lon)))
    else
        record.status = STATUS_PARTIAL
    end
end

local function processAirportRecord(record, deadline)
    if record.status == STATUS_QUEUED then
        -- Warm path: a prior session already parsed this airport. Install it as a
        -- finished record and skip the bridge/parse pipeline entirely.
        local cached_airport = loadAirportFromDiskCache(record.icao)
        if cached_airport then
            record.airport = cached_airport
            record.status = STATUS_READY
            record.header_parsed = true
            record.metadata_applied = true
            record.persisted = true
            touchAirport(cached_airport)
            return
        end

        record.status = STATUS_LOADING_BLOCK
        checkpoint()
    end

    if record.status == STATUS_LOADING_BLOCK then
        loadAirportBlockForRecord(record)
        return
    end

    if record.status == STATUS_PARSING then
        processAirportParseSlice(record, deadline)
        return
    end

    if record.status == STATUS_PARTIAL and record.pending_pavements and record.pavement_index <= #record.pending_pavements then
        processPendingPavements(record, deadline)
    end
end

local function mapRecordStatusToPublic(record)
    if not record then
        return "not_found"
    end

    if record.status == STATUS_READY then
        return "ok"
    end
    if record.status == STATUS_NOT_FOUND then
        return "not_found"
    end
    if record.status == STATUS_ERROR then
        return "error"
    end
    if record.airport then
        return "partial"
    end
    return "pending"
end

function M.beginPrewarm()
    return beginBridgePrewarm()
end

function M.requestAirportGeometry(icao, priority)
    if not icao or icao == "" then
        return false, "not_found"
    end

    icao = string.upper(icao)
    local ok = beginBridgePrewarm()
    if not ok then
        return false, "error"
    end

    local record = getOrCreateRecord(icao)
    record.shared = true
    local normalized_priority = normalizePriority(priority)
    if normalized_priority >= PRIORITY_HIGH then
        for other_icao, other_record in pairs(airport_records) do
            if other_icao ~= icao and (other_record.priority or PRIORITY_NORMAL) >= PRIORITY_HIGH then
                other_record.priority = PRIORITY_NORMAL
            end
        end
    end

    record.priority = math.max(record.priority or PRIORITY_NORMAL, normalized_priority)
    if record.status == STATUS_NOT_FOUND then
        return false, "not_found"
    end
    if record.status == STATUS_ERROR then
        return false, "error"
    end
    if record.status == STATUS_READY then
        return true, "ok"
    end
    return true, "pending"
end

-- Replace only the planner's demand. Keep completed entries and work
-- requested independently by PA-3 or the procedure preview.
function M.setSurfaceAirports(order)
    local wanted = {}
    for index, icao in ipairs(order) do
        local record = getOrCreateRecord(icao)
        wanted[icao] = true
        record.surface_rank = index
    end
    for icao, record in pairs(airport_records) do
        if record.surface_rank and not wanted[icao] then
            record.surface_rank = nil
            if not record.shared and record.status ~= STATUS_READY then
                airport_records[icao] = nil
            end
        end
    end
end

function M.getAirportGeometry(icao)
    if not icao or icao == "" then
        return nil, "not_found"
    end

    icao = string.upper(icao)
    local record = airport_records[icao]
    if not record then
        return nil, "pending"
    end

    local status = mapRecordStatusToPublic(record)
    if status == "not_found" or status == "error" then
        return nil, status
    end
    return record.airport, status
end

function M.getNearestAirportCandidate(lat, lon, radius_km)
    if not lat or not lon or not radius_km or radius_km <= 0 then
        return nil, "not_found"
    end

    if not gis.isCacheLoaded() then
        if nearest_airport_log_key ~= "cache_not_loaded" then
            nearest_airport_log_key = "cache_not_loaded"
            sasl.logInfo("Airport geometry: navaid cache not loaded yet, cannot resolve nearest airport")
        end
        return nil, "pending"
    end

    local candidates = gis.queryRadius(lat, lon, radius_km, { NAV_AIRPORT })
    local candidate_count = #(candidates or {})
    local airport_nav = nil
    local candidate = nil
    for _, nav in ipairs(candidates or {}) do
        candidate = buildValidatedAirportCandidate(nav)
        if candidate then
            airport_nav = nav
            break
        end
    end

    if airport_nav and candidate then
        local key = tostring(candidate.icao) .. ":" .. tostring(candidate_count)
        if nearest_airport_log_key ~= key then
            nearest_airport_log_key = key
            sasl.logInfo(string.format("Airport geometry: nearest airport %s from %d candidates within %.1fkm",
                tostring(candidate.icao), candidate_count, radius_km))
        end
        return candidate, "ok"
    end

    local key = string.format("none:%.3f:%.3f:%.1f:%d", lat, lon, radius_km, candidate_count)
    if nearest_airport_log_key ~= key then
        nearest_airport_log_key = key
        sasl.logInfo(string.format("Airport geometry: no airport found near %.3f,%.3f within %.1fkm (candidates=%d)",
            lat, lon, radius_km, candidate_count))
    end
    return nil, "not_found"
end

function M.getAirportCandidates(lat, lon, radius_km, limit)
    if not lat or not lon or not radius_km or radius_km <= 0 then
        return {}, "not_found"
    end

    if not gis.isCacheLoaded() then
        if nearest_airport_log_key ~= "cache_not_loaded" then
            nearest_airport_log_key = "cache_not_loaded"
            sasl.logInfo("Airport geometry: navaid cache not loaded yet, cannot resolve airport candidates")
        end
        return {}, "pending"
    end

    local cache_key = buildAirportCandidateQueryKey(lat, lon, radius_km)
    local cached = airport_candidate_cache[cache_key]
    if cached and cached.reason == "ok" then
        local candidates = cloneAirportCandidateList(cached.candidates)
        if limit and limit > 0 and #candidates > limit then
            local trimmed = {}
            for i = 1, limit do
                trimmed[i] = candidates[i]
            end
            candidates = trimmed
        end
        return candidates, "ok"
    elseif cached and cached.reason == "not_found" then
        return {}, "not_found"
    end

    local raw_candidates = gis.queryRadius(lat, lon, radius_km, { NAV_AIRPORT }) or {}
    local candidates = {}

    for _, nav in ipairs(raw_candidates) do
        local candidate = buildValidatedAirportCandidate(nav)
        if candidate then
            candidate.distance_km = geodesic.haversineDistance(lat, lon, candidate.lat or lat, candidate.lon or lon) or 0
            candidates[#candidates + 1] = candidate
        end
    end

    table.sort(candidates, function(a, b)
        if (a.distance_km or 0) == (b.distance_km or 0) then
            return tostring(a.icao or "") < tostring(b.icao or "")
        end
        return (a.distance_km or 0) < (b.distance_km or 0)
    end)

    if limit and limit > 0 and #candidates > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = candidates[i]
        end
        candidates = trimmed
    end

    if #candidates == 0 then
        airport_candidate_cache[cache_key] = {
            candidates = {},
            reason = "not_found",
        }
        return {}, "not_found"
    end

    airport_candidate_cache[cache_key] = {
        candidates = cloneAirportCandidateList(candidates),
        reason = "ok",
    }

    local result = cloneAirportCandidateList(candidates)
    if limit and limit > 0 and #result > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = result[i]
        end
        result = trimmed
    end

    return result, "ok"
end

function M.getNearestAirportGeometry(lat, lon, radius_km)
    local candidate, reason = M.getNearestAirportCandidate(lat, lon, radius_km)
    if not candidate then
        return nil, reason
    end

    M.requestAirportGeometry(candidate.icao, PRIORITY_NORMAL)
    local airport, status = M.getAirportGeometry(candidate.icao)
    if airport then
        airport.lat = airport.lat or candidate.lat
        airport.lon = airport.lon or candidate.lon
        if candidate.name and candidate.name ~= "" then
            airport.name = airport.name ~= "" and airport.name or candidate.name
        end
        return airport, status
    end
    return candidate, "pending"
end

function M.pumpAirportGeometryJobs(budget_sec)
    local ok = beginBridgePrewarm()
    if not ok then
        return false
    end

    local deadline = os.clock() + math.max(0.0001, tonumber(budget_sec) or 0.001)
    local progressed = false

    while os.clock() < deadline do
        local record = selectNextAirportRecord()
        if not record then
            break
        end

        local before_status = record.status
        local before_version = record.airport and record.airport.version or -1
        slice_deadline = deadline
        if not geo_store then
            store_worker = store_worker or coroutine.create(openGeoStore)
            local success, err = coroutine.resume(store_worker)
            if not success then error(err) end
            if not geo_store then break end
            store_worker = nil
            if os.clock() >= deadline then break end
        end

        record.worker = record.worker or coroutine.create(processAirportRecord)
        local success, err = coroutine.resume(record.worker, record, deadline)
        if not success then error(err) end
        if coroutine.status(record.worker) == "dead" then record.worker = nil end
        local after_version = record.airport and record.airport.version or -1

        if record.status ~= before_status or after_version ~= before_version then
            progressed = true
        end

        if record.worker or record.status == STATUS_LOADING_BLOCK or record.status == STATUS_READY then
            break
        end
    end

    return progressed
end

function M.hasPendingJobs()
    if selectNextAirportRecord() ~= nil then
        return true
    end

    local bridge_status = apt_dat.getStatus()
    return bridge_status == "building" or bridge_status == "idle"
end

function M.invalidateAirportGeometryCache()
    airport_records = {}
    airport_candidate_cache = {}
    nearest_airport_log_key = nil
    bridge_log_key = nil
    -- Drop the in-memory store handle; it reopens lazily and the on-disk file
    -- self-invalidates when the apt.dat fingerprint no longer matches.
    geo_store = nil
    store_worker = nil
    apt_dat.invalidate()
end

return M
