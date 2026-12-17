--[[
    Airport metadata from X-Plane's earth_aptmeta.dat: elevation, transition altitude and
    transition level. Pure Lua (io only), so it runs in tests and the standalone renderer.

    Line format (data cycle 2406+):
        UWUU UW  54.557777778   55.873888889   450 C 12300 I  5000 FL070
        icao region lat lon elevFt ... TA TL      (TA/TL are -1 when not published)

    "Custom Data" (navdata updates) wins over the default data, as for CIFP.
]]

local M = {}

local cache = {}

local function candidatePaths(xplanePath)
    local root = (xplanePath or ""):gsub("[/\\]+$", "")
    return {
        root .. "/Custom Data/earth_aptmeta.dat",
        root .. "/Resources/default data/earth_aptmeta.dat",
    }
end

-- Parses one data line; nil if it is not an airport row
function M.parseLine(line)
    local fields = {}
    for field in line:gmatch("%S+") do
        fields[#fields + 1] = field
    end
    if #fields < 10 or not fields[1]:match("^%w%w%w%w?%w?%w?%w?$") or not tonumber(fields[3]) then
        return nil
    end
    local ta = tonumber(fields[9])
    local tl = fields[10]
    local tlNumber = tonumber(tl)
    if tlNumber then
        -- Numeric TL is in feet; charts show it as a flight level
        tl = tlNumber > 0 and string.format("FL%03d", math.floor(tlNumber / 100 + 0.5)) or nil
    end
    return {
        icao = fields[1],
        lat = tonumber(fields[3]),
        lon = tonumber(fields[4]),
        elevationFt = tonumber(fields[5]),
        transitionAltitudeFt = ta and ta > 0 and ta or nil,
        transitionLevel = tl,
    }
end

-- Returns the metadata record for icao, or nil. Scans the file once per airport and caches.
function M.lookup(icao, xplanePath)
    icao = string.upper(icao or "")
    if icao == "" then
        return nil
    end
    if cache[icao] ~= nil then
        return cache[icao] or nil
    end

    local prefix = icao .. " "
    for _, path in ipairs(candidatePaths(xplanePath)) do
        local file = io.open(path, "r")
        if file then
            for line in file:lines() do
                if line:sub(1, #prefix) == prefix then
                    local record = M.parseLine(line)
                    if record then
                        file:close()
                        cache[icao] = record
                        return record
                    end
                end
            end
            file:close()
        end
    end
    cache[icao] = false
    return nil
end

function M.clearCache()
    cache = {}
end

return M
