-- gis/airway_database.lua: Airway database for FPLN Editor Map
-- Parses X-Plane earth_awy.dat file (XP-AWY1100 format) and provides
-- spatial queries for rendering airways on the map.
--
-- Airways reference fixes by name, so coordinates must be resolved
-- from the navaid database or X-Plane's findNavAid function.

local M = {}
local navaid_db = request("gis/navaid_database.lua")
local geodesic = request("gis/geodesic.lua")
local cache_io = request("gis/cache_io.lua")

-- Custom navaid types for airways (matching navaid_database.lua pattern)
M.NAV_AIRWAY_HIGH = 103
M.NAV_AIRWAY_LOW = 104

-- Airway cache structure
local airwayCache = {
    loaded = false,
    loading = false,
    highSegments = {},  -- level=2 segments with resolved coords
    lowSegments = {},   -- level=1 segments with resolved coords
    spatialIndex = {},  -- Grid-based index for viewport queries (5-degree cells)
    stats = {
        totalSegments = 0,
        highSegments = 0,
        lowSegments = 0,
        unresolvedFixes = 0,
        uniqueAirways = {},
    }
}

-- Grid cell size for spatial index (degrees)
local GRID_CELL_SIZE = 5

--------------------------------------------------------------------------------
-- Fix Coordinate Resolution
--------------------------------------------------------------------------------

-- Cache for resolved fix coordinates to avoid repeated lookups
local fixCoordCache = {}

local function haversineKm(lat1, lon1, lat2, lon2)
    if geodesic and geodesic.haversineDistance then
        return geodesic.haversineDistance(lat1, lon1, lat2, lon2)
    end
    return nil
end

local function pickClosest(candidates, hintLat, hintLon)
    if not candidates or #candidates == 0 then
        return nil, nil
    end
    if not hintLat or not hintLon or not geodesic or not geodesic.haversineDistance then
        return candidates[1].lat, candidates[1].lon
    end
    local best
    local bestDist
    for _, cand in ipairs(candidates) do
        local d = haversineKm(hintLat, hintLon, cand.lat, cand.lon)
        if d and (not bestDist or d < bestDist) then
            bestDist = d
            best = cand
        end
    end
    return best and best.lat or nil, best and best.lon or nil
end

local function pickClosestPair(candsA, candsB)
    if not candsA or #candsA == 0 or not candsB or #candsB == 0 then
        return nil, nil, nil, nil
    end
    if not geodesic or not geodesic.haversineDistance then
        return candsA[1].lat, candsA[1].lon, candsB[1].lat, candsB[1].lon
    end
    local bestA, bestB
    local bestDist
    for _, a in ipairs(candsA) do
        for _, b in ipairs(candsB) do
            local d = haversineKm(a.lat, a.lon, b.lat, b.lon)
            if d and (not bestDist or d < bestDist) then
                bestDist = d
                bestA = a
                bestB = b
            end
        end
    end
    return bestA and bestA.lat or nil, bestA and bestA.lon or nil,
        bestB and bestB.lat or nil, bestB and bestB.lon or nil
end

-- Get grid cell key for a coordinate
local function getGridKey(lat, lon)
    local lat_cell = math.floor(lat / GRID_CELL_SIZE)
    local lon_cell = math.floor(lon / GRID_CELL_SIZE)
    return lat_cell .. ":" .. lon_cell
end

-- Resolve fix coordinates using X-Plane's findNavAid or navaid cache
-- Returns list of candidates or nil if not found
local function resolveFixCandidates(id, region, navType)
    -- Check cache first
    local cacheKey = id .. "|" .. region .. "|" .. tostring(navType)
    if fixCoordCache[cacheKey] then
        local cached = fixCoordCache[cacheKey]
        if cached.valid then
            return cached.candidates
        end
        return nil
    end

    -- Convert airway fix type to X-Plane nav type
    local xpNavType
    if navType == 11 then
        xpNavType = NAV_FIX  -- Fix (type 11 in SASL)
    elseif navType == 2 then
        xpNavType = NAV_NDB  -- NDB
    elseif navType == 3 then
        xpNavType = NAV_VOR  -- VOR/TACAN/DME
    else
        fixCoordCache[cacheKey] = { valid = false }
        return nil
    end

    -- Fast path: use prebuilt navaid cache if available
    if navaid_db and navaid_db.isCacheLoaded and navaid_db.isCacheLoaded() and navaid_db.getCoordsById then
        local candidates = navaid_db.getCoordsById(xpNavType, id)
        if candidates and #candidates > 0 then
            fixCoordCache[cacheKey] = { valid = true, candidates = candidates }
            return candidates
        end
    end

    -- Try to find the navaid using SASL's findNavAid
    -- Signature: findNavAid(name, id, lat, lon, freq, type)
    local navId = sasl.findNavAid(nil, id, nil, nil, nil, xpNavType)

    if navId and navId ~= NAV_NOT_FOUND then
        local nType, lat, lon, alt, freq, heading, navIdStr, name = sasl.getNavAidInfo(navId)
        if lat and lon then
            fixCoordCache[cacheKey] = { valid = true, candidates = { { lat = lat, lon = lon } } }
            return fixCoordCache[cacheKey].candidates
        end
    end

    -- Not found
    fixCoordCache[cacheKey] = { valid = false }
    return nil
end

--------------------------------------------------------------------------------
-- Airway Data Parsing
--------------------------------------------------------------------------------

-- Parse a single airway segment line
-- Returns segment table or nil if invalid
local function parseSegmentLine(line)
    -- Split line by whitespace
    local fields = {}
    for field in line:gmatch("%S+") do
        table.insert(fields, field)
    end

    -- Need at least 11 fields
    if #fields < 11 then
        return nil
    end

    local segment = {
        startId = fields[1],
        startRegion = fields[2],
        startType = tonumber(fields[3]),
        endId = fields[4],
        endRegion = fields[5],
        endType = tonumber(fields[6]),
        direction = fields[7],  -- N, F, or B
        level = tonumber(fields[8]),  -- 1=Low, 2=High
        baseAlt = tonumber(fields[9]),  -- hundreds of feet
        topAlt = tonumber(fields[10]),  -- hundreds of feet
        airwayNames = fields[11],  -- e.g., "J13-J14-J15"
    }

    -- Validate required fields
    if not segment.startType or not segment.endType or
       not segment.level or not segment.baseAlt or not segment.topAlt then
        return nil
    end

    return segment
end

-- Add segment to spatial index
local function addToSpatialIndex(segment)
    -- Add to grid cells that the segment might cross
    local lat1, lon1 = segment.startLat, segment.startLon
    local lat2, lon2 = segment.endLat, segment.endLon

    -- Get bounding box
    local minLat = math.min(lat1, lat2)
    local maxLat = math.max(lat1, lat2)
    local minLon = math.min(lon1, lon2)
    local maxLon = math.max(lon1, lon2)

    -- Cache bbox for later visibility checks
    segment.bbox = {
        min_lat = minLat,
        max_lat = maxLat,
        min_lon = minLon,
        max_lon = maxLon
    }

    -- Add to all cells in bounding box
    local startLatCell = math.floor(minLat / GRID_CELL_SIZE)
    local endLatCell = math.floor(maxLat / GRID_CELL_SIZE)
    local startLonCell = math.floor(minLon / GRID_CELL_SIZE)
    local endLonCell = math.floor(maxLon / GRID_CELL_SIZE)

    for latCell = startLatCell, endLatCell do
        for lonCell = startLonCell, endLonCell do
            local key = latCell .. ":" .. lonCell
            if not airwayCache.spatialIndex[key] then
                airwayCache.spatialIndex[key] = {}
            end
            table.insert(airwayCache.spatialIndex[key], segment)
        end
    end
end

--------------------------------------------------------------------------------
-- Disk Cache Persistence (fingerprint + serialize/load)
--------------------------------------------------------------------------------

-- Bump when the on-disk airway format or build logic changes.
local AWY_SCHEMA_VERSION = 1

-- How many parsed lines to process per coroutine yield during the async build.
local AWY_YIELD_EVERY = 4000

local function awyDataPath()
    local root = sasl.getXPlanePath()
    local custom = root .. "/Custom Data/earth_awy.dat"
    local f = io.open(custom, "rb")
    if f then
        f:close()
        return custom
    end
    return root .. "/Resources/default data/earth_awy.dat"
end

local function airwayCacheFilePath()
    return sasl.getAircraftPath() .. "/plugins/sasl/data/output/fpln_airway_cache.dat"
end

-- Airway coords are resolved against the navaid DB, so the fingerprint folds in
-- both the earth_awy.dat AIRAC cycle and the full navaid source fingerprint.
local function computeAirwayFingerprint()
    return table.concat({
        "schema=" .. AWY_SCHEMA_VERSION,
        "awy=" .. navaid_db.getNavDataCycle("earth_awy.dat"),
        "nav=" .. navaid_db.computeSourceFingerprint(),
    }, "|")
end

local function resetAirwayCache()
    airwayCache.highSegments = {}
    airwayCache.lowSegments = {}
    airwayCache.spatialIndex = {}
    airwayCache.stats = {
        totalSegments = 0,
        highSegments = 0,
        lowSegments = 0,
        unresolvedFixes = 0,
        uniqueAirways = {},
    }
end

-- Finalize a resolved segment: midpoint, list assignment, spatial index, stats.
local function indexResolvedSegment(segment)
    segment.midLat = (segment.startLat + segment.endLat) / 2
    segment.midLon = (segment.startLon + segment.endLon) / 2

    if segment.level == 2 then
        table.insert(airwayCache.highSegments, segment)
        airwayCache.stats.highSegments = airwayCache.stats.highSegments + 1
    else
        table.insert(airwayCache.lowSegments, segment)
        airwayCache.stats.lowSegments = airwayCache.stats.lowSegments + 1
    end

    addToSpatialIndex(segment)

    if segment.airwayNames then
        for name in segment.airwayNames:gmatch("[^%-]+") do
            airwayCache.stats.uniqueAirways[name] = true
        end
    end

    airwayCache.stats.totalSegments = airwayCache.stats.totalSegments + 1
end

-- Column layout for the resolved-segment cache (see gis/cache_io.lua).
local function buildAirwaySpec()
    local segments = {}
    for _, s in ipairs(airwayCache.highSegments) do segments[#segments + 1] = s end
    for _, s in ipairs(airwayCache.lowSegments) do segments[#segments + 1] = s end
    return {
        { name = "awy", records = segments,
          doubleCols = { "startType", "endType", "level", "baseAlt", "topAlt",
                         "startLat", "startLon", "endLat", "endLon" },
          stringCols = { "startId", "startRegion", "endId", "endRegion", "direction", "airwayNames" } },
    }
end

-- Serialize resolved segments to disk. Skips both the earth_awy.dat parse and the
-- fix-resolution pass on subsequent loads.
local function serializeToDisk()
    local ok = cache_io.write(airwayCacheFilePath(), computeAirwayFingerprint(), buildAirwaySpec())
    if ok then
        sasl.logInfo("Airway Database: Cache written to disk (" ..
            airwayCache.stats.totalSegments .. " segments)")
    else
        sasl.logWarning("Airway Database: Could not write cache to " .. airwayCacheFilePath())
    end
    return ok
end

-- Load resolved segments from disk if present and the fingerprint matches.
local function loadFromDisk()
    local data = cache_io.read(airwayCacheFilePath(), computeAirwayFingerprint(), buildAirwaySpec())
    if not data or not data.awy then
        return false
    end

    resetAirwayCache()
    for _, segment in ipairs(data.awy.records) do
        if segment.startLat and segment.startLon and segment.endLat and segment.endLon then
            indexResolvedSegment(segment)
        end
    end

    airwayCache.loaded = true
    sasl.logInfo(string.format(
        "Airway Database: Loaded cache from disk, fingerprint match (%d segments: %d high, %d low)",
        airwayCache.stats.totalSegments, airwayCache.stats.highSegments, airwayCache.stats.lowSegments))
    return true
end

--------------------------------------------------------------------------------
-- Airway Database Building
--------------------------------------------------------------------------------

-- Parse earth_awy.dat and resolve fix coordinates against the navaid DB.
-- Requires the navaid cache to be loaded. yieldFn (optional) spreads the work
-- across frames when driven by a coroutine.
local function parseAndBuild(yieldFn)
    local awayPath = awyDataPath()
    local file = io.open(awayPath, "r")
    if not file then
        sasl.logWarning("Airway Database: Could not open " .. awayPath)
        airwayCache.loaded = true
        return 0
    end

    sasl.logInfo("Airway Database: Loading from " .. awayPath)
    resetAirwayCache()

    local lineNum = 0
    local skippedHeader = false
    local unresolvedCount = 0
    local totalParsed = 0

    while true do
        local line = file:read("*line")
        if line == nil then break end
        lineNum = lineNum + 1

        if not skippedHeader then
            if lineNum <= 2 then
                goto continue
            end
            skippedHeader = true
        end

        if line:match("^%s*99%s*$") then
            break
        end

        if not line:match("%S") then
            goto continue
        end

        local segment = parseSegmentLine(line)
        if not segment then
            goto continue
        end

        totalParsed = totalParsed + 1
        if yieldFn and totalParsed % AWY_YIELD_EVERY == 0 then
            yieldFn()
        end

        local startCandidates = resolveFixCandidates(segment.startId, segment.startRegion, segment.startType)
        if not startCandidates then
            unresolvedCount = unresolvedCount + 1
            goto continue
        end

        local endCandidates = resolveFixCandidates(segment.endId, segment.endRegion, segment.endType)
        if not endCandidates then
            unresolvedCount = unresolvedCount + 1
            goto continue
        end

        local startLat, startLon, endLat, endLon
        if #startCandidates == 1 and #endCandidates == 1 then
            startLat, startLon = startCandidates[1].lat, startCandidates[1].lon
            endLat, endLon = endCandidates[1].lat, endCandidates[1].lon
        elseif #startCandidates == 1 then
            startLat, startLon = startCandidates[1].lat, startCandidates[1].lon
            endLat, endLon = pickClosest(endCandidates, startLat, startLon)
        elseif #endCandidates == 1 then
            endLat, endLon = endCandidates[1].lat, endCandidates[1].lon
            startLat, startLon = pickClosest(startCandidates, endLat, endLon)
        else
            startLat, startLon, endLat, endLon = pickClosestPair(startCandidates, endCandidates)
        end

        if not startLat or not endLat then
            unresolvedCount = unresolvedCount + 1
            goto continue
        end

        segment.startLat = startLat
        segment.startLon = startLon
        segment.endLat = endLat
        segment.endLon = endLon

        indexResolvedSegment(segment)

        ::continue::
    end

    file:close()
    airwayCache.stats.unresolvedFixes = unresolvedCount

    local uniqueCount = 0
    for _ in pairs(airwayCache.stats.uniqueAirways) do
        uniqueCount = uniqueCount + 1
    end

    sasl.logInfo(string.format(
        "Airway Database: Parsed %d segments (%d high, %d low) from %d lines. %d unresolved fixes. %d unique airways.",
        airwayCache.stats.totalSegments,
        airwayCache.stats.highSegments,
        airwayCache.stats.lowSegments,
        totalParsed,
        unresolvedCount,
        uniqueCount
    ))

    return airwayCache.stats.totalSegments
end

-- In-progress build worker (module-local; nil is safe for a local upvalue).
local buildCoroutine = nil

local function runBuildWorker()
    if loadFromDisk() then
        return
    end

    local startTime = os.clock()
    parseAndBuild(coroutine.yield)
    serializeToDisk()
    airwayCache.loaded = true
    sasl.logInfo(string.format("Airway Database: Build complete in %.2f sec (%d segments)",
        os.clock() - startTime, airwayCache.stats.totalSegments))
end

local function ensureBuildStarted()
    if airwayCache.loaded then
        return
    end
    if not buildCoroutine then
        airwayCache.loading = true
        buildCoroutine = coroutine.create(runBuildWorker)
    end
end

-- True while a cold airway build is in progress.
function M.isBuilding()
    return buildCoroutine ~= nil and not airwayCache.loaded
end

-- Drive the airway build for up to budgetSec seconds this frame. Returns true
-- once the cache is fully loaded. Requires the navaid cache to be loaded first
-- (for the cold path; the disk path needs no navaids).
function M.pumpBuild(budgetSec)
    if airwayCache.loaded then
        return true
    end
    ensureBuildStarted()

    local deadline = os.clock() + (budgetSec or 0.008)
    repeat
        local ok, err = coroutine.resume(buildCoroutine)
        if not ok then
            sasl.logWarning("Airway Database: Build failed: " .. tostring(err))
            buildCoroutine = nil
            airwayCache.loading = false
            return false
        end
        if coroutine.status(buildCoroutine) == "dead" then
            buildCoroutine = nil
            airwayCache.loading = false
            return airwayCache.loaded
        end
    until os.clock() >= deadline

    return false
end

-- Load and parse the airway database. Prefers the on-disk cache; otherwise parses
-- earth_awy.dat (drains any in-progress async build). Returns segments loaded.
function M.loadDatabase()
    if airwayCache.loaded then
        return airwayCache.stats.totalSegments
    end

    ensureBuildStarted()
    while buildCoroutine do
        local ok, err = coroutine.resume(buildCoroutine)
        if not ok then
            sasl.logWarning("Airway Database: Build failed: " .. tostring(err))
            buildCoroutine = nil
            break
        end
        if coroutine.status(buildCoroutine) == "dead" then
            buildCoroutine = nil
        end
    end
    airwayCache.loading = false

    return airwayCache.stats.totalSegments
end

--------------------------------------------------------------------------------
-- Public Query API
--------------------------------------------------------------------------------

-- Check if airway database is loaded
function M.isLoaded()
    return airwayCache.loaded
end

-- Check if airway database is currently loading
function M.isLoading()
    return airwayCache.loading
end

-- Query airway segments within a viewport
--- @param minLat number
--- @param maxLat number
--- @param minLon number
--- @param maxLon number
--- @param level number
function M.queryViewport(minLat, maxLat, minLon, maxLon, level)
    if not airwayCache.loaded then
        return {}
    end

    local results = {}
    local seen = {}  -- Deduplicate segments

    local function wrapLon(lon)
        while lon > 180 do lon = lon - 360 end
        while lon < -180 do lon = lon + 360 end
        return lon
    end

    local function lonRangeWraps(minL, maxL)
        if (maxL - minL) >= 360 then
            return false, true
        end
        local wmin = wrapLon(minL)
        local wmax = wrapLon(maxL)
        return wmin > wmax, false
    end

    local function lonOverlaps(segMin, segMax, viewMin, viewMax, wraps, unlimited)
        if unlimited then
            return true
        end
        if not wraps then
            return not (segMax < viewMin or segMin > viewMax)
        end
        -- Wrapped viewport: [viewMin, 180] U [-180, viewMax]
        return segMax >= viewMin or segMin <= viewMax
    end

    -- Get grid cells that overlap with viewport (handle dateline wrapping)
    local startLatCell = math.floor(minLat / GRID_CELL_SIZE)
    local endLatCell = math.floor(maxLat / GRID_CELL_SIZE)
    local wraps, unlimited = lonRangeWraps(minLon, maxLon)
    local viewMinLon = wrapLon(minLon)
    local viewMaxLon = wrapLon(maxLon)

    for latCell = startLatCell, endLatCell do
        local function scanLonRange(lonStart, lonEnd)
            local startLonCell = math.floor(lonStart / GRID_CELL_SIZE)
            local endLonCell = math.floor(lonEnd / GRID_CELL_SIZE)
            for lonCell = startLonCell, endLonCell do
                local key = latCell .. ":" .. lonCell
                local cellSegments = airwayCache.spatialIndex[key]

                if cellSegments then
                    for _, segment in ipairs(cellSegments) do
                        -- Check level filter
                        if level and segment.level ~= level then
                            goto continue
                        end

                        -- Create unique key for deduplication
                        local segKey = segment.startId .. "|" .. segment.endId .. "|" .. segment.level
                        if seen[segKey] then
                            goto continue
                        end

                        local bbox = segment.bbox
                        if not bbox then
                            goto continue
                        end

                        -- Polar-friendly visibility: if center is near pole, ignore lon check
                        local centerLat = (minLat + maxLat) / 2
                        local POLAR_THRESHOLD = 70
                        local latVisible
                        if centerLat > POLAR_THRESHOLD then
                            latVisible = bbox.max_lat >= minLat
                            if latVisible then
                                seen[segKey] = true
                                table.insert(results, segment)
                            end
                            goto continue
                        elseif centerLat < -POLAR_THRESHOLD then
                            latVisible = bbox.min_lat <= maxLat
                            if latVisible then
                                seen[segKey] = true
                                table.insert(results, segment)
                            end
                            goto continue
                        end

                        -- Standard bbox overlap (lon wrap-aware)
                        if not (bbox.max_lat < minLat or bbox.min_lat > maxLat) then
                            if lonOverlaps(bbox.min_lon, bbox.max_lon, viewMinLon, viewMaxLon, wraps, unlimited) then
                                seen[segKey] = true
                                table.insert(results, segment)
                            end
                        end

                        ::continue::
                    end
                end
            end
        end

        if unlimited then
            scanLonRange(-180, 180)
        elseif wraps then
            scanLonRange(viewMinLon, 180)
            scanLonRange(-180, viewMaxLon)
        else
            scanLonRange(viewMinLon, viewMaxLon)
        end
    end

    return results
end

-- Get all high-level airway segments (for direct access)
function M.getHighSegments()
    return airwayCache.highSegments
end

-- Get all low-level airway segments (for direct access)
function M.getLowSegments()
    return airwayCache.lowSegments
end

-- Get database statistics
function M.getStats()
    return {
        loaded = airwayCache.loaded,
        loading = airwayCache.loading,
        totalSegments = airwayCache.stats.totalSegments,
        highSegments = airwayCache.stats.highSegments,
        lowSegments = airwayCache.stats.lowSegments,
        unresolvedFixes = airwayCache.stats.unresolvedFixes,
    }
end

-- Clear the airway cache (for testing or reload scenarios)
function M.clearCache()
    airwayCache = {
        loaded = false,
        loading = false,
        highSegments = {},
        lowSegments = {},
        spatialIndex = {},
        stats = {
            totalSegments = 0,
            highSegments = 0,
            lowSegments = 0,
            unresolvedFixes = 0,
            uniqueAirways = {},
        }
    }
    fixCoordCache = {}
    buildCoroutine = nil
    sasl.logInfo("Airway Database: Cache cleared")
end

-- Rebuild the cache (force a fresh build, ignoring/overwriting the disk cache).
function M.rebuildCache()
    os.remove(airwayCacheFilePath())
    M.clearCache()
    return M.loadDatabase()
end

return M