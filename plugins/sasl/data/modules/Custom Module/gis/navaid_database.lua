-- gis/navaid_database.lua: Global navaid database
-- Builds a complete in-memory cache of all navaids from X-Plane's navigation database
-- for fast spatial queries without repeated SASL findNavAid calls
--
-- Used by both the FPLN Editor Map and the PA-3 moving map.

local M = {}
local scenery_paths = request("gis/scenery_paths.lua")
local cache_io = request("gis/cache_io.lua")

-- Global navaid cache (built once at startup)
-- Structure: { vor = {...}, ndb = {...}, fix = {...}, airport = {...} }
local globalCache = {
    vor = {},
    ndb = {},
    fix = {},
    airport = {},
    loaded = false,
    lastUpdate = 0,
    totalCount = 0
}

-- Fast lookup index: id -> { { lat, lon, navId, name } ... }
local idIndex = {
    [NAV_VOR] = {},
    [NAV_NDB] = {},
    [NAV_FIX] = {},
    [NAV_AIRPORT] = {}
}

local airportIndexById = {}

-- Custom navaid type for RSBN (loaded separately from rsbn.dat)
M.NAV_RSBN = 100

-- Custom navaid types for VLF stations
M.NAV_VLF_ALPHA = 101  -- RSDN-20 Alpha VLF stations
M.NAV_VLF_OMEGA = 102  -- Omega VLF stations

-- RSBN database (loaded from rsbn.dat file)
local rsbnDatabase = {}
local rsbnLoaded = false

-- VLF database (from the RSDN station catalog)
local vlfDatabase = {}
local vlfLoaded = false
local customAirportOverlayCount = 0

local function splitFields(line)
    local fields = {}
    for field in string.gmatch(line or "", "%S+") do
        fields[#fields + 1] = field
    end
    return fields
end

local function uppercaseId(id)
    return string.upper(id or "")
end

local function parseAirportHeader(fields)
    local row_code = tonumber(fields[1])
    if row_code ~= 1 and row_code ~= 16 and row_code ~= 17 then
        return nil
    end

    local icao = uppercaseId(fields[5])
    if icao == "" then
        return nil
    end

    return {
        type = NAV_AIRPORT,
        lat_sum = 0,
        lon_sum = 0,
        point_count = 0,
        alt = tonumber(fields[2]) or 0,
        freq = 0,
        heading = 0,
        id = icao,
        name = table.concat(fields, " ", 6),
        hasDME = false,
    }
end

local function addAirportPoint(record, lat, lon)
    lat = tonumber(lat)
    lon = tonumber(lon)
    if record and lat and lon and lat >= -90 and lat <= 90 and lon >= -180 and lon <= 180 then
        record.lat_sum = record.lat_sum + lat
        record.lon_sum = record.lon_sum + lon
        record.point_count = record.point_count + 1
    end
end

local function addCustomAirportToCache(record, source_path, source_priority)
    if not record or record.point_count <= 0 or record.id == "" then
        return "skipped"
    end

    local entry = {
        navId = nil,
        type = NAV_AIRPORT,
        lat = record.lat_sum / record.point_count,
        lon = record.lon_sum / record.point_count,
        alt = record.alt or 0,
        freq = 0,
        heading = 0,
        id = record.id,
        name = record.name or record.id,
        hasDME = false,
        source = "custom_scenery",
        source_path = source_path,
        source_priority = source_priority,
    }

    local existing_index = airportIndexById[entry.id]
    if existing_index then
        local existing = globalCache.airport[existing_index]
        if existing and existing.source == "custom_scenery" and
            (tonumber(existing.source_priority) or math.huge) <= source_priority then
            return "skipped"
        end
        globalCache.airport[existing_index] = entry
    else
        globalCache.airport[#globalCache.airport + 1] = entry
        airportIndexById[entry.id] = #globalCache.airport
    end

    idIndex[NAV_AIRPORT][entry.id] = {
        {
            lat = entry.lat,
            lon = entry.lon,
            navId = entry.navId,
            name = entry.name,
            source = entry.source,
            source_path = entry.source_path,
        }
    }

    return existing_index and "replaced" or "added"
end

local function loadCustomAirportDatabase()
    local paths = scenery_paths.getCustomAptDatPaths()
    local added = 0
    local replaced = 0
    local skipped = 0

    for path_index, path in ipairs(paths) do
        local file = io.open(path, "r")
        if file then
            local current = nil
            local file_added = 0
            local file_replaced = 0
            local file_skipped = 0
            local file_headers = 0

            sasl.logInfo("FPLN Map: Loading Custom Scenery airport data: " .. tostring(path))

            local function finishCurrent()
                if current then
                    local result = addCustomAirportToCache(current, path, path_index)
                    if result == "replaced" then
                        replaced = replaced + 1
                        file_replaced = file_replaced + 1
                    elseif result == "added" then
                        added = added + 1
                        file_added = file_added + 1
                    else
                        skipped = skipped + 1
                        file_skipped = file_skipped + 1
                    end
                    current = nil
                end
            end

            for line in file:lines() do
                local fields = splitFields(line)
                local row_code = tonumber(fields[1])

                if row_code == 1 or row_code == 16 or row_code == 17 then
                    finishCurrent()
                    current = parseAirportHeader(fields)
                    if current then
                        file_headers = file_headers + 1
                    end
                elseif current then
                    if row_code == 100 then
                        addAirportPoint(current, fields[10], fields[11])
                        addAirportPoint(current, fields[19], fields[20])
                    elseif row_code == 102 then
                        addAirportPoint(current, fields[2], fields[3])
                    end
                end
            end

            finishCurrent()
            file:close()
            sasl.logInfo(string.format(
                "FPLN Map: Loaded Custom Scenery airport data from %s (headers=%d, added=%d, replaced=%d, skipped=%d)",
                tostring(path), file_headers, file_added, file_replaced, file_skipped))
        else
            sasl.logWarning("FPLN Map: Could not open custom apt.dat at " .. tostring(path))
        end
    end

    customAirportOverlayCount = replaced
    if added > 0 or replaced > 0 then
        sasl.logInfo(string.format(
            "FPLN Map: Applied Custom Scenery airport overlays (%d added, %d replaced, %d skipped, %d apt.dat files)",
            added, replaced, skipped, #paths))
    else
        sasl.logInfo("FPLN Map: No Custom Scenery airport overlays found")
    end

    return added, replaced
end

--------------------------------------------------------------------------------
-- RSBN Database Loading
--------------------------------------------------------------------------------

-- Load RSBN beacons from rsbn.dat file
-- Returns: number of beacons loaded
local function loadRSBNDatabase()
    if rsbnLoaded then
        return #rsbnDatabase
    end

    local path = sasl.getAircraftPath() .. "/rsbn.dat"
    local file = io.open(path, "r")

    if not file then
        sasl.logWarning("FPLN Map: Could not open rsbn.dat at " .. path)
        rsbnLoaded = true
        return 0
    end

    rsbnDatabase = {}
    local lineNum = 0

    while true do
        local line = file:read("*line")
        lineNum = lineNum + 1

        if line == nil then break end

        -- Skip empty lines and comments
        if line:match("%S") and not line:match("^#") then
            -- Parse: channel|name|code|freq|lat|lon|elev
            local fields = {}
            for field in line:gmatch("([^|]+)") do
                table.insert(fields, field)
            end

            if #fields >= 7 then
                local channel = tonumber(fields[1])
                local name = fields[2]
                local code = fields[3]
                local freq = tonumber(fields[4])
                local lat = tonumber(fields[5])
                local lon = tonumber(fields[6])
                local elev = tonumber(fields[7])

                if channel and lat and lon then
                    table.insert(rsbnDatabase, {
                        type = M.NAV_RSBN,
                        channel = channel,
                        name = name,
                        id = code or "",
                        freq = freq or 0,
                        lat = lat,
                        lon = lon,
                        alt = elev or 0
                    })
                end
            else
                sasl.logWarning("FPLN Map: Invalid RSBN line " .. lineNum .. ": " .. line)
            end
        end
    end

    file:close()
    rsbnLoaded = true

    sasl.logInfo("FPLN Map: Loaded " .. #rsbnDatabase .. " RSBN beacons from rsbn.dat")
    return #rsbnDatabase
end

-- Share the same station data as the planner's Alpha/Omega overlays.
local stationCatalog
function M.setStationCatalog(catalog)
    stationCatalog = catalog
end

local function loadVLFDatabase()
    if vlfLoaded or not stationCatalog then return #vlfDatabase end
    local function addNetwork(network, navType, system)
        for _, station in ipairs(stationCatalog.getActiveStations(network)) do
            vlfDatabase[#vlfDatabase + 1] = {
                type = navType, system = system, id = station.id, name = station.name,
                lat = station.lat, lon = station.lon, alt = 0,
                freq = station.freq_khz or 0, power = station.power_kw or 0,
            }
        end
    end
    addNetwork(stationCatalog.NETWORK_ALPHA, M.NAV_VLF_ALPHA, "RSDN-20")
    addNetwork(stationCatalog.NETWORK_OMEGA, M.NAV_VLF_OMEGA, "Omega")
    vlfLoaded = true
    return #vlfDatabase
end


--------------------------------------------------------------------------------
-- Disk Cache Persistence (fingerprint + serialize/load)
--------------------------------------------------------------------------------

-- Bump when the on-disk format or the build logic changes (auto-invalidates files).
local SCHEMA_VERSION = 1

-- How many navaids to process per coroutine yield during the async cold build.
local BUILD_YIELD_EVERY = 2000

local function cacheFilePath()
    return sasl.getAircraftPath() .. "/plugins/sasl/data/output/fpln_navaid_cache.dat"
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

local function navDataPath(filename)
    local root = sasl.getXPlanePath()
    local custom = root .. "/Custom Data/" .. filename
    local f = io.open(custom, "rb")
    if f then
        f:close()
        return custom
    end
    return root .. "/Resources/default data/" .. filename
end

-- Read the AIRAC "data cycle NNNN, build NNNNNNNN" marker from line 2 of an
-- X-Plane nav data file (earth_nav.dat / earth_fix.dat / earth_awy.dat).
function M.getNavDataCycle(filename)
    local f = io.open(navDataPath(filename), "r")
    if not f then
        return "missing"
    end
    f:read("*line")              -- line 1 is just "I" / "A"
    local line2 = f:read("*line") or ""
    f:close()
    local cycle, build = line2:match("data cycle%s+(%d+),%s+build%s+(%d+)")
    if cycle then
        return cycle .. "-" .. build
    end
    return "unknown"
end

-- Fingerprint of every source the navaid cache derives from. AIRAC cycle covers
-- earth_nav/fix.dat; custom apt.dat overlays and aircraft rsbn/rsdn files are not
-- covered by AIRAC, so their sizes are folded in.
function M.computeSourceFingerprint()
    local parts = {
        "schema=" .. SCHEMA_VERSION,
        "nav=" .. M.getNavDataCycle("earth_nav.dat"),
        "fix=" .. M.getNavDataCycle("earth_fix.dat"),
    }
    for _, path in ipairs(scenery_paths.getCustomAptDatPaths()) do
        parts[#parts + 1] = "apt:" .. path .. "=" .. fileSize(path)
    end
    local acf = sasl.getAircraftPath()
    parts[#parts + 1] = "rsbn=" .. fileSize(acf .. "/rsbn.dat")
    local networks = acf .. "/plugins/sasl/data/modules/Custom Module/main_panel/rsdn/rsdn_data/networks/"
    parts[#parts + 1] = "alpha=" .. fileSize(networks .. "alpha.lua")
    parts[#parts + 1] = "omega=" .. fileSize(networks .. "omega.lua")
    return table.concat(parts, "|")
end

-- Column layout for each cache section (see gis/cache_io.lua). Numbers are stored
-- as doubles; booleans (hasDME) round-trip as 1/0; type is derived per-section on
-- load except for VLF where it distinguishes Alpha/Omega and is stored.
local function buildNavaidSpec()
    return {
        { name = "vor",     records = globalCache.vor,
          doubleCols = { "lat", "lon", "alt", "freq", "heading", "hasDME" }, stringCols = { "id", "name" } },
        { name = "ndb",     records = globalCache.ndb,
          doubleCols = { "lat", "lon", "alt", "freq", "heading", "hasDME" }, stringCols = { "id", "name" } },
        { name = "fix",     records = globalCache.fix,
          doubleCols = { "lat", "lon", "alt", "freq", "heading", "hasDME" }, stringCols = { "id", "name" } },
        { name = "airport", records = globalCache.airport,
          doubleCols = { "lat", "lon", "alt" }, stringCols = { "id", "name" } },
        { name = "rsbn",    records = rsbnDatabase,
          doubleCols = { "lat", "lon", "alt", "freq", "channel" }, stringCols = { "id", "name" } },
        { name = "vlf",     records = vlfDatabase,
          doubleCols = { "type", "lat", "lon", "freq", "power" }, stringCols = { "id", "name", "system" } },
    }
end

-- Serialize the built cache to disk (binary via FFI, text fallback otherwise).
local function serializeCacheToDisk()
    local ok = cache_io.write(cacheFilePath(), M.computeSourceFingerprint(), buildNavaidSpec())
    if ok then
        sasl.logInfo("FPLN Map: Navaid cache written to disk (" .. globalCache.totalCount .. " navaids)")
    else
        sasl.logWarning("FPLN Map: Could not write navaid cache to " .. cacheFilePath())
    end
    return ok
end

local function resetCache()
    globalCache = {
        vor = {},
        ndb = {},
        fix = {},
        airport = {},
        loaded = false,
        lastUpdate = 0,
        totalCount = 0
    }
    idIndex = {
        [NAV_VOR] = {},
        [NAV_NDB] = {},
        [NAV_FIX] = {},
        [NAV_AIRPORT] = {}
    }
    airportIndexById = {}
    customAirportOverlayCount = 0
    rsbnDatabase = {}
    rsbnLoaded = false
    vlfDatabase = {}
    vlfLoaded = false
end

-- Rebuild the id index entry for a standard navaid the same way the live build does.
local function indexStandardNavaid(navType, entry)
    if entry.id ~= "" and idIndex[navType] then
        local list = idIndex[navType][entry.id]
        if not list then
            list = {}
            idIndex[navType][entry.id] = list
        end
        list[#list + 1] = { lat = entry.lat, lon = entry.lon, navId = entry.navId, name = entry.name }
    end
end

-- Load the cache from the on-disk file if present and the fingerprint matches.
-- Returns true if the cache was successfully populated from disk.
local function loadCacheFromDisk()
    local data = cache_io.read(cacheFilePath(), M.computeSourceFingerprint(), buildNavaidSpec())
    if not data then
        return false
    end

    resetCache()

    -- VOR/NDB/FIX: type derived per-section, hasDME from the 1/0 column
    local function loadStandard(name, navType)
        local sec = data[name]
        if not sec then return end
        local tbl = globalCache[name]
        for _, rec in ipairs(sec.records) do
            rec.type = navType
            rec.navId = false
            rec.hasDME = rec.hasDME == 1
            if rec.lat and rec.lon then
                tbl[#tbl + 1] = rec
                indexStandardNavaid(navType, rec)
            end
        end
    end
    loadStandard("vor", NAV_VOR)
    loadStandard("ndb", NAV_NDB)
    loadStandard("fix", NAV_FIX)

    if data.airport then
        local tbl = globalCache.airport
        for _, rec in ipairs(data.airport.records) do
            rec.type = NAV_AIRPORT
            rec.navId = false
            rec.freq = 0
            rec.heading = 0
            rec.hasDME = false
            if rec.lat and rec.lon then
                tbl[#tbl + 1] = rec
                indexStandardNavaid(NAV_AIRPORT, rec)
                if rec.id ~= "" then
                    airportIndexById[uppercaseId(rec.id)] = #tbl
                end
            end
        end
    end

    if data.rsbn then
        for _, rec in ipairs(data.rsbn.records) do
            rec.type = M.NAV_RSBN
            if rec.lat and rec.lon then
                rsbnDatabase[#rsbnDatabase + 1] = rec
            end
        end
    end

    if data.vlf then
        -- VLF stores its own type (Alpha/Omega) in a numeric column
        for _, rec in ipairs(data.vlf.records) do
            rec.alt = 0
            if rec.lat and rec.lon then
                vlfDatabase[#vlfDatabase + 1] = rec
            end
        end
    end

    rsbnLoaded = true
    vlfLoaded = true
    globalCache.totalCount = #globalCache.vor + #globalCache.ndb + #globalCache.fix +
        #globalCache.airport + #rsbnDatabase + #vlfDatabase
    globalCache.loaded = true
    globalCache.lastUpdate = os.time()
    sasl.logInfo(string.format(
        "FPLN Map: Loaded navaid cache from disk, fingerprint match (%d total navaids)",
        globalCache.totalCount))
    return true
end

--------------------------------------------------------------------------------
-- Global Navaid Cache Building
--------------------------------------------------------------------------------

-- Iterate the entire X-Plane navigation database and load overlay files into the
-- in-memory cache. yieldFn (optional) is called periodically so the work can be
-- spread across frames by a coroutine (pass coroutine.yield); nil runs it inline.
local function iterateAndBuild(yieldFn)
    resetCache()

    local types = {
        { type = NAV_VOR,     tableName = "vor",     displayName = "VOR" },
        { type = NAV_NDB,     tableName = "ndb",     displayName = "NDB" },
        { type = NAV_FIX,     tableName = "fix",     displayName = "FIX" },
        { type = NAV_AIRPORT, tableName = "airport", displayName = "Airport" },
    }

    local processed = 0
    for _, typeInfo in ipairs(types) do
        local navType = typeInfo.type
        local tableName = typeInfo.tableName
        local displayName = typeInfo.displayName

        local navId = sasl.findFirstNavAidOfType(navType)
        local count = 0
        local skipped = 0

        while navId ~= NAV_NOT_FOUND do
            local nType, lat, lon, alt, freq, heading, id, name, hasDME = sasl.getNavAidInfo(navId)

            if nType == navType and lat and lon and lat >= -90 and lat <= 90 and lon >= -180 and lon <= 180 then
                local entry = {
                    navId = navId,
                    type = navType,
                    lat = lat,
                    lon = lon,
                    alt = alt or 0,
                    freq = freq or 0,
                    heading = heading or 0,
                    id = id or "",
                    name = name or "",
                    hasDME = hasDME or false
                }
                table.insert(globalCache[tableName], entry)
                if id and id ~= "" and idIndex[navType] then
                    local list = idIndex[navType][id]
                    if not list then
                        list = {}
                        idIndex[navType][id] = list
                    end
                    table.insert(list, { lat = lat, lon = lon, navId = navId, name = name or "" })
                end
                if navType == NAV_AIRPORT and id and id ~= "" then
                    airportIndexById[uppercaseId(id)] = #globalCache[tableName]
                end
                count = count + 1
            elseif lat and lon and lat >= -90 and lat <= 90 and lon >= -180 and lon <= 180 then
                -- getNextNavAid walks the global navdata list, not only the type returned by findFirstNavAidOfType.
                -- Keep each cache table authoritative for its own displayed map category.
            else
                skipped = skipped + 1
            end

            processed = processed + 1
            if yieldFn and processed % BUILD_YIELD_EVERY == 0 then
                yieldFn()
            end

            navId = sasl.getNextNavAid(navId)
        end

        if skipped > 0 then
            sasl.logWarning(string.format("FPLN Map: Skipped %d invalid %s entries", skipped, displayName))
        end
        sasl.logInfo(string.format("FPLN Map: Loaded %d %s navaids", count, displayName))
        globalCache.totalCount = globalCache.totalCount + count
    end

    if yieldFn then yieldFn() end
    local customAirportAdded = loadCustomAirportDatabase()
    globalCache.totalCount = globalCache.totalCount + customAirportAdded

    if yieldFn then yieldFn() end
    globalCache.totalCount = globalCache.totalCount + loadRSBNDatabase()

    if yieldFn then yieldFn() end
    globalCache.totalCount = globalCache.totalCount + loadVLFDatabase()

    globalCache.loaded = true
    globalCache.lastUpdate = os.time()
end

-- In-progress build worker (module-local; nil is safe for a local upvalue).
local buildCoroutine = nil

-- Coroutine body: prefer the on-disk cache, else do the full (yielding) build and
-- persist the result.
local function runBuildWorker()
    if loadCacheFromDisk() then
        return
    end

    local startTime = os.clock()
    sasl.logInfo("FPLN Map: Building global navaid cache (this may take 5-15 seconds)...")
    iterateAndBuild(coroutine.yield)
    serializeCacheToDisk()
    local elapsed = os.clock() - startTime
    sasl.logInfo(string.format("FPLN Map: Global navaid cache built in %.2f seconds (%d total navaids)",
        elapsed, globalCache.totalCount))
end

local function ensureBuildStarted()
    if globalCache.loaded then
        return
    end
    if not buildCoroutine then
        buildCoroutine = coroutine.create(runBuildWorker)
    end
end

-- True while a cold build is in progress (used by the FPLN map loading indicator).
function M.isBuilding()
    return buildCoroutine ~= nil and not globalCache.loaded
end

-- Drive the build for up to budgetSec seconds this frame. Returns true once the
-- cache is fully loaded. Safe to call every frame from a flight loop.
function M.pumpBuild(budgetSec)
    if globalCache.loaded then
        return true
    end
    ensureBuildStarted()

    local deadline = os.clock() + (budgetSec or 0.008)
    repeat
        local ok, err = coroutine.resume(buildCoroutine)
        if not ok then
            sasl.logWarning("FPLN Map: Navaid cache build failed: " .. tostring(err))
            buildCoroutine = nil
            return false
        end
        if coroutine.status(buildCoroutine) == "dead" then
            buildCoroutine = nil
            return globalCache.loaded
        end
    until os.clock() >= deadline

    return false
end

-- Build global navaid cache. Prefers the on-disk cache; otherwise iterates the
-- entire X-Plane navigation database (drains any in-progress async build).
-- Returns: total number of navaids loaded.
function M.buildGlobalCache()
    if globalCache.loaded then
        return globalCache.totalCount
    end

    ensureBuildStarted()
    while buildCoroutine do
        local ok, err = coroutine.resume(buildCoroutine)
        if not ok then
            sasl.logWarning("FPLN Map: Navaid cache build failed: " .. tostring(err))
            buildCoroutine = nil
            break
        end
        if coroutine.status(buildCoroutine) == "dead" then
            buildCoroutine = nil
        end
    end

    return globalCache.totalCount
end

-- Check if global cache is loaded
function M.isCacheLoaded()
    return globalCache.loaded
end

-- Get cache statistics
function M.getCacheStats()
    return {
        loaded = globalCache.loaded,
        totalCount = globalCache.totalCount,
        vorCount = #globalCache.vor,
        ndbCount = #globalCache.ndb,
        fixCount = #globalCache.fix,
        airportCount = #globalCache.airport,
        customAirportOverlayCount = customAirportOverlayCount,
        rsbnCount = #rsbnDatabase,
        vlfCount = #vlfDatabase,
        lastUpdate = globalCache.lastUpdate
    }
end

-- Fast lookup by navaid ID (used by airway database)
--- @param navType number
--- @param id string
function M.getCoordById(navType, id)
    if not globalCache.loaded then
        return nil, nil
    end
    if not navType or not id then
        return nil, nil
    end
    local entry = idIndex[navType] and idIndex[navType][id]
    if not entry and navType == NAV_AIRPORT then
        entry = idIndex[navType] and idIndex[navType][uppercaseId(id)]
    end
    if not entry then
        return nil, nil
    end
    -- Backward-compatible: return the first match
    if entry.lat and entry.lon then
        return entry.lat, entry.lon
    end
    return entry[1] and entry[1].lat or nil, entry[1] and entry[1].lon or nil
end

-- Get all coords for a navaid ID (for duplicate resolution)
--- @param navType number
--- @param id string
function M.getCoordsById(navType, id)
    if not globalCache.loaded then
        return nil
    end
    if not navType or not id then
        return nil
    end
    local entry = idIndex[navType] and idIndex[navType][id]
    if not entry and navType == NAV_AIRPORT then
        entry = idIndex[navType] and idIndex[navType][uppercaseId(id)]
    end
    if not entry then
        return nil
    end
    if entry.lat and entry.lon then
        return { entry }
    end
    return entry
end

local function appendNativeIndexRecord(records, nav, navType)
    if not nav or not nav.lat or not nav.lon then
        return
    end
    if navType and nav.type and nav.type ~= navType then
        return
    end

    records[#records + 1] = {
        type = navType or nav.type or 0,
        lat = nav.lat,
        lon = nav.lon,
        alt = nav.alt or 0,
        freq = nav.freq or 0,
        heading = nav.heading or 0,
        id = nav.id or "",
        name = nav.name or "",
        hasDME = nav.hasDME == true,
    }
end

function M.getNativeIndexRecords()
    if not globalCache.loaded then
        return {}
    end

    local records = {}
    for _, nav in ipairs(globalCache.vor) do
        appendNativeIndexRecord(records, nav, NAV_VOR)
    end
    for _, nav in ipairs(globalCache.ndb) do
        appendNativeIndexRecord(records, nav, NAV_NDB)
    end
    for _, nav in ipairs(globalCache.fix) do
        appendNativeIndexRecord(records, nav, NAV_FIX)
    end
    for _, nav in ipairs(globalCache.airport) do
        appendNativeIndexRecord(records, nav, NAV_AIRPORT)
    end
    for _, nav in ipairs(rsbnDatabase) do
        appendNativeIndexRecord(records, nav, M.NAV_RSBN)
    end
    for _, nav in ipairs(vlfDatabase) do
        appendNativeIndexRecord(records, nav, nav.type)
    end

    return records
end

--------------------------------------------------------------------------------
-- Fast Spatial Query Functions
--------------------------------------------------------------------------------

-- Query navaids within a geographic bounding box
-- This is the primary function used by the FPLN Editor Map
--
--- @param minLat number
--- @param maxLat number
--- @param minLon number
--- @param maxLon number
--- @param types table
function M.queryBoundingBox(minLat, maxLat, minLon, maxLon, types)
    if not globalCache.loaded then
        sasl.logWarning("FPLN Map: Global navaid cache not loaded, call buildGlobalCache() first")
        return {}
    end

    -- Validate inputs
    if not minLat or not maxLat or not minLon or not maxLon then
        sasl.logWarning("FPLN Map: Invalid bounding box parameters")
        return {}
    end

    local results = {}
    local typeSet = {}

    -- Convert types array to set for O(1) lookup
    if types then
        for _, navType in ipairs(types) do
            typeSet[navType] = true
        end
    else
        -- If no types specified, include all
        typeSet[NAV_VOR] = true
        typeSet[NAV_NDB] = true
        typeSet[NAV_FIX] = true
        typeSet[NAV_AIRPORT] = true
        typeSet[M.NAV_RSBN] = true
        typeSet[M.NAV_VLF_ALPHA] = true
        typeSet[M.NAV_VLF_OMEGA] = true
    end

    -- Query standard X-Plane navaids
    local tableMappings = {
        [NAV_VOR] = "vor",
        [NAV_NDB] = "ndb",
        [NAV_FIX] = "fix",
        [NAV_AIRPORT] = "airport"
    }

    for navType, tableName in pairs(tableMappings) do
        if typeSet[navType] then
            for _, nav in ipairs(globalCache[tableName]) do
                if nav.type == navType and
                    nav.lat >= minLat and nav.lat <= maxLat and
                    nav.lon >= minLon and nav.lon <= maxLon then
                    table.insert(results, nav)
                end
            end
        end
    end

    -- Query RSBN beacons if requested
    if typeSet[M.NAV_RSBN] then
        for _, nav in ipairs(rsbnDatabase) do
            if nav.lat >= minLat and nav.lat <= maxLat and
                nav.lon >= minLon and nav.lon <= maxLon then
                table.insert(results, nav)
            end
        end
    end

    -- Query VLF stations if requested
    if typeSet[M.NAV_VLF_ALPHA] or typeSet[M.NAV_VLF_OMEGA] then
        for _, nav in ipairs(vlfDatabase) do
            -- Check if this specific VLF type is requested
            if typeSet[nav.type] then
                if nav.lat >= minLat and nav.lat <= maxLat and
                    nav.lon >= minLon and nav.lon <= maxLon then
                    table.insert(results, nav)
                end
            end
        end
    end

    return results
end

-- Haversine distance calculation (great circle distance)
-- Returns distance in kilometers
local function haversineDistance(lat1, lon1, lat2, lon2)
    local R = 6371 -- Earth radius in km
    local dLat = math.rad(lat2 - lat1)
    local dLon = math.rad(lon2 - lon1)
    local a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(math.rad(lat1)) * math.cos(math.rad(lat2)) *
        math.sin(dLon / 2) * math.sin(dLon / 2)
    local c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
    return R * c
end

-- Query navaids within a circular radius from a center point
-- Uses Haversine distance calculation for accurate geographic distance
--
--- @param centerLat number
--- @param centerLon number
--- @param radiusKm number
--- @param types table
function M.queryRadius(centerLat, centerLon, radiusKm, types)
    if not globalCache.loaded then
        sasl.logWarning("FPLN Map: Global navaid cache not loaded")
        return {}
    end

    -- First, do bounding box query to reduce candidate set
    local degPerKm = 1 / 111.32
    local latRange = radiusKm * degPerKm
    local cosLat = math.max(math.cos(math.rad(centerLat)), 0.01)
    local lonRange = radiusKm * degPerKm / cosLat

    local candidates = M.queryBoundingBox(
        centerLat - latRange,
        centerLat + latRange,
        centerLon - lonRange,
        centerLon + lonRange,
        types
    )

    -- Filter candidates by actual distance using Haversine
    local results = {}
    local radiusKmSq = radiusKm * radiusKm

    for _, nav in ipairs(candidates) do
        local distKm = haversineDistance(centerLat, centerLon, nav.lat, nav.lon)

        if distKm <= radiusKm then
            nav.distKm = distKm
            table.insert(results, nav)
        end
    end

    -- Sort by distance (closest first)
    table.sort(results, function(a, b) return a.distKm < b.distKm end)

    return results
end

function M.getAirportById(id)
    if not globalCache.loaded or not id then
        return nil
    end

    local index = airportIndexById[uppercaseId(id)]
    if not index then
        return nil
    end

    return globalCache.airport[index]
end

-- Query RSBN beacons only (convenience function)
--- @param minLat number
--- @param maxLat number
--- @param minLon number
--- @param maxLon number
function M.queryRSBN(minLat, maxLat, minLon, maxLon)
    return M.queryBoundingBox(minLat, maxLat, minLon, maxLon, { M.NAV_RSBN })
end

-- Get all RSBN beacons (no filtering)
function M.getAllRSBN()
    if not rsbnLoaded then
        loadRSBNDatabase()
    end
    return rsbnDatabase
end

-- Query VLF stations only (convenience function)
--- @param minLat number
--- @param maxLat number
--- @param minLon number
--- @param maxLon number
function M.queryVLF(minLat, maxLat, minLon, maxLon)
    return M.queryBoundingBox(minLat, maxLat, minLon, maxLon, { M.NAV_VLF_ALPHA, M.NAV_VLF_OMEGA })
end

-- Get all VLF stations (no filtering)
function M.getAllVLF()
    if not vlfLoaded then
        loadVLFDatabase()
    end
    return vlfDatabase
end

-- Clear the global cache (for testing or reload scenarios)
function M.clearCache()
    globalCache = {
        vor = {},
        ndb = {},
        fix = {},
        airport = {},
        loaded = false,
        lastUpdate = 0,
        totalCount = 0
    }
    idIndex = {
        [NAV_VOR] = {},
        [NAV_NDB] = {},
        [NAV_FIX] = {},
        [NAV_AIRPORT] = {}
    }
    airportIndexById = {}
    rsbnDatabase = {}
    rsbnLoaded = false
    vlfDatabase = {}
    vlfLoaded = false
    customAirportOverlayCount = 0
    buildCoroutine = nil
    sasl.logInfo("FPLN Map: Global navaid cache cleared")
end

-- Rebuild the cache (force a fresh build, ignoring/overwriting the disk cache).
function M.rebuildCache()
    os.remove(cacheFilePath())
    M.clearCache()
    return M.buildGlobalCache()
end

return M
