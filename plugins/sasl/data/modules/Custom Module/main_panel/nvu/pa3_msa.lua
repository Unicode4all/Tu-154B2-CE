--[[
    Minimum safe altitude in the terminal area (MSAAT / MSHAT, НМБВ) for PA-3 airport charts.

    Russian approach charts publish one value for the whole terminal area within a radius
    (usually 46 km) of the ARP, not ICAO sectors. X-Plane's CIFP has no MSA records and we have
    no terrain data offline, so values are copied by hand from the AIP approach charts
    (https://auth.caica.ru/ANI_Official/Aip/html/rus.htm, AD 2 <ICAO>).

    Airports not listed have no published value available.
]]

local M = {}

-- altFt: MSAAT, feet AMSL; hgtM: MSHAT, metres above the aerodrome; radiusKm from ARP
M.TABLE = {
    UWUU = { altFt = 3000, hgtM = 800, radiusKm = 46 }, -- AD 2.1 UWUU-97/99, AIRAC 09/26
}

-- Returns a published { altFt, hgtM, radiusKm }, or nil.
function M.lookup(icao)
    local known = M.TABLE[string.upper(icao or "")]
    if known then
        return { altFt = known.altFt, hgtM = known.hgtM, radiusKm = known.radiusKm or 46, estimated = false }
    end
    return nil
end

return M
