-- editor_fpln_leg.lua: Normal flight plan waypoint row
-- Uses property-based data binding for gui framework compatibility
-- Accesses globals: fpln_use_dms, decimalToDMS, dmsTODecimal, truncateCoord, formatAltitude, parseAltitude

defineProperty("legData", nil)
defineProperty("legIndex", nil)
defineProperty("legLast", false)

-- Column geometry comes from FPLN_TABLE_COLUMNS (editor_tab_fpln.lua), shared with the header.
local fieldHeight = 20

local y = 0 -- cells fill the row (FPLN_LEG_HEIGHT == fieldHeight)
local x_index, indexWidth = fplnTableColumn("index")
local x_name, nameWidth = fplnTableColumn("name")
local x_lat, latWidth = fplnTableColumn("lat")
local x_lon, lonWidth = fplnTableColumn("lon")
local x_type, typeWidth = fplnTableColumn("type")
local x_delete, deleteWidth = fplnTableColumn("delete")
local DELETE_BUTTON_W = 18

-- Create properties for this row's editable fields
legProps = {
    name = createProperty(""),
    lat = createProperty(""),
    lon = createProperty(""),
    typeLabel = createProperty(""),
    indexLabel = createProperty(""),
}

-- Track the last leg reference to detect changes
local lastLegRef = nil
local leg_ref = nil

-- Format latitude for display
local function formatLat()
    if leg_ref == nil or leg_ref.lat == nil then return "" end
    if get(fplnProps.useDms) then
        return decimalToDMS(leg_ref.lat, true)
    else
        return truncateCoord(leg_ref.lat, 4)
    end
end

-- Format longitude for display
local function formatLon()
    if leg_ref == nil or leg_ref.lon == nil then return "" end
    if get(fplnProps.useDms) then
        return decimalToDMS(leg_ref.lon, false)
    else
        return truncateCoord(leg_ref.lon, 4)
    end
end

-- Parse latitude input (handles both DMS and decimal)
local function parseLat(v)
    if leg_ref == nil then return end
    if get(fplnProps.useDms) then
        local decimal = dmsTODecimal(v)
        if decimal then
            leg_ref.lat = truncateCoord(decimal, 4)
        end
    else
        local num = tonumber(v)
        if num then
            leg_ref.lat = truncateCoord(num, 4)
        end
    end
end

-- Parse longitude input (handles both DMS and decimal)
local function parseLon(v)
    if leg_ref == nil then return end
    if get(fplnProps.useDms) then
        local decimal = dmsTODecimal(v)
        if decimal then
            leg_ref.lon = truncateCoord(decimal, 4)
        end
    else
        local num = tonumber(v)
        if num then
            leg_ref.lon = truncateCoord(num, 4)
        end
    end
end

-- Get current template for latitude
local function getLatTemplate()
    if get(fplnProps.useDms) then
        return "DD°DD'DD.D\"A" -- DD degrees, DD minutes, DD.D seconds, A direction (N/S)
    end
    return nil
end

-- Get current template for longitude
local function getLonTemplate()
    if get(fplnProps.useDms) then
        return "DDD°DD'DD.D\"A" -- DDD degrees, DD minutes, DD.D seconds, A direction (E/W)
    end
    return nil
end

local function formatWaypointType()
    if leg_ref == nil then return "" end

    -- X-Plane v11 .fms enroute waypoint type column.
    local fmsTypes = {
        [1] = "APT",
        [2] = "NDB",
        [3] = "VOR",
        [11] = "FIX",
        [28] = "L/L",
    }
    local wpType = tonumber(leg_ref.wpType)
    if wpType ~= nil then
        return fmsTypes[wpType] or tostring(wpType)
    end

    if leg_ref.name and string.match(leg_ref.name, "^%u%u%u%u$") then
        return "APT"
    end
    return "WPT"
end

-- Format altitude for display
local function formatAlt()
    if leg_ref == nil then return "" end
    if leg_ref.altitude and leg_ref.altitude > 0 then
        return formatAltitude(leg_ref.altitude, true)
    elseif leg_ref.calcAltitude and leg_ref.calcAltitude > 0 then
        return formatAltitude(leg_ref.calcAltitude, true)
    end
    return ""
end

-- Parse altitude input
local function parseAlt(v)
    if leg_ref == nil then return end
    local alt = parseAltitude(v)
    leg_ref.altitude = alt
end

-- Get altitude field color based on constraint status
local function getAltColor()
    if leg_ref == nil then return { 0.3, 0.4, 0.3, 1 } end
    if leg_ref.altitude and leg_ref.altitude > 0 then
        return { 0.2, 0.35, 0.5, 1 }
    end
    if leg_ref.calcAltitude then
        return { 0.15, 0.25, 0.15, 1 }
    end
    return { 0.3, 0.4, 0.3, 1 }
end

local function currentAccentColor()
    local theme = type(getTheme) == "function" and getTheme() or nil
    return (theme and theme.colors and theme.colors.value)
        or ((W8 and W8.ACCENT) or { 0.153, 0.565, 0.820, 1 })
end

local function waypointFieldColor()
    if type(blendColors) == "function" then
        return blendColors({ 0.10, 0.18, 0.24, 1 }, currentAccentColor(), 0.24)
    end
    local accent = currentAccentColor()
    return {
        0.10 + (accent[1] - 0.10) * 0.24,
        0.18 + (accent[2] - 0.18) * 0.24,
        0.24 + (accent[3] - 0.24) * 0.24,
        1,
    }
end


local function pasteLegToKvitok()
    if not leg_ref then return false end
    local unit = 1
    local context = _G.RSDN_UNITS and _G.RSDN_UNITS[unit]
    local kvitok = context and context.kvitok
    if not kvitok or type(kvitok.pastePpmCoordinates) ~= "function" then return false end
    return kvitok:pastePpmCoordinates(leg_ref.lat, leg_ref.lon)
end

function update()
    leg_ref = get(legData)
    local leg_last = get(legLast)
    if leg_ref == nil then
        set(visible, 0)
        lastLegRef = nil
    else
        set(visible, 1)
        -- Sync properties from data when leg changes
        set(legProps.name, leg_ref.name or "")
        set(legProps.lat, formatLat())
        set(legProps.lon, formatLon())
        set(legProps.typeLabel, formatWaypointType())
        local idx = get(legIndex)
        set(legProps.indexLabel, idx and tostring(idx) or "")
        lastLegRef = leg_ref
    end
end

-- Callbacks to apply property changes back to the data
local function applyName()
    if leg_ref then
        leg_ref.name = get(legProps.name)
    end
end

local function applyLat()
    parseLat(get(legProps.lat))
end

local function applyLon()
    parseLon(get(legProps.lon))
end

function draw()
    if leg_ref == nil then return end
    drawAll(components)
end

function onMouseDown(component, x, y, button)
    if button ~= MB_LEFT or leg_ref == nil then return false end
    -- Text fields consume their own clicks and invoke the same callback below.
    -- This parent handler covers the index/type/background portions of the row.
    if x < x_delete then pasteLegToKvitok() end
    return false
end

-- Table cells (design system 11): inline values, no per-cell box. Display-only cells are
-- read-only inline fields too, so every cell in the row shares one baseline.
local function displayCell(x, w, data_prop, color_key)
    return gui_textfield {
        position = { x, y, w, fieldHeight },
        data = data_prop,
        inline = true,
        readOnly = true,
        align = TEXT_ALIGN_CENTER,
        textColor = function() return getColor(color_key) end,
    }
end

components = {
    displayCell(x_index, indexWidth, legProps.indexLabel, "textPalette.muted"),
    gui_textfield {
        position = { x_name, y, nameWidth, fieldHeight },
        data = legProps.name,
        onSetData = applyName,
        inputType = "string",
        max_length = 8,
        inline = true,
        onMouseClick = pasteLegToKvitok,
    },
    gui_textfield {
        position = { x_lat, y, latWidth, fieldHeight },
        data = legProps.lat,
        onSetData = applyLat,
        inputType = "string",
        max_length = 16,
        inline = true,
        template = getLatTemplate,
        placeholder_char = "-",
        onMouseClick = pasteLegToKvitok,
    },
    gui_textfield {
        position = { x_lon, y, lonWidth, fieldHeight },
        data = legProps.lon,
        onSetData = applyLon,
        inputType = "string",
        max_length = 17,
        inline = true,
        template = getLonTemplate,
        placeholder_char = "-",
        onMouseClick = pasteLegToKvitok,
    },
    displayCell(x_type, typeWidth, legProps.typeLabel, "textPalette.secondary"),
    -- Row action (design 11.1): flat red ×, fill only on hover/press.
    gui_button {
        position = { x_delete + (deleteWidth - DELETE_BUTTON_W) / 2, y, DELETE_BUTTON_W, fieldHeight },
        text = function() return "×" end,
        fontSize = 18,
        autoFit = false,
        flat = true,
        textColor = function() return getColor("state.critical") end,
        onMouseClick = function()
            local idx = get(legIndex)
            if idx then
                deleteWaypointAtIndex(idx)
            end
        end,
    },
}
