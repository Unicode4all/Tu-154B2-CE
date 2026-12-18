-- gis/fra_airspace.lua
-- Free Route Airspace (FRA) areas from X-Plane's airspaces/airspace.txt (OpenAir subset).
--
-- X-Plane ships no FRA flag on fixes or airways (ARINC 424 5.42 has no FRA code); the
-- only FRA data is the class-C polygons named "FREE RT ASPC <name>" (Navigraph naming,
-- "DFS FREE RT ASPC ..." for the German ones). Only those blocks are parsed: the file is
-- ~18 MB, so it is read whole and searched for the name marker instead of iterated by line.
--
-- Supported OpenAir records inside an FRA block: AC, AN, AL, AH, DP. Arc/circle records
-- (V, DA, DB, DC) do not occur in FRA blocks of the current data; a block containing one
-- is still loaded from its DP points, and counted in stats.blocks_with_arcs.
--
-- Area record: { name, label, lower = {ft=, ref=, text=}, upper = {...},
--                points = { {lat, lon}, ... }, min_lat, max_lat, min_lon, max_lon }

local M = {}

local cache = {
    loaded = false,
    areas = {},
    source = false,
    stats = { areas = 0, blocks_with_arcs = 0, bad_points = 0 },
}

local NAME_MARKERS = { "\nAN FREE RT ASPC ", "\nAN DFS FREE RT ASPC " }

local function airspacePath(root)
    local custom = root .. "/Custom Data/airspaces/airspace.txt"
    local f = io.open(custom, "rb")
    if f then
        f:close()
        return custom
    end
    return root .. "/Resources/default data/airspaces/airspace.txt"
end

-- "DD:MM:SS N" / "DDD:MM:SS E" -> signed decimal degrees.
local function parseDms(dms, hemi)
    local d, m, s = dms:match("^(%d+):(%d+):([%d%.]+)$")
    if not d then return nil end
    local v = tonumber(d) + tonumber(m) / 60 + tonumber(s) / 3600
    if hemi == "S" or hemi == "W" then v = -v end
    return v
end

-- "9500 MSL", "FL195", "GND", "UNL" -> { ft = number|false, ref = "MSL"|"FL"|"GND"|"UNL"|"AGL", text }
local function parseLimit(text)
    text = (text or ""):gsub("%s+$", "")
    local lim = { ft = false, ref = "", text = text }
    local up = text:upper()
    if up == "GND" or up == "SFC" then
        lim.ft, lim.ref = 0, "GND"
    elseif up == "UNL" or up == "UNLIM" then
        lim.ref = "UNL"
    else
        local fl = up:match("^FL%s*(%d+)$")
        if fl then
            lim.ft, lim.ref = tonumber(fl) * 100, "FL"
        else
            local ft, ref = up:match("^(%d+)%s*F?T?%s*(%a*)$")
            if ft then
                lim.ft, lim.ref = tonumber(ft), (ref ~= "" and ref or "MSL")
            end
        end
    end
    return lim
end
M.parseLimit = parseLimit

-- Parse one block starting at the "AN" line at `pos` (index of the line start).
local function parseBlock(data, pos, stats)
    local stop = data:find("\nAC ", pos + 1, true) or (#data + 1)
    local block = data:sub(pos, stop - 1)
    local area = { points = {} }
    local has_arc = false
    for line in block:gmatch("[^\r\n]+") do
        local tag, rest = line:match("^(%a%a?)%s+(.*)$")
        if tag == "AN" then
            area.name = rest:gsub("%s+$", "")
        elseif tag == "AL" then
            area.lower = parseLimit(rest)
        elseif tag == "AH" then
            area.upper = parseLimit(rest)
        elseif tag == "DP" then
            local d1, h1, d2, h2 = rest:match("^%s*([%d:%.]+)%s*([NS])%s+([%d:%.]+)%s*([EW])")
            local lat = d1 and parseDms(d1, h1)
            local lon = d2 and parseDms(d2, h2)
            if lat and lon then
                area.points[#area.points + 1] = { lat, lon }
            else
                stats.bad_points = stats.bad_points + 1
            end
        elseif tag == "V" or tag == "DA" or tag == "DB" or tag == "DC" then
            has_arc = true
        end
    end
    if has_arc then stats.blocks_with_arcs = stats.blocks_with_arcs + 1 end
    if not area.name or #area.points < 3 then return nil end

    area.label = "FRA " .. (area.name:gsub("^DFS FREE RT ASPC ", "DFS "):gsub("^FREE RT ASPC ", ""))
    area.lower = area.lower or parseLimit("")
    area.upper = area.upper or parseLimit("")
    local min_lat, max_lat, min_lon, max_lon = 90, -90, 180, -180
    for _, p in ipairs(area.points) do
        if p[1] < min_lat then min_lat = p[1] end
        if p[1] > max_lat then max_lat = p[1] end
        if p[2] < min_lon then min_lon = p[2] end
        if p[2] > max_lon then max_lon = p[2] end
    end
    area.min_lat, area.max_lat, area.min_lon, area.max_lon = min_lat, max_lat, min_lon, max_lon
    return area
end

-- Parse FRA areas from a file path. Returns areas, stats (or nil, err).
function M.parseFile(path)
    local f = io.open(path, "rb")
    if not f then return nil, "cannot open " .. path end
    local data = "\n" .. f:read("*a")
    f:close()

    local areas = {}
    local stats = { areas = 0, blocks_with_arcs = 0, bad_points = 0 }
    for _, marker in ipairs(NAME_MARKERS) do
        local init = 1
        while true do
            local s = data:find(marker, init, true)
            if not s then break end
            local area = parseBlock(data, s + 1, stats)
            if area then areas[#areas + 1] = area end
            init = s + #marker
        end
    end
    stats.areas = #areas
    return areas, stats
end

-- Load once from the X-Plane install (Custom Data overrides default data).
function M.load()
    if cache.loaded then return true end
    local path = airspacePath(sasl.getXPlanePath())
    local areas, stats = M.parseFile(path)
    cache.loaded = true
    if not areas then
        sasl.logWarning("FRA airspace: " .. tostring(stats))
        return false
    end
    cache.areas = areas
    cache.stats = stats
    cache.source = path
    sasl.logInfo(string.format("FRA airspace: %d areas from %s (%d with arcs ignored, %d bad points)",
        stats.areas, path, stats.blocks_with_arcs, stats.bad_points))
    return true
end

function M.isLoaded() return cache.loaded end
function M.getAreas() return cache.areas end
function M.getStats() return cache.stats end

-- Areas whose bounding box intersects the viewport.
function M.queryViewport(min_lat, max_lat, min_lon, max_lon)
    local out = {}
    for _, a in ipairs(cache.areas) do
        if a.max_lat >= min_lat and a.min_lat <= max_lat and
            a.max_lon >= min_lon and a.min_lon <= max_lon then
            out[#out + 1] = a
        end
    end
    return out
end

return M
