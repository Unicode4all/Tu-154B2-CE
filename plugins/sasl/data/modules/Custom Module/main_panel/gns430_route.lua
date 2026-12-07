local route = createGlobalPropertys("tu154b2/custom/SC/GNS430_route", "-")
local approachPhase = globalPropertyi("tu154b2/custom/radio/appr_phase")
local PRIMARY, APPROACH = 0, 2
local CAPACITY = 65536

local ok, api = pcall(function()

    local ffi = require("ffi")

    ffi.cdef[[
        unsigned int XPLMSaveFMSFlightPlan(int, char *, unsigned int);
        void XPLMLoadFMSFlightPlan(int, const char *, unsigned int);
        int XPLMCountFMSFlightPlanEntries(int);
        int XPLMGetDestinationFMSFlightPlanEntry(int);
        void XPLMSetDestinationFMSFlightPlanEntry(int, int);
        void XPLMClearFMSFlightPlanEntry(int, int);
    ]]

    local library = "XPLM_64"
    if ffi.os ~= "Windows" then
        local file = ffi.os == "OSX" and "XPLM.framework/XPLM" or "XPLM_64.so"
        library = sasl.getXPlanePath() .. "/Resources/plugins/" .. file
    end

    local sdk = ffi.load(library)

    return {
        sdk = sdk, buffer = ffi.new("char[?]", CAPACITY), string = ffi.string,
        save = sdk.XPLMSaveFMSFlightPlan, load = sdk.XPLMLoadFMSFlightPlan,
        count = sdk.XPLMCountFMSFlightPlanEntries, clear = sdk.XPLMClearFMSFlightPlanEntry,
        current = sdk.XPLMGetDestinationFMSFlightPlanEntry, select = sdk.XPLMSetDestinationFMSFlightPlanEntry
    }

end)
if not ok then sasl.logWarning("GNS flight plan sync unavailable: " .. tostring(api)) end

local warned = false
local function snapshot()
    if api.count(PRIMARY) == 0 and api.count(APPROACH) == 0 then return "0 -1 0\n" end
    local list = PRIMARY
    if get(approachPhase) > 0 and api.count(APPROACH) > 0 then list = APPROACH end
    local length = api.save(0, api.buffer, CAPACITY) - 1 -- SDK count includes the NUL
    local header = string.format("%d %d %d\n", list, api.current(list), length)
    if length <= 0 or #header + length >= CAPACITY then
        if not warned then
            sasl.logWarning("Cannot publish complete GNS flight plan")
        end

        warned = true
        return "-"
    end

    warned = false

    return header .. api.string(api.buffer, length)
end

local appliedPlan, appliedList

local function receive(data)
    local list, leg, length, start = data:match("^(%d+) (%-?%d+) (%d+)\n()")
    list, leg, length = tonumber(list), tonumber(leg), tonumber(length)

    if (list ~= PRIMARY and list ~= APPROACH) or not length or length >= CAPACITY or start + length - 1 > #data then
        return end

    local plan = data:sub(start, start + length - 1)

    if length == 0 then
        if leg ~= -1 then return end
        for i, flightPlan in ipairs({APPROACH, PRIMARY}) do
            for i = api.count(flightPlan) - 1, 0, -1 do api.clear(flightPlan, i) end
        end

        appliedPlan = ""
        appliedList = nil

        return
    end

    if not plan:match("^[IA][\r\n]+%d+ [Vv]ersion") or plan:find("%z") then return end

    if plan ~= appliedPlan or (api.count(PRIMARY) == 0 and api.count(APPROACH) == 0) then
        api.load(0, plan, length)
        appliedPlan, appliedList = plan, nil
    end

    if leg >= 0 and leg < api.count(list) and (list ~= appliedList or api.current(list) ~= leg) then
        api.select(list, leg)
        appliedList = list
    end
end

local previousRole, elapsed = 0, 0
function updateGnsRoute()
    if not ok then return end
    local role = get(ismaster)
    if get(show_gns) == 0 then role = 0 end
    if role ~= previousRole then
        if role == 0 then set(route, "-") end
        previousRole, elapsed, appliedPlan, appliedList = role, 1, nil, nil
    end
    if role == 0 then return end
    elapsed = elapsed + get(frame_time)
    if elapsed < 1 then return end
    elapsed = 0
    if role == 2 then
        local data = snapshot()
        if data ~= get(route) then set(route, data) end
    elseif role == 1 and get(gps1_power) ~= 0 then
        receive(get(route))
    end
end
