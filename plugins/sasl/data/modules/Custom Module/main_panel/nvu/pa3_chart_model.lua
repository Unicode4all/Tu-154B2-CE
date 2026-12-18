--[[
    PA-3 airport chart model: what goes on the arrival / departure chart and where.

    Pure Lua (no SASL), so it runs under plain LuaJIT tests; moving_map.lua feeds it the
    airport, the CIFP legs and the navaids, and pa3_chart_draw.lua draws what it returns.
    Design: PA3_AIRPORT_CHART_DESIGN.md. Page format after the Russian AIP instrument approach
    charts (AD 2.1 xxxx-9x), symbols after AIP GEN 2.3.

    Frame: 1:500 000 (the PA-3 Аэродр. scale). The NVU counts aerodrome coordinates from the
    runway centre along the landing course (РЛЭ 4.3.13.2), so by default the chart is drawn
    landing-course-up with the runway centre on the tablet's Z = 0 axis; orientation = "north"
    gives a magnetic-north-up chart instead.

    Page order follows the tape, not the paper sheet: the tape is fed top-down, so a page is met
    from its bottom edge upward — title and data first, the plan next, and an arrival's profile
    with its tables last, above the aerodrome (layoutSections).

    All output coordinates are chart pixels, origin at the chart's bottom-left, y up.
]]

local airdrome_planner = request("main_panel/nvu/airdrome_planner.lua")
local annotation_model = request("main_panel/nvu/procedure_annotation_model.lua")
local M = {}

local KM_PER_DEG_LAT = 111.32
local KM_PER_NM = 1.852
local FT_PER_M = 3.28084
local M_PER_FT = 0.3048
local TCH_FT = 50 -- threshold crossing height used for the glide path tables
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

-- Text tiers, same as the scroll (pa3_scroll_layout.TEXT): legible from the seat
M.TEXT = { large = 104, medium = 80, small = 60 }
M.PX_PER_KM = 2048 / 80 -- 1:500 000 on the 2048 px tape

M.LAYOUT = {
    width = 2048,
    headerHeight = 380,
    dmeHeight = 170,
    profileHeight = 760, -- without a profile model; otherwise sized to its labels
    profilePlot = 420, -- glide path plot, threshold to the highest fix
    profileAxis = 120, -- distance scale under the plot
    gsHeight = 400,
    planMin = 1400,
    planMax = 2600,
    -- A scheme that begins or ends with a terminal procedure is shown whole: the SID or the STAR
    -- is a line off (into) the aerodrome. UUEE KOGO3K is 144 km = 3 700 px at 1:500 000. Twice
    -- the aerodrome page still leaves the tape a page per scheme.
    planMaxExtended = 5200,
    marginKm = 9,
    pad = 24,
    aidRowHeight = 84,
}

--------------------------------------------------------------------------------
-- Strings. Chart abbreviations follow AIP GEN 2.2 (ru) / ICAO Doc 8400 (en).
--------------------------------------------------------------------------------

-- Russian terms are the official AIP GEN 2.2 equivalents (FAP = ТКЭ, DME = ДМЕ, GPA = УНГ,
-- RDH = Нот); the assumed profile height uses the generic TCH instead of an ILS datum.
-- Where GEN 2.2 gives no Russian abbreviation (TA, TH, TRL, ALT, HGT, CH) the
-- full term is shortened. W / Vy are the Soviet crew notation for ground and vertical speed.
M.STRINGS = {
    en = {
        IAF = "IAF", IF = "IF", FAF = "FAF", FAP = "FAP", MAPt = "MAPt",
        orAbove = "or above", orBelow = "or below",
        nvuZS = "Z {z}  S {s}",
        -- Aerodrome-frame settings of the route ППМ the crew enters that frame over
        -- (РЛЭ 4.3.13.2 (5)): the numbers set on the free indicators before the switch
        aerodromeMK = "Aerodrome: DTK {c}",
        aerodromeZS = "Aerodrome Z {z}  S {s}",
        approach = "INSTRUMENT APPROACH CHART", departure = "STANDARD DEPARTURE CHART - INSTRUMENT (SID)",
        scrollStart = "S T A R T  O F  C H A R T", scrollEnd = "E N D  O F  C H A R T",
        routeChart = "Enroute chart. Scale 1:2 000 000", dtk = "DTK", fork = "Fork",
        rsbnCorrections = "RSBN corrections", rsbnColumns = { "Name", "ID", "CH", "Sm", "Zm", "Map angle" },
        noProcedure = "PROCEDURE NOT SELECTED",
        trl = "TRL", ta = "TA", th = "TH", adElev = "AD ELEV", thrElev = "THR ELEV", var = "VAR",
        rwy = "RWY", m = "m", km = "km",
        dmeArc = "{r} DME ARC",
        LOM = "LOM", LMM = "LMM", NDB = "NDB", MKR = "MKR", VOR = "VOR", VORDME = "VOR/DME", DME = "DME",
        RSBN = "RSBN", ILS = "ILS", LOC = "LOC", channel = "CH",
        msa = "MSAAT/MSHAT", msaRadius = "{r} km from ARP", unavailable = "UNAVAILABLE",
        dmeRow = "DME {id}, km", distThr = "DIST TO THR, km", thrRange = "{d} km to THR", altHgt = "ALT (HGT), m",
        gsKmh = "GS km/h", gsKt = "GS kt", rodMs = "ROD m/s", rodFpm = "ROD ft/min", time = "FAF-THR",
        gp = "GPA", tch = "TCH", hgt = "HGT", assumed = "assumed", schematic = "SCHEMATIC PROFILE",
        tchAssumption = "*Assumed threshold crossing height: 15 m (50 ft)",
        transition = "TRANSITION", magneticNorth = "MN", ias = "IAS", maxIas = "MAX IAS", minIas = "MIN IAS",
        missed = "MISSED APPROACH", offChart = "OFF CHART", fixNotes = "ADDITIONAL FIX RESTRICTIONS",
        -- Missed approach description, built from the CIFP legs as on the AIP sheet
        maClimb = "Climb", maTrack = "on track {c}°", maHeading = "on heading {c}°",
        maRadial = "on R{r}° {id}", maToFix = "to {x}", maToAltitude = "to {x}",
        maAtLeast = "at least {a}", maAtMost = "at most {a}",
        maToLimit = "to {x}", maTurnL = "turn LEFT", maTurnR = "turn RIGHT", maClimbing = "climbing to {a}",
        maThen = "then proceed",
        trueNorth = "TN",
        scale = "1:500 000",
        units = "BRG, TR, HDG MAG (RSBN TRUE). ALT, HGT, ELEV M (FT). DIST KM",
    },
    ru = {
        IAF = "КТН", IF = "КТП", FAF = "КТК", FAP = "ТКЭ", MAPt = "ТУВК",
        orAbove = "и выше", orBelow = "и ниже",
        nvuZS = "Z {z}  S {s}",
        aerodromeMK = "Аэродр.: ЗПУ {c}",
        aerodromeZS = "Аэродр. Z {z}  S {s}",
        approach = "КАРТА ЗАХОДА НА ПОСАДКУ ПО ПРИБОРАМ", departure = "КАРТА СТАНДАРТНОГО ВЫЛЕТА ПО ПРИБОРАМ (SID)",
        scrollStart = "Н А Ч А Л О  К А Р Т Ы", scrollEnd = "К О Н Е Ц  К А Р Т Ы",
        routeChart = "Маршрутная карта. Масштаб 1:2 000 000", dtk = "ЗПУ", fork = "Вилка",
        rsbnCorrections = "Коррекция по РСБН", rsbnColumns = { "Имя", "ID", "Канал", "Sm", "Zm", "УК" },
        noProcedure = "СХЕМА НЕ ВЫБРАНА",
        trl = "Эш. перех.", ta = "Абс. выс. перех.", th = "Отн. выс. перех.",
        adElev = "Превыш. АД", thrElev = "Превыш. порога", var = "Магн. склон.",
        rwy = "ВПП", m = "м", km = "км",
        dmeArc = "ДУГА ДМЕ {r}",
        LOM = "ДПРМ", LMM = "БПРМ", NDB = "ОПРС", MKR = "МРМ", VOR = "VOR", VORDME = "VOR/ДМЕ", DME = "ДМЕ",
        RSBN = "РСБН", ILS = "ILS", LOC = "КРМ", channel = "канал",
        msa = "НМБВ", msaRadius = "{r} км от КТА", unavailable = "НЕТ ДАННЫХ",
        dmeRow = "ДМЕ {id}, км", distThr = "Уд. от порога, км", thrRange = "{d} км от порога", altHgt = "Абс. (отн.) выс., м",
        gsKmh = "W, км/ч", gsKt = "W, уз", rodMs = "Vy, м/с", rodFpm = "Vy, фт/мин", time = "КТК-порог",
        gp = "УНГ", tch = "Выс. над порогом", hgt = "отн.", assumed = "принят для расчёта", schematic = "ПРОФИЛЬ УСЛОВНЫЙ",
        tchAssumption = "*Для расчёта принята высота пересечения порога ВПП 15 м (50 фут)",
        transition = "ПЕРЕХОД", magneticNorth = "М", ias = "Vпр", maxIas = "Vпр макс.", minIas = "Vпр мин.",
        missed = "УХОД НА ВТОРОЙ КРУГ", offChart = "ЗА РАМКОЙ", fixNotes = "ДОПОЛНИТЕЛЬНЫЕ ОГРАНИЧЕНИЯ В ТОЧКАХ",
        maClimb = "Набирать высоту", maTrack = "с МПУ {c}°", maHeading = "с курсом {c}°",
        maRadial = "по радиалу R{r}° {id}", maToFix = "на {x}", maToAltitude = "до высоты {x}",
        maAtLeast = "не менее {a}", maAtMost = "не более {a}",
        maToLimit = "до {x}", maTurnL = "выполнить левый разворот", maTurnR = "выполнить правый разворот",
        maClimbing = "с набором до высоты {a}", maThen = "далее следовать",
        trueNorth = "И",
        scale = "1:500 000",
        units = "Углы магнитные (РСБН истинные). Высоты м (фут). Удаления км",
    },
}

local function strings(lang)
    return M.STRINGS[lang] or M.STRINGS.en
end

local function fmt(template, params)
    return (template:gsub("{(%w+)}", function(key) return tostring(params[key] or "") end))
end

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function upper(value)
    return string.upper(trim(value))
end

function M.toNumber(value)
    if type(value) == "number" then
        return value
    end
    if type(value) == "string" then
        return tonumber(value)
    end
    return nil
end
local num = M.toNumber

local function norm360(value)
    value = (num(value) or 0) % 360
    if value < 0 then value = value + 360 end
    return value
end

local function round(value)
    return math.floor(value + 0.5)
end

-- Chart text never prints "-0.0" for a fix that sits on an axis or a mark
local function nearZero(value, tolerance)
    return math.abs(value) < (tolerance or 0.05) and 0 or value
end

-- Upper case for Latin and Cyrillic (string.upper leaves UTF-8 Cyrillic alone)
function M.upperText(text)
    text = string.upper(tostring(text or ""))
    -- а-п (D0 B0-BF) -> А-П (D0 90-9F); р-я (D1 80-8F) -> Р-Я (D0 A0-AF); ё (D1 91) -> Ё (D0 81)
    return (text:gsub("\208([\176-\191])", function(c)
        return "\208" .. string.char(c:byte() - 32)
    end):gsub("\209([\128-\143])", function(c)
        return "\208" .. string.char(c:byte() + 32)
    end):gsub("\209\145", "\208\129"))
end

local function utf8len(text)
    local _, count = tostring(text):gsub("[^\128-\191]", "")
    return count
end

local function normalizeRunway(value)
    value = upper(value):gsub("^RUNWAY", ""):gsub("^RWY", ""):gsub("^RW", ""):gsub("%s+", "")
    value = value:gsub("[^0-9LRC]", "")
    return value ~= "" and ("RW" .. value) or ""
end

-- "RW14R" -> "14R" (en) / "14П" (ru)
local function runwayLabel(runway, lang)
    local label = normalizeRunway(runway):gsub("^RW", "")
    if lang == "ru" then
        label = label:gsub("L$", "Л"):gsub("R$", "П"):gsub("C$", "Ц")
    end
    return label
end

local function inferRunwayFromIdent(ident)
    ident = upper(ident)
    local candidate = ident:match("RWY?(%d%d?[LRC]?)$")
        or ident:match("^[A-Z](%d%d[LRC])[A-Z]?$")
        or ident:match("^[A-Z](%d%d)[A-Z]?$")
        or ident:match("(%d%d[LRC]?)$")
    return normalizeRunway(candidate)
end

local function navTypes()
    return {
        AIRPORT = rawget(_G, "NAV_AIRPORT") or 1,
        NDB = rawget(_G, "NAV_NDB") or 2,
        VOR = rawget(_G, "NAV_VOR") or 4,
        ILS = rawget(_G, "NAV_ILS") or 8,
        LOC = rawget(_G, "NAV_LOCALIZER") or 16,
        GS = rawget(_G, "NAV_GLIDESLOPE") or 32,
        OM = rawget(_G, "NAV_OUTERMARKER") or 64,
        MM = rawget(_G, "NAV_MIDDLEMARKER") or 128,
        IM = rawget(_G, "NAV_INNERMARKER") or 256,
        FIX = rawget(_G, "NAV_FIX") or 512,
        DME = rawget(_G, "NAV_DME") or 1024,
    }
end

-- Frequency text by navaid type: VOR/ILS MHz (11230 -> "112.3"), NDB kHz ("1215")
function M.formatFrequency(nav, T)
    T = T or navTypes()
    local freq = num(nav and nav.freq)
    if not freq or freq <= 0 then
        return ""
    end
    if nav.type == T.NDB or nav.type == T.OM or nav.type == T.MM or nav.type == T.IM then
        return tostring(round(freq))
    end
    if nav.type == T.RSBN or nav.rsbn then
        return tostring(round(freq))
    end
    local text = string.format("%.2f", freq / 100)
    return (text:gsub("0$", ""))
end

--------------------------------------------------------------------------------
-- Procedure naming (kept compatible with the previous model's API)
--------------------------------------------------------------------------------

-- The FPL procedure a chart is built from: the SID for a departure, the approach for an arrival;
-- "star" reaches the arrival's STAR, which the approach chart shows before the approach itself.
function M.selectedProcedureForChart(fpln, chartKind)
    local procedures = fpln and fpln.procedures or nil
    if not procedures then
        return nil
    end
    if chartKind == "departure" then
        return procedures.sid
    end
    if chartKind == "arrival" then
        return procedures.approach
    end
    if chartKind == "star" then
        return procedures.star
    end
    return nil
end

function M.procedureRunway(selection)
    if not selection then
        return ""
    end
    local procedure = selection.procedure or {}
    local runway = normalizeRunway(selection.runway)
    if runway == "" then
        runway = inferRunwayFromIdent(selection.ident or procedure.ident)
    end
    if runway == "" and procedure.runways then
        local keys = {}
        for key in pairs(procedure.runways) do keys[#keys + 1] = key end
        table.sort(keys)
        runway = normalizeRunway(keys[1])
    end
    return runway
end

local APPROACH_TYPES = {
    I = "ILS", L = "LOC", D = "VOR/DME", V = "VOR", N = "NDB", Q = "NDB/DME", B = "LOC/BC",
    R = "RNAV", H = "RNP", P = "GLS", S = "VOR", X = "LDA", U = "SDF",
}

-- "I14RY" -> "ILS Y RWY 14R", "D32L" -> "VOR/DME RWY 32L", SID "KIR1D" -> "KIR1D RWY 14R"
function M.procedureDisplayName(selection, lang)
    local S = strings(lang)
    if not selection or not selection.procedure then
        return S.noProcedure
    end
    local procedure = selection.procedure
    local ident = upper(selection.ident or procedure.ident)
    local runway = runwayLabel(M.procedureRunway(selection), lang)
    local rwy = runway ~= "" and (" " .. S.rwy .. " " .. runway) or ""
    if selection.kind == "APPCH" then
        local base = APPROACH_TYPES[ident:sub(1, 1)] or "APP"
        -- Multiple-approach letter after the runway: I14RY -> Y, I07Z -> Z; D32L is runway 32L
        local multiple = ident:match("^%a%d%d[LRC](%a)$") or ident:match("^%a%d%d([ABD-KM-QS-Z])$") or
            ident:match("^%a%d%d[LRC]?%-(%a)$")
        if multiple then
            base = base .. " " .. multiple
        end
        return base .. rwy
    end
    return ident .. rwy
end

function M.selectionLabel(selection, lang)
    return M.procedureDisplayName(selection, lang)
end

--------------------------------------------------------------------------------
-- Altitude / constraint formatting
--------------------------------------------------------------------------------

-- Height above the threshold, metres, rounded up to 5 m as the AIP does: 5000 ft over a
-- 113.5 m threshold -> 1415
local function heightText(altFt, thrElevFt)
    local h = (altFt - (thrElevFt or 0)) * M_PER_FT
    return tostring(math.ceil(h / 5 - 1e-6) * 5)
end

-- Altitude, metres first: "1524 м (5000')"; flight levels "2134 м (FL070)"
function M.formatAltitude(ft, lang, flightLevel)
    local S = strings(lang)
    local metres = round(ft * M_PER_FT)
    if flightLevel then
        return string.format("%d %s (%s)", metres, S.m, flightLevel)
    end
    return string.format("%d %s (%d')", metres, S.m, round(ft))
end

-- { "1524 м (5000')", "or above" } / { "2134 м (FL070)", "or above" }
function M.altitudeLines(constraints, thrElevFt, lang)
    local S = strings(lang)
    constraints = constraints or {}
    local raw = upper(constraints.altitude1Raw)
    local ft = num(constraints.altitude1)
    local text
    if raw:match("^FL%d+$") then
        text = M.formatAltitude(tonumber(raw:sub(3)) * 100, lang, raw)
    elseif ft and ft > 0 then
        text = M.formatAltitude(ft, lang)
    else
        return {}
    end
    local desc = upper(constraints.altitudeDescriptor)
    local lines = { text }
    local qualifier
    if desc == "+" or desc == "J" or desc == "V" then
        qualifier = S.orAbove
    elseif desc == "-" or desc == "Y" then
        qualifier = S.orBelow
    end
    if qualifier then
        if utf8len(text) + utf8len(qualifier) + 1 <= 15 then
            lines[1] = text .. " " .. qualifier
        else
            lines[2] = qualifier
        end
    elseif desc == "B" then
        local ft2 = num(constraints.altitude2)
        local raw2 = upper(constraints.altitude2Raw)
        if raw2:match("^FL%d+$") then
            lines[2] = lines[1]
            lines[1] = M.formatAltitude(tonumber(raw2:sub(3)) * 100, lang, raw2) .. " -"
        elseif ft2 and ft2 > 0 then
            lines[2] = lines[1]
            lines[1] = M.formatAltitude(ft2, lang) .. " -"
        end
    end
    return lines
end

function M.speedText(constraints, lang)
    if not constraints or not num(constraints.speedLimit) or num(constraints.speedLimit) <= 0 then return nil end
    local S = strings(lang)
    local desc = upper(constraints.speedLimitDescriptor)
    local caption = desc == "-" and S.maxIas or desc == "+" and S.minIas or S.ias
    local value = annotation_model.formatSpeedConstraint(constraints)
    if lang == "ru" then value = value:gsub("km/h", "км/ч"):gsub("kt", "уз") end
    return caption .. " " .. value
end

--------------------------------------------------------------------------------
-- Frame: geographic -> chart km -> chart px
--------------------------------------------------------------------------------

-- Local projection around (lat0, lon0) rotated so that magnetic course `up` points up.
-- magvar is west positive (X-Plane convention): magnetic = true + magvar.
function M.newFrame(lat0, lon0, magvar, upCourseMag)
    local cosLat = math.cos(math.rad(lat0))
    local upTrue = math.rad((upCourseMag or 0) - (magvar or 0))
    local c, s = math.cos(upTrue), math.sin(upTrue)
    local frame = { lat0 = lat0, lon0 = lon0, magvar = magvar or 0, up = upCourseMag or 0 }
    function frame.toKm(lat, lon)
        local e = (lon - lon0) * KM_PER_DEG_LAT * cosLat
        local n = (lat - lat0) * KM_PER_DEG_LAT
        return e * c - n * s, e * s + n * c
    end
    function frame.fromKm(x, y)
        local e, n = x * c + y * s, -x * s + y * c
        return lat0 + n / KM_PER_DEG_LAT, lon0 + e / (KM_PER_DEG_LAT * cosLat)
    end
    -- Screen angle (degrees from +x, counter-clockwise) of a magnetic bearing
    function frame.screenAngle(bearingMag)
        return 90 - (bearingMag - (upCourseMag or 0))
    end
    return frame
end

-- Magnetic bearing and distance (km) from a to b, both {lat, lon}
local function bearingDistance(a, b, magvar)
    local cosLat = math.cos(math.rad((a.lat + b.lat) / 2))
    local e = (b.lon - a.lon) * KM_PER_DEG_LAT * cosLat
    local n = (b.lat - a.lat) * KM_PER_DEG_LAT
    local trueBearing = math.deg(atan2(e, n))
    return norm360(trueBearing + (magvar or 0)), math.sqrt(e * e + n * n)
end

local function pointDistanceKm(a, b)
    local cosLat = math.cos(math.rad((a.lat + b.lat) / 2))
    local e = (b.lon - a.lon) * KM_PER_DEG_LAT * cosLat
    local n = (b.lat - a.lat) * KM_PER_DEG_LAT
    return math.sqrt(e * e + n * n)
end

local function validPoint(p)
    return p and num(p.lat) and num(p.lon)
end

--------------------------------------------------------------------------------
-- Label placer: rectangles and line segments in a spatial grid
--------------------------------------------------------------------------------

local Placer = {}
Placer.__index = Placer
local CELL = 128

function M.newPlacer(bounds, gap)
    return setmetatable({ bounds = bounds, gap = gap or 10, cells = {}, stamp = 0, items = 0 }, Placer)
end

function Placer:insert(item, x0, y0, x1, y1)
    for cx = math.floor(x0 / CELL), math.floor(x1 / CELL) do
        for cy = math.floor(y0 / CELL), math.floor(y1 / CELL) do
            local key = cx * 100003 + cy
            local cell = self.cells[key]
            if not cell then
                cell = {}
                self.cells[key] = cell
            end
            cell[#cell + 1] = item
        end
    end
end

function Placer:addRect(x, y, w, h)
    local item = { kind = "rect", x = x, y = y, w = w, h = h }
    self:insert(item, x, y, x + w, y + h)
    return item
end

function Placer:addSegment(x1, y1, x2, y2, pad)
    pad = pad or 6
    local item = { kind = "seg", x1 = x1, y1 = y1, x2 = x2, y2 = y2, pad = pad }
    self:insert(item, math.min(x1, x2) - pad, math.min(y1, y2) - pad, math.max(x1, x2) + pad, math.max(y1, y2) + pad)
    return item
end

function Placer:addPolyline(points, pad)
    for i = 1, #points - 1 do
        local a, b = points[i], points[i + 1]
        self:addSegment(a.x, a.y, b.x, b.y, pad)
    end
end

local function segmentHitsRect(s, r)
    local x0, y0, x1, y1 = r.x - s.pad, r.y - s.pad, r.x + r.w + s.pad, r.y + r.h + s.pad
    -- Liang-Barsky clip of the segment against the expanded rect
    local dx, dy = s.x2 - s.x1, s.y2 - s.y1
    local t0, t1 = 0, 1
    local p = { -dx, dx, -dy, dy }
    local q = { s.x1 - x0, x1 - s.x1, s.y1 - y0, y1 - s.y1 }
    for i = 1, 4 do
        if p[i] == 0 then
            if q[i] < 0 then return false end
        else
            local t = q[i] / p[i]
            if p[i] < 0 then
                if t > t1 then return false end
                if t > t0 then t0 = t end
            else
                if t < t0 then return false end
                if t < t1 then t1 = t end
            end
        end
    end
    return true
end

function Placer:fits(r)
    local b = self.bounds
    if b and (r.x < b.x or r.y < b.y or r.x + r.w > b.x + b.w or r.y + r.h > b.y + b.h) then
        return false
    end
    self.stamp = self.stamp + 1
    local stamp, gap = self.stamp, self.gap
    for cx = math.floor((r.x - gap) / CELL), math.floor((r.x + r.w + gap) / CELL) do
        for cy = math.floor((r.y - gap) / CELL), math.floor((r.y + r.h + gap) / CELL) do
            local cell = self.cells[cx * 100003 + cy]
            if cell then
                for _, o in ipairs(cell) do
                    if o.seen ~= stamp then
                        o.seen = stamp
                        if o.kind == "rect" then
                            if r.x < o.x + o.w + gap and o.x < r.x + r.w + gap and
                                r.y < o.y + o.h + gap and o.y < r.y + r.h + gap then
                                return false
                            end
                        elseif segmentHitsRect(o, r) then
                            return false
                        end
                    end
                end
            end
        end
    end
    return true
end

-- True when a leader from the anchor (starting outside its symbol) to the point (cx, cy) on the
-- box passes no placed box or symbol within `pad` px
function Placer:leaderClear(ax, ay, cx, cy, clear, pad)
    local dx, dy = cx - ax, cy - ay
    local len = math.sqrt(dx * dx + dy * dy)
    -- Start past the corner of the anchor's own (square) symbol box and the pad below
    clear = clear * 1.42 + 10
    if len <= clear then return true end
    -- Keeps a little clear of other symbols, so a leader cannot seem to point at them
    local seg = { x1 = ax + dx / len * clear, y1 = ay + dy / len * clear, x2 = cx, y2 = cy, pad = pad or 0 }
    self.stamp = self.stamp + 1
    local stamp = self.stamp
    for gx = math.floor(math.min(seg.x1, seg.x2) / CELL), math.floor(math.max(seg.x1, seg.x2) / CELL) do
        for gy = math.floor(math.min(seg.y1, seg.y2) / CELL), math.floor(math.max(seg.y1, seg.y2) / CELL) do
            local cell = self.cells[gx * 100003 + gy]
            if cell then
                for _, o in ipairs(cell) do
                    if o.seen ~= stamp then
                        o.seen = stamp
                        if o.kind == "rect" and segmentHitsRect(seg, o) then
                            return false
                        end
                    end
                end
            end
        end
    end
    return true
end

-- Places a w x h box near an anchor whose symbol has radius `clear`. Directions are tried in
-- order of preference (prefer: screen angle in degrees, or nil for right/left/up/down first),
-- then at growing distances; a box placed away from its anchor gets a leader line.
-- Returns rect (with .leader = true when detached) or nil.
function Placer:place(ax, ay, w, h, clear, prefer, maxDistance, leaderPad)
    local angles = {}
    if prefer then
        for i = 0, 23 do
            local delta = (i % 2 == 1 and 1 or -1) * math.ceil(i / 2) * 15
            angles[#angles + 1] = prefer + delta
        end
    else
        angles = { 0, 180, 90, 270, 45, 135, 315, 225 }
        for deg = 15, 345, 15 do
            if deg % 45 ~= 0 then angles[#angles + 1] = deg end
        end
    end
    -- Nearest first: grow the leader in 40 px steps
    for extra = 0, maxDistance or 600, 40 do
        local r = (clear or 0) + self.gap + extra
        for _, deg in ipairs(angles) do
            local a = math.rad(deg)
            local ca, sa = math.cos(a), math.sin(a)
            -- Box edge (not centre) at distance r in this direction
            local cx = ax + ca * (r + w / 2 * math.abs(ca))
            local cy = ay + sa * (r + h / 2 * math.abs(sa))
            local rect = { x = cx - w / 2, y = cy - h / 2, w = w, h = h }
            -- The leader is drawn from the box corner nearest the anchor (a flag's staff end)
            local lx = ax <= cx and rect.x + 4 or rect.x + w - 4
            local ly = ay < cy and rect.y + 4 or rect.y + h - 4
            if self:fits(rect) and (extra == 0 or self:leaderClear(ax, ay, lx, ly, (clear or 0) + 4, leaderPad)) then
                self:addRect(rect.x, rect.y, rect.w, rect.h)
                rect.leader = extra > 0
                rect.anchorX, rect.anchorY = ax, ay
                return rect
            end
        end
    end
    return nil
end

-- Text laid along a line: a w x h box centred on (cx, cy), turned by angleDeg (screen degrees,
-- counter-clockwise). Checked and reserved as a row of h-sized squares along its axis, which
-- follows a slanted label far closer than its bounding box would.
function Placer:placeAlong(cx, cy, angleDeg, w, h)
    local a = math.rad(angleDeg)
    local ux, uy = math.cos(a), math.sin(a)
    local n = math.max(1, math.ceil(w / (h * 0.8)))
    local step = (w - h) / math.max(1, n - 1)
    local tiles = {}
    for i = 0, n - 1 do
        local t = n == 1 and 0 or (-(w - h) / 2 + i * step)
        local r = { x = cx + ux * t - h / 2, y = cy + uy * t - h / 2, w = h, h = h }
        if not self:fits(r) then return false end
        tiles[#tiles + 1] = r
    end
    for _, r in ipairs(tiles) do self:addRect(r.x, r.y, r.w, r.h) end
    return true
end

--------------------------------------------------------------------------------
-- Text blocks
--------------------------------------------------------------------------------

-- Callsign spaced for the Morse font, one glyph per letter (as pa3_scroll_layout.morseText)
local function morseText(id)
    return (tostring(id or "")):upper():gsub("%W", ""):gsub(".", "%0 "):sub(1, -2)
end

local function defaultMeasure(text, size)
    return utf8len(text) * size * 0.52
end

-- Synthetic bold is a little wider than the regular face
local BOLD_WIDTH = 1.04

-- lines: { {text=, size=, font=, bold=, italic=, rule=} }; returns block with w/h and per-line
-- metrics. `rule` draws a hairline under the line (AIP fix labels: description over altitude).
local function makeBlock(lines, measure, pad, style)
    pad = pad or 10
    local block = { lines = {}, style = style or "plain", pad = pad }
    local w, h = 0, 0
    for _, line in ipairs(lines) do
        if line.text and line.text ~= "" then
            local size = line.size or M.TEXT.small
            local lw = measure(line.text, size, line.font) * (line.bold and BOLD_WIDTH or 1)
            local lh = size * 1.12 + (line.rule and 8 or 0)
            block.lines[#block.lines + 1] = { text = line.text, size = size, font = line.font, w = lw, h = lh,
                align = line.align, bold = line.bold, italic = line.italic, rule = line.rule }
            w = math.max(w, lw)
            h = h + lh
        end
    end
    block.w = w + pad * 2
    block.h = h + pad * 2
    return block
end

--------------------------------------------------------------------------------
-- Procedure geometry
--------------------------------------------------------------------------------

local function legRouteType(leg)
    return upper((leg.flags and leg.flags.routeType) or (leg.raw and leg.raw.routeType))
end

local function legTransition(leg)
    return upper(leg.raw and leg.raw.transitionIdent)
end

local function legPoints(leg)
    local points = {}
    for _, p in ipairs((leg.geometry and leg.geometry.points) or {}) do
        if validPoint(p) then
            points[#points + 1] = { lat = num(p.lat), lon = num(p.lon), ident = p.ident }
        end
    end
    return points
end

local function geometryKey(leg, points)
    local first, last = points[1], points[#points]
    return string.format("%s|%s|%.3f,%.3f|%.3f,%.3f|%d", upper(leg.pathTerminator), upper(leg.fix),
        first.lat, first.lon, last.lat, last.lon, #points)
end

local function isRunwayFix(ident)
    return upper(ident):match("^RW%d") ~= nil
end

-- CIFP-coded fixes (D291L, CF14R, FF14R) are described by radial/distance on the chart
local function isCodedFix(ident)
    ident = upper(ident)
    return ident:match("%d") ~= nil or #ident ~= 5
end

--------------------------------------------------------------------------------
-- Model building
--------------------------------------------------------------------------------

local Builder = {}
Builder.__index = Builder

function Builder:km(p)
    return self.frame.toKm(p.lat, p.lon)
end

function Builder:px(p)
    local x, y = self.frame.toKm(p.lat, p.lon)
    return self.axisX + x * self.scale, self.originY + y * self.scale
end

-- Collects every leg to draw, deduplicated by geometry; earlier styles win
function Builder:collectLegs(opts)
    local legs, seen = {}, {}
    local function add(leg, style, transition)
        local points = legPoints(leg)
        if #points == 0 then return end
        local key = geometryKey(leg, points)
        if seen[key] then return end
        seen[key] = true
        legs[#legs + 1] = { leg = leg, style = style, points = points, transition = transition }
    end

    local selectedTransition = upper(self.selection and self.selection.transition)
    -- An arrival with a STAR carries it: the STAR is flown into the approach, so it comes first
    -- and is drawn as the route (not as one alternative transition among the others)
    for _, leg in ipairs(opts.starLegs or {}) do
        add(leg, "star", upper(opts.starIdent))
    end
    for _, leg in ipairs(opts.activeLegs or {}) do
        local isTransition = legRouteType(leg) == "A" or (legTransition(leg) ~= "" and self.isDeparture)
        if self.isDeparture then
            add(leg, "selected", selectedTransition)
        elseif isTransition then
            add(leg, "selected", legTransition(leg))
        else
            add(leg, "final")
        end
    end
    for _, transition in ipairs(opts.transitions or {}) do
        for _, leg in ipairs(transition.legs or {}) do
            add(leg, "transition", upper(transition.ident))
        end
    end
    for _, leg in ipairs(opts.missedLegs or {}) do
        add(leg, leg.kind == "hold" and "hold" or "missed")
    end
    self.legs = legs
end

-- Navaid by ident, DME-capable types only (an RSBN or NDB of the same name must not shadow it)
function Builder:findDme(ident)
    ident = upper(ident)
    if ident == "" then return nil end
    for _, nav in ipairs(self.airport.navaids or {}) do
        if upper(nav.id) == ident and (nav.type == self.T.VOR or nav.type == self.T.DME) then
            return nav
        end
    end
    return nil
end

-- Station ranges are never replaced by distance to the threshold under the same callsign.
function Builder:finalRangeText(point)
    local nav = self.finalNavaid and self:findDme(self.finalNavaid)
    if nav then return string.format("D%.1f %s", pointDistanceKm(nav, point), upper(nav.id)) end
    if self.threshold then
        return fmt(self.S.thrRange, { d = string.format("%.1f", pointDistanceKm(point, self.threshold)) })
    end
    return nil
end

-- Describes a coded fix by radial/distance from the DME it was built on: "R291° D23.0 RG"
function Builder:describeFix(fix)
    if not isCodedFix(fix.ident) then
        return fix.ident
    end
    if fix.arcNavaid and fix.arcCenter then
        local radial, dist = bearingDistance(fix.arcCenter, fix.point, self.magvar)
        -- On the arc the published distance is the arc radius
        if fix.arcRadiusKm and math.abs(dist - fix.arcRadiusKm) < 0.6 then dist = fix.arcRadiusKm end
        return string.format("R%03d° D%.1f %s", round(radial) % 360, dist, fix.arcNavaid)
    end
    if fix.onFinal then return self:finalRangeText(fix.point) or fix.ident end
    local nav = fix.navaid and self:findDme(fix.navaid)
    if nav and not fix.onFinal then
        local radial, dist = bearingDistance(nav, fix.point, self.magvar)
        return string.format("R%03d° D%.1f %s", round(radial) % 360, dist, upper(nav.id))
    end
    -- RG27B: the leading letters name the VOR/DME the fix is defined on
    local prefix = fix.ident:match("^(%a%a%a?)%d")
    local prefixNav = prefix and self:findDme(prefix)
    if prefixNav and not fix.onFinal then
        local radial, dist = bearingDistance(prefixNav, fix.point, self.magvar)
        return string.format("R%03d° D%.1f %s", round(radial) % 360, dist, upper(prefixNav.id))
    end
    return fix.ident
end

-- Merge the same visit to a fix; a MAPt retains its own constraints when the fix is revisited.
function Builder:collectFixes()
    local fixes, byIdent = {}, {}
    local function get(ident, point, role)
        local visits = byIdent[ident] or {}
        for _, fix in ipairs(visits) do
            if (fix.roles.MAPt == true) == (role == "MAPt") and pointDistanceKm(fix.point, point) < 0.3 then
                return fix
            end
        end
        local fix = { ident = ident, point = point, roles = {}, priority = 0 }
        visits[#visits + 1] = fix
        byIdent[ident] = visits
        fixes[#fixes + 1] = fix
        return fix
    end

    for _, item in ipairs(self.legs) do
        local leg = item.leg
        local ident = upper(leg.fix)
        local last = validPoint(leg.contextLabelPoint) and leg.contextLabelPoint or item.points[#item.points]
        if ident ~= "" and not isRunwayFix(ident) then
            local fix = get(ident, last, leg.role)
            if leg.role then fix.roles[leg.role] = true end
            fix.selected = fix.selected or item.style == "selected" or item.style == "final"
            fix.onFinal = fix.onFinal or item.style == "final"
            fix.onStar = fix.onStar or item.style == "star"
            fix.onMissed = fix.onMissed or item.style == "missed"
            fix.navaid = fix.navaid or (upper(leg.navaid) ~= "" and upper(leg.navaid) or nil)
            local rank = item.style == "final" and 4 or item.style == "selected" and 3 or item.style == "star" and 2 or 1
            if M.speedText(leg.constraints, self.lang) and rank > (fix.speedRank or 0) then
                fix.speed, fix.speedRank = leg.constraints, rank
            end
            local flags = leg.geometry and leg.geometry.flags or {}
            if leg.kind == "arc" and flags.arcCenter and validPoint(flags.arcCenter) then
                fix.arcCenter = { lat = num(flags.arcCenter.lat), lon = num(flags.arcCenter.lon) }
                fix.arcNavaid = upper(flags.arcNavaid or leg.navaid)
                fix.arcRadiusKm = (num(flags.arcRadiusNm) or num(leg.raw and leg.raw.rho) or 0) * KM_PER_NM
            end
            -- Altitude: the initial fix of a transition wins, then legs ending at the fix
            if item.style ~= "missed" and item.style ~= "hold" then
                local c = leg.constraints or {}
                local hasAlt = num(c.altitude1) or upper(c.altitude1Raw):match("^FL")
                if hasAlt and (not fix.constraints or rank > fix.constraintRank or
                    (rank == fix.constraintRank and leg.kind == "initial_fix" and not fix.constraintFromIF)) then
                    fix.constraints = c
                    fix.constraintRank = rank
                    fix.constraintFromIF = leg.kind == "initial_fix"
                end
            end
        end
    end

    -- Arc starts are IAFs on DME arcs: give them the arc's DME for their description
    for _, item in ipairs(self.legs) do
        local leg = item.leg
        local flags = leg.geometry and leg.geometry.flags or {}
        if leg.kind == "arc" and flags.arcCenter and validPoint(flags.arcCenter) then
            local startIdent = upper(flags.arcStartIdent)
            local fix
            for _, candidate in ipairs(byIdent[startIdent] or {}) do
                if not candidate.roles.MAPt and pointDistanceKm(candidate.point, item.points[1]) < 0.3 then
                    fix = candidate
                    break
                end
            end
            if not fix then
                -- the arc's start is the previous leg's fix; match by position
                for _, f in ipairs(fixes) do
                    if pointDistanceKm(f.point, item.points[1]) < 0.3 then fix = f break end
                end
            end
            if fix and not fix.arcCenter then
                fix.arcCenter = { lat = num(flags.arcCenter.lat), lon = num(flags.arcCenter.lon) }
                fix.arcNavaid = upper(flags.arcNavaid or leg.navaid)
                fix.arcRadiusKm = (num(flags.arcRadiusNm) or num(leg.raw and leg.raw.rho) or 0) * KM_PER_NM
            end
        end
    end
    self.fixes = fixes
end

-- Position against the final: km before the threshold along the extended centreline
-- (negative past it) and km off the centreline
-- МКпос as printed on the chart: the published landing course. On a straight-in that is the
-- approach's final course — CIFP whole degrees, the same figure as in the landing-aid box and the
-- large course; the runway's own direction (apt.dat geometry, which can be half a degree off the
-- AIP) is only used when the final is flown at an angle to the centreline.
function Builder:landingCourse()
    local final = num(self.finalCourse)
    local runway = num(self.runwayCourse)
    if final and runway then
        local delta = math.abs(((final - runway + 540) % 360) - 180)
        return delta <= 10 and final or runway
    end
    return final or runway or 0
end

function Builder:finalOffset(nav)
    if not (self.threshold and self.finalCourse) then return nil end
    local brg, dist = bearingDistance(self.threshold, nav, self.magvar)
    local back = norm360(self.finalCourse + 180)
    local diff = math.rad(brg - back)
    return dist * math.cos(diff), math.abs(dist * math.sin(diff))
end

-- Picks the navaids to draw and classifies them (LOM/LMM/VOR/DME...)
function Builder:collectNavaids()
    local T = self.T
    local used, dmeUsed, usedNdb = {}, {}, {}
    for _, item in ipairs(self.legs) do
        local leg = item.leg
        used[upper(leg.navaid)] = true
        used[upper(leg.fix)] = true
        local flags = leg.geometry and leg.geometry.flags or {}
        used[upper(flags.arcNavaid)] = true
        -- NDBs the procedure is flown on: CIFP section D, subsection B
        local raw = leg.raw or {}
        if upper(raw.recommendedNavaidSubsection) == "B" then
            usedNdb[upper(leg.navaid)] = true
        end
        if upper(raw.fixSection) == "D" and upper(raw.fixSubsection) == "B" then
            usedNdb[upper(leg.fix)] = true
        end
        -- DME arcs and radial/DME fixes need a DME at their navaid
        if leg.kind == "arc" then
            dmeUsed[upper(flags.arcNavaid or leg.navaid)] = true
        end
    end
    used[""] = nil

    local markers, others = {}, {}
    for _, nav in ipairs(self.airport.navaids or {}) do
        if validPoint(nav) then
            if nav.type == T.OM or nav.type == T.MM or nav.type == T.IM then
                markers[#markers + 1] = nav
            elseif nav.type ~= T.FIX and nav.type ~= T.AIRPORT and nav.type ~= T.ILS and nav.type ~= T.LOC
                and nav.type ~= T.GS then
                others[#others + 1] = nav
            end
        end
    end

    local items = {}
    local mergedDme = {}
    for _, nav in ipairs(others) do
        if nav.type == T.DME then
            for _, other in ipairs(others) do
                if other ~= nav and other.type == T.VOR and upper(other.id) == upper(nav.id) then
                    mergedDme[nav] = true
                    other.hasDME = true
                end
            end
        end
    end

    -- On the extended centreline of the selected runway, where the locators with markers are.
    -- Departure charts take both sides of the take-off runway.
    local function onCentreline(nav)
        local along, cross = self:finalOffset(nav)
        if not along then return false, nil end
        local minAlong = self.isDeparture and -16 or -0.5
        return along > minAlong and along < 12 and cross < 0.3, along
    end
    -- With a procedure the chart keeps, like the AIP sheet, only the locators and markers of
    -- this approach (or the ones the procedure uses); other runways' locators clutter the
    -- aerodrome at 1:500 000. Without a procedure all are shown.
    local function wanted(ident, nav)
        if not self.hasProcedure then return true end
        if self.isDeparture then return used[upper(ident)] == true end
        return usedNdb[upper(ident)] or (onCentreline(nav))
    end

    for _, nav in ipairs(others) do
        if not mergedDme[nav] then
            local kind
            if nav.type == T.VOR then
                kind = (nav.hasDME or dmeUsed[upper(nav.id)]) and "VORDME" or "VOR"
            elseif nav.type == T.NDB then
                kind = "NDB"
            elseif nav.type == T.DME then
                kind = "DME"
            elseif T.RSBN and nav.type == T.RSBN then
                kind = "RSBN"
            end
            if kind == "NDB" and not wanted(nav.id, nav) then
                kind = nil
            end
            if self.hasProcedure and self.isDeparture and not used[upper(nav.id)] and kind ~= "RSBN" then
                kind = nil
            end
            if kind then
                local item = { nav = nav, kind = kind, ident = upper(nav.id), priority = 30 }
                if kind == "NDB" then
                    -- ДПРМ / БПРМ: locator with a marker (GEN 2.3-10 symbol 2)
                    for _, marker in ipairs(markers) do
                        if pointDistanceKm(marker, nav) < 0.6 then
                            item.kind = marker.type == T.OM and "LOM" or "LMM"
                            item.marker = marker
                        end
                    end
                    -- Without marker data: a locator on the centreline is a ДПРМ beyond 3 km of
                    -- the nearest runway end, a БПРМ closer in (both directions on departure)
                    local onLine, along = onCentreline(nav)
                    if item.kind == "NDB" and onLine then
                        local runwayKm = self.runwayCenter and 2 * pointDistanceKm(self.threshold, self.runwayCenter) or 0
                        local fromEnd = along >= 0 and along or (-along - runwayKm)
                        item.kind = fromEnd > 3 and "LOM" or "LMM"
                    end
                    if item.kind ~= "NDB" then item.priority = 80 end
                end
                if used[item.ident] and (kind == "VORDME" or kind == "VOR" or kind == "DME") then
                    item.priority = math.max(item.priority, 68)
                end
                if kind == "VORDME" or kind == "VOR" or kind == "RSBN" then
                    item.priority = math.max(item.priority, 50)
                end
                items[#items + 1] = item
            end
        end
    end
    -- Markers without a locator (GEN 2.3-10 symbol 1)
    for _, marker in ipairs(markers) do
        local merged = false
        for _, item in ipairs(items) do
            if item.marker == marker then merged = true end
        end
        if not merged and wanted(marker.id, marker) then
            items[#items + 1] = { nav = marker, kind = "MKR", ident = upper(marker.id), priority = 20, marker = marker }
        end
    end
    table.sort(items, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return a.ident < b.ident
    end)
    self.navaidItems = items

    -- Groups of navaids within MERGE_KM: one data box, members listed by importance
    -- VOR/DME and RSBN of one aerodrome merge within MERGE_KM; NDBs only when truly co-located
    local function isNdbKind(kind)
        return kind == "NDB" or kind == "LOM" or kind == "LMM" or kind == "MKR"
    end
    local groups = {}
    for _, item in ipairs(items) do
        local home
        for _, g in ipairs(groups) do
            local first = g.items[1]
            local limit = (isNdbKind(first.kind) or isNdbKind(item.kind)) and M.COLOCATED_KM or M.MERGE_KM
            if pointDistanceKm(first.nav, item.nav) <= limit then home = g break end
        end
        if home then
            home.items[#home.items + 1] = item
        else
            groups[#groups + 1] = { items = { item }, priority = item.priority }
        end
    end
    self.navaidGroups = groups
end

M.MERGE_KM = 2.2
M.COLOCATED_KM = 0.5
M.MAX_GROUP_NAVAIDS = 2

-- Landing (or take-off) runway, threshold and course
function Builder:resolveRunway(opts)
    local airport = self.airport
    local runwayId = runwayLabel(self.runway, "en")
    local best
    for _, rw in ipairs(airport.runways or {}) do
        if validPoint({ lat = rw.lat1, lon = rw.lon1 }) and validPoint({ lat = rw.lat2, lon = rw.lon2 }) then
            if upper(rw.id1) == runwayId then
                best = { thr = { lat = rw.lat1, lon = rw.lon1 }, far = { lat = rw.lat2, lon = rw.lon2 }, rw = rw }
            elseif upper(rw.id2) == runwayId then
                best = { thr = { lat = rw.lat2, lon = rw.lon2 }, far = { lat = rw.lat1, lon = rw.lon1 }, rw = rw }
            end
        end
    end
    if best then
        local course = bearingDistance(best.thr, best.far, self.magvar)
        self.threshold = best.thr
        self.runwayCourse = course
        self.runwayCenter = { lat = (best.thr.lat + best.far.lat) / 2, lon = (best.thr.lon + best.far.lon) / 2 }
    end
    -- Use the same runway endpoints and spherical frame as NVU -> Airdrome.
    if not self.isDeparture then
        local runways = opts.selection and opts.selection.airport and opts.selection.airport.runways or {}
        local thr = runways[self.runway]
        local far = runways[airdrome_planner.reciprocal(self.runway) or ""]
        local rwy = thr and far and { thrLat = thr.latitude, thrLon = thr.longitude,
            farLat = far.latitude, farLon = far.longitude, magvar = self.magvar } or
            (best and { thrLat = best.thr.lat, thrLon = best.thr.lon,
                farLat = best.far.lat, farLon = best.far.lon, magvar = self.magvar })
        local runwayFrame = airdrome_planner.runway_frame(rwy)
        if runwayFrame then
            self.threshold = { lat = rwy.thrLat, lon = rwy.thrLon }
            self.runwayCourse = runwayFrame.mk_pos
            self.runwayCenter = { lat = runwayFrame.lat, lon = runwayFrame.lon }
            self.arrivalFrame = airdrome_planner.leg_frame(runwayFrame.leg, runwayFrame.lat, runwayFrame.lon)
        end
    end
    -- CIFP threshold overrides apt.dat when present (same source as the procedure)
    if opts.threshold and validPoint(opts.threshold) then
        self.threshold = { lat = num(opts.threshold.lat), lon = num(opts.threshold.lon) }
    end
    for _, item in ipairs(self.legs or {}) do
        if item.style == "final" and num(item.leg.course) then
            self.finalCourse = norm360(num(item.leg.course))
        end
    end
    self.finalCourse = self.finalCourse or self.runwayCourse
end

function Builder:addBounds(x, y)
    local b = self.bounds
    b.minX = math.min(b.minX or x, x)
    b.maxX = math.max(b.maxX or x, x)
    b.minY = math.min(b.minY or y, y)
    b.maxY = math.max(b.maxY or y, y)
end

-- Vertical layout of the chart sections; returns chart height
--
-- The tape is fed from the top down: the paper moves down the tablet window, so the pen — the
-- aircraft — walks a page from its bottom edge upward. A page is therefore laid out in the order
-- it is met, not like the paper sheet it copies: the header (title and data) at the bottom edge,
-- then the radio aids, then the plan, and on an arrival the DME table, the profile and the speed
-- table above the aerodrome, at the page's far end.
--
-- The plan is the page a scheme is fitted into. An approach on its own is compact: an
-- aerodrome with its radio aids, the approach and the missed approach. A scheme that runs into
-- or out of a terminal procedure is a line off the aerodrome: the departure's SID and the
-- arrival's STAR reach the first / last route point, so cropping them to the approach page cuts
-- the far end of the scheme off (UUEE KOGO3K: 144 km = 3 700 px at 1:500 000). Those pages get
-- L.planMaxExtended; only a scheme longer than that is cropped, and it is cropped at its far
-- end, keeping the aerodrome on the page.
function Builder:layoutSections()
    local L = self.L
    local b = self.bounds
    local margin = L.marginKm
    local minY, maxY = b.minY - margin, b.maxY + margin
    local planH = (maxY - minY) * self.scale
    local longScheme = self.isDeparture or self.hasStar
    local planMax = longScheme and math.max(L.planMaxExtended or 0, L.planMax) or L.planMax
    if planH < L.planMin then
        local grow = (L.planMin - planH) / self.scale / 2
        minY, maxY = minY - grow, maxY + grow
        planH = L.planMin
    elseif planH > planMax then
        local span = planMax / self.scale
        if longScheme then
            maxY = minY + span
        else
            -- Keep the runway well inside, centred on the content otherwise
            local mid = (minY + maxY) / 2
            mid = math.max(mid, span / 2 - span * 0.35)
            mid = math.min(mid, -span / 2 + span * 0.35 + span)
            minY, maxY = mid - span / 2, mid + span / 2
            if minY > -8 then minY, maxY = -8, -8 + span end
            if maxY < 8 then minY, maxY = 8 - span, 8 end
        end
        planH = planMax
    end
    maxY = maxY + self.planExtend / self.scale
    planH = planH + self.planExtend

    local y = 0
    local sections = {}
    -- Title and data at the tape's start: the first thing the page shows when it is wound in
    sections.header = { y0 = y, y1 = y + L.headerHeight + self.header.titleHeight - 140 + self.header.notesHeight }
    y = sections.header.y1
    -- The radio aids table goes with the header: frequencies are read before the plan
    if #(self.radioAids or {}) > 0 then
        local rows = math.ceil(#self.radioAids / 2)
        sections.aids = { y0 = y, y1 = y + rows * L.aidRowHeight + 48 }
        y = sections.aids.y1
    end
    if #self.references > 0 then
        sections.references = { y0 = y, y1 = y + #self.references * 84 + 24 }
        y = sections.references.y1
    end
    sections.plan = { y0 = y, y1 = y + planH, x0 = 0, x1 = L.width }
    self.originY = y - minY * self.scale
    y = y + planH
    self.sections = sections
    -- Arrival: the approach itself after the aerodrome — DME table, profile (with the missed
    -- approach) and the speed table — where the tape meets them last, on reaching the runway
    local hasFinal = false
    for _, item in ipairs(self.legs) do
        if item.style == "final" then hasFinal = true end
    end
    if not self.isDeparture and hasFinal then
        sections.dme = { y0 = y, y1 = y + L.dmeHeight }
        y = sections.dme.y1
        local profileH = self.profile and self.profile.heightPx or L.profileHeight
        sections.profile = { y0 = y, y1 = y + profileH }
        y = sections.profile.y1
        sections.gs = { y0 = y, y1 = y + L.gsHeight }
        y = sections.gs.y1
    end
    return y
end

--------------------------------------------------------------------------------
-- Plan view
--------------------------------------------------------------------------------

local STYLE_PRIORITY = { final = 4, selected = 3, star = 2, transition = 2, missed = 1, hold = 1 }

function Builder:buildPaths()
    local paths = {}
    for _, item in ipairs(self.legs) do
        local pts = {}
        for _, p in ipairs(item.points) do
            local x, y = self:px(p)
            pts[#pts + 1] = { x = x, y = y }
        end
        if #pts >= 2 then
            local path = { points = pts, style = item.style, leg = item.leg, transition = item.transition,
                kind = item.leg.kind }
            -- Direction arrow at the middle of the path
            local total = 0
            for i = 1, #pts - 1 do
                total = total + math.sqrt((pts[i + 1].x - pts[i].x) ^ 2 + (pts[i + 1].y - pts[i].y) ^ 2)
            end
            path.lengthPx = total
            if total > 160 and item.style ~= "hold" then
                local target, run = total / 2, 0
                for i = 1, #pts - 1 do
                    local seg = math.sqrt((pts[i + 1].x - pts[i].x) ^ 2 + (pts[i + 1].y - pts[i].y) ^ 2)
                    if run + seg >= target and seg > 0 then
                        local t = (target - run) / seg
                        path.arrow = {
                            x = pts[i].x + (pts[i + 1].x - pts[i].x) * t,
                            y = pts[i].y + (pts[i + 1].y - pts[i].y) * t,
                            angle = math.deg(atan2(pts[i + 1].y - pts[i].y, pts[i + 1].x - pts[i].x)),
                        }
                        break
                    end
                    run = run + seg
                end
            end
            paths[#paths + 1] = path
        end
    end
    table.sort(paths, function(a, b) return (STYLE_PRIORITY[a.style] or 0) < (STYLE_PRIORITY[b.style] or 0) end)
    self.plan.paths = paths
    for _, path in ipairs(paths) do
        self.placer:addPolyline(path.points, path.style == "final" and 12 or 8)
    end
end

-- Runways as outlined rectangles (GEN 2.3-5): paved solid, unpaved open. Real width is under
-- 2 px at 1:500 000, so the width is a legible minimum; length is to scale. The procedure
-- runway gets a threshold bar at its landing (take-off) end and its designator.
M.RUNWAY_MIN_WIDTH = 11
local UNPAVED = { [3] = true, [4] = true, [5] = true, [12] = true, [13] = true, [14] = true }

function Builder:buildRunways()
    local runways = {}
    local selectedId = runwayLabel(self.runway, "en")
    for _, rw in ipairs(self.airport.runways or {}) do
        if validPoint({ lat = rw.lat1, lon = rw.lon1 }) and validPoint({ lat = rw.lat2, lon = rw.lon2 }) then
            local x1, y1 = self:px({ lat = rw.lat1, lon = rw.lon1 })
            local x2, y2 = self:px({ lat = rw.lat2, lon = rw.lon2 })
            local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
            if len > 1 then
                local widthPx = math.max(M.RUNWAY_MIN_WIDTH, (num(rw.width_m) or 45) / 1000 * self.scale)
                local ux, uy = (x2 - x1) / len, (y2 - y1) / len
                local px, py = -uy * widthPx / 2, ux * widthPx / 2
                local runway = {
                    x1 = x1, y1 = y1, x2 = x2, y2 = y2, width = widthPx, id1 = rw.id1, id2 = rw.id2,
                    corners = {
                        { x = x1 + px, y = y1 + py }, { x = x2 + px, y = y2 + py },
                        { x = x2 - px, y = y2 - py }, { x = x1 - px, y = y1 - py },
                    },
                    paved = not UNPAVED[num(rw.surfaceType) or 1],
                }
                -- Threshold bar across the procedure end of the runway
                local thrX, thrY, outX, outY
                if upper(rw.id1) == selectedId then
                    thrX, thrY, outX, outY = x1, y1, -ux, -uy
                elseif upper(rw.id2) == selectedId then
                    thrX, thrY, outX, outY = x2, y2, ux, uy
                end
                if thrX then
                    local half = widthPx * 1.2
                    runway.threshold = {
                        x1 = thrX - uy * half, y1 = thrY + ux * half,
                        x2 = thrX + uy * half, y2 = thrY - ux * half,
                    }
                    self.runwayTag = { x = thrX, y = thrY, outX = outX, outY = outY,
                        text = runwayLabel(self.runway, self.lang) }
                end
                runways[#runways + 1] = runway
                self.placer:addSegment(x1, y1, x2, y2, widthPx / 2 + 10)
            end
        end
    end
    self.plan.runways = runways
end

-- Landing aid box contents ("138°  110.3 IPT", "ILS DME"): course, frequency, ident.
-- Built before the page is laid out, because the radio aids table it feeds sizes the arrival
-- page's bottom block (the header and the table sit at the tape's start, see layoutSections).
function Builder:buildLandingAid()
    if self.isDeparture or not self.threshold or not self.finalCourse then return end
    local ident = upper(self.selection and self.selection.ident)
    local kind = ident:sub(1, 1)
    if kind ~= "I" and kind ~= "L" and kind ~= "B" then return end

    local S = self.S
    local navIdent = self.finalNavaid or ""
    local nav
    for _, n in ipairs(self.airport.navaids or {}) do
        if upper(n.id) == navIdent and (n.type == self.T.ILS or n.type == self.T.LOC) then nav = n end
    end
    local freq = nav and M.formatFrequency(nav, self.T) or ""
    local main = string.format("%03d° %s%s", round(self.finalCourse) % 360, freq ~= "" and (freq .. " ") or "",
        navIdent)
    local hasDme = self:findDme(navIdent) ~= nil
    self.landingAid = {
        caption = (kind == "L" and S.LOC or S.ILS) .. (hasDme and (" " .. S.DME) or ""),
        freq = freq,
        main = main,
        ident = navIdent,
    }
end

-- ILS/LOC course feather from the threshold back along the approach
function Builder:buildLocalizer()
    if not self.landingAid then return end

    local lengthKm = math.min(self.fafDistanceKm or 10, 12)
    local tx, ty = self:px(self.threshold)
    local a = math.rad(self.frame.screenAngle(self.finalCourse + 180))
    local ux, uy = math.cos(a), math.sin(a)
    local half = lengthKm * self.scale * 0.06
    local fx, fy = tx + ux * lengthKm * self.scale, ty + uy * lengthKm * self.scale
    self.plan.feather = {
        tip = { x = tx, y = ty },
        left = { x = fx - uy * half, y = fy + ux * half },
        right = { x = fx + uy * half, y = fy - ux * half },
        mid = { x = fx, y = fy },
    }

    -- Where the landing-aid data box sits on the plan
    self.landingAid.anchor = { x = (tx + fx) / 2, y = (ty + fy) / 2 }
end

-- Symbol radius, chart px (GEN 2.3 symbol sizes, ~3-4 mm on the 160 mm tablet window)
function Builder:symbolRadius(kind)
    if kind == "VOR" or kind == "VORDME" then return 56 end
    if kind == "RSBN" then return 64 end
    if kind == "LOM" or kind == "LMM" then return 34 end -- lens length across the course
    if kind == "NDB" then return 24 end
    if kind == "MKR" then return 30 end
    if kind == "DME" then return 24 end
    return 24
end

function Builder:buildNavaidSymbols()
    local out, groups = {}, {}
    local plan = self.sections.plan
    for _, group in ipairs(self.navaidGroups or {}) do
        local members = {}
        for _, item in ipairs(group.items) do
            local x, y = self:px(item.nav)
            if x > 0 and x < self.L.width and y > plan.y0 and y < plan.y1 then
                local r = self:symbolRadius(item.kind)
                local sym = { x = x, y = y, kind = item.kind, ident = item.ident, nav = item.nav, r = r,
                    priority = item.priority,
                    rotation = self.finalCourse and self.frame.screenAngle(self.finalCourse) or 90,
                    northAngle = self.frame.screenAngle(0), trueNorthAngle = self.frame.screenAngle(self.magvar) }
                out[#out + 1] = sym
                members[#members + 1] = sym
                self.placer:addRect(x - r, y - r, r * 2, r * 2)
            end
        end
        if #members > 0 then
            -- Anchor on the first (most important) member, clear of the whole cluster
            local a = members[1]
            local clear = a.r
            for _, m in ipairs(members) do
                clear = math.max(clear, math.sqrt((m.x - a.x) ^ 2 + (m.y - a.y) ^ 2) + m.r)
            end
            groups[#groups + 1] = { members = members, x = a.x, y = a.y, r = clear, priority = group.priority }
        end
    end
    self.plan.navaids = out
    self.plan.navaidGroups = groups
end

-- Locate the nearest crossing of a STAR with the paper edge without changing its scale.
function Builder:starBorder(x, y)
    local plan, best, distance = self.sections.plan
    for _, path in ipairs(self.plan.paths) do
        if path.style == "star" then
            for i = 1, #path.points - 1 do
                local a, b = path.points[i], path.points[i + 1]
                local dx, dy = b.x - a.x, b.y - a.y
                local function crossing(t)
                    if t < 0 or t > 1 then return end
                    local px, py = a.x + t * dx, a.y + t * dy
                    if px < -0.01 or px > self.L.width + 0.01 or py < plan.y0 - 0.01 or py > plan.y1 + 0.01 then return end
                    local d = (px - x)^2 + (py - y)^2
                    if not distance or d < distance then
                        best, distance = { x = px, y = py, angle = math.deg(atan2(y - py, x - px)) }, d
                    end
                end
                if dx ~= 0 then crossing(-a.x / dx); crossing((self.L.width - a.x) / dx) end
                if dy ~= 0 then crossing((plan.y0 - a.y) / dy); crossing((plan.y1 - a.y) / dy) end
            end
        end
    end
    return best
end

function Builder:buildFixSymbols()
    local out = {}
    for _, fix in ipairs(self.fixes) do
        -- Fixes on a navaid are shown by the navaid symbol
        local onNavaid = false
        for _, sym in ipairs(self.plan.navaids) do
            local x, y = self:px(fix.point)
            if (sym.x - x) ^ 2 + (sym.y - y) ^ 2 < 30 ^ 2 then onNavaid = true end
        end
        local x, y = self:px(fix.point)
        local plan = self.sections.plan
        local outside = x < 0 or x > self.L.width or y <= plan.y0 or y >= plan.y1
        local border = outside and fix.onStar and self:starBorder(x, y)
        local nearSide = x > -160 and x < self.L.width + 160 and y > plan.y0 and y < plan.y1
        if not outside or border or nearSide then
            local kind = fix.roles.FAF and "FAF" or "FIX"
            local r = 24
            if onNavaid then
                for _, group in ipairs(self.plan.navaidGroups) do
                    local distance = math.sqrt((group.x - x)^2 + (group.y - y)^2)
                    if distance < group.r then r = math.max(r, distance + group.r) end
                end
            end
            fix.x, fix.y, fix.r = x, y, r
            if border then
                fix.x, fix.y = border.x, border.y
                fix.offPlan, fix.border = true, border
            elseif outside then
                fix.x, fix.offPlan = x < 0 and 8 or self.L.width - 8, true
            end
            fix.symbol = not onNavaid and not fix.offPlan and kind or nil
            out[#out + 1] = fix
            if fix.symbol then
                self.placer:addRect(x - r, y - r, r * 2, r * 2)
            end
        end
    end
    self.plan.fixes = out
end

-- Fix label block: role, description, altitude
-- Role title as on the AIP: "FAP/FAF" on a precision approach, whose glide path starts there
function Builder:roleTitle(role)
    if role == "FAF" and self.precision then
        return self.S.FAP .. "/" .. self.S.FAF
    end
    return self.S[role]
end

-- "54 38 41N", "055 46 49E" (AIP)
local function dmsText(value, isLat)
    local a = math.abs(value)
    local d = math.floor(a)
    local m = math.floor((a - d) * 60)
    local sec = round(((a - d) * 60 - m) * 60)
    if sec == 60 then sec, m = 0, m + 1 end
    if m == 60 then m, d = 0, d + 1 end
    local hemi = isLat and (value < 0 and "S" or "N") or (value < 0 and "W" or "E")
    return string.format(isLat and "%02d %02d %02d%s" or "%03d %02d %02d%s", d, m, sec, hemi)
end

-- The procedure's VOR/DME (the one most of its fixes are ranged from), other than `except`
function Builder:procedureDme(except)
    local count, best, bestN = {}, nil, 0
    for _, f in ipairs(self.fixes or {}) do
        for _, id in ipairs({ f.arcNavaid or "", f.navaid or "" }) do
            if id ~= "" and id ~= except and self:findDme(id) then
                count[id] = (count[id] or 0) + 1
                if count[id] > bestN then best, bestN = id, count[id] end
            end
        end
    end
    return best and self:findDme(best)
end

-- Description lines under the role: the AIP gives the FAF its range from both DMEs and its
-- coordinates ("D9.2 IPT / D13.6 RG / 54 38 41N / 055 46 49E")
function Builder:fixInfoLines(fix)
    local out = {}
    local desc = fix.offPlan and fix.ident or self:describeFix(fix)
    if fix.onMissed and desc ~= fix.ident then out[#out + 1] = fix.ident end
    if desc ~= "" then out[#out + 1] = desc end
    if fix.roles.FAF then
        local dme = self:procedureDme(fix.navaid)
        if dme and not desc:find(" " .. upper(dme.id) .. "$") then
            out[#out + 1] = string.format("D%.1f %s", pointDistanceKm(dme, fix.point), upper(dme.id))
        end
    end
    return out
end

function Builder:fixLabelBlock(fix)
    local S, TX = self.S, M.TEXT
    local lines = {}
    local title = {}
    if fix.offPlan then
        lines[#lines + 1] = { text = self.S.offChart, size = TX.small, bold = true }
    end
    for _, role in ipairs({ "IAF", "IF", "FAF", "MAPt" }) do
        if fix.roles[role] then title[#title + 1] = self:roleTitle(role) end
    end
    -- AIP flag label: role bold, description italic over a rule, altitude bold
    if #title > 0 then
        lines[#lines + 1] = { text = table.concat(title, "/"), size = TX.medium, bold = true }
    end
    for i, text in ipairs(self:fixInfoLines(fix)) do
        -- Ranges italic, coordinates upright
        lines[#lines + 1] = { text = text, size = TX.small, italic = not text:match("^%d") }
    end
    -- Departure: the NVU counters over the fix while it counts along the first leg, up to its ППМ
    if self.legFrame and fix.point then
        local z, y = self:km(fix.point)
        local sKm = y + self.legFrame.s
        if sKm <= 0.05 then
            lines[#lines + 1] = { text = fmt(S.nvuZS, { z = string.format("%+.1f", nearZero(z)),
                s = string.format("%.1f", math.min(nearZero(sKm), 0)) }), size = TX.small }
        end
    end
    -- Arrival: the route ППМ the crew enters the aerodrome frame over carries that frame's
    -- course and Z/S — the numbers set on the free indicators before the switch to "Аэродр."
    -- Use the frame's precise course with its Z/S, rather than the rounded published ILS course.
    if self.aerodromeEntry and fix.point and
            pointDistanceKm(fix.point, self.aerodromeEntry) < 1.5 then
        local z, y = self:km(self.aerodromeEntry)
        lines[#lines + 1] = { text = fmt(S.aerodromeMK,
            { c = airdrome_planner.format_course(self.runwayCourse or self:landingCourse()) }), size = TX.small }
        lines[#lines + 1] = { text = fmt(S.aerodromeZS, {
            z = string.format("%+.1f", nearZero(z)),
            s = string.format("%.1f", nearZero(y)) }), size = TX.small }
    end
    local alt = fix.constraints and M.altitudeLines(fix.constraints, self.thrElevFt, self.lang) or {}
    if #alt > 0 and #lines > 0 then
        lines[#lines].rule = true
    end
    for i, text in ipairs(alt) do
        -- The qualifier ("и выше") is the regular weight, as on the AIP sheet
        local qualifier = i > 1 and (text == self.S.orAbove or text == self.S.orBelow)
        lines[#lines + 1] = { text = text, size = TX.small, bold = not qualifier }
    end
    local speed = M.speedText(fix.speed, self.lang)
    if speed then
        local metric, knots = speed:match("^(.-) (%([^()]+%))$")
        lines[#lines + 1] = { text = metric or speed, size = TX.small, bold = true }
        if knots then lines[#lines + 1] = { text = knots, size = TX.small, bold = true } end
    end
    local block = makeBlock(lines, self.measure, 4, "flag")
    -- Room for the flag staff on the side facing the fix
    block.w = block.w + M.FLAG_STAFF
    return block
end
M.FLAG_STAFF = 12

function Builder:buildReferences()
    self.references = {}
    for _, fix in ipairs(self.fixes) do
        if fix.roles.FAF then
            self.references[#self.references + 1] = {
                label = self:roleTitle("FAF") .. " " .. fix.ident,
                coordinates = dmsText(fix.point.lat, true) .. "  " .. dmsText(fix.point.lon, false),
            }
        end
    end
end

-- Callsign tag next to a navaid group on the plan ("RG", "P"); frequencies and Morse are in
-- the radio aids table, the plan around the aerodrome has no room for full data boxes
function Builder:navaidLabelBlock(group)
    local idents, seen = {}, {}
    for _, sym in ipairs(group.members) do
        if not seen[sym.ident] then
            seen[sym.ident] = true
            idents[#idents + 1] = sym.ident
        end
    end
    return makeBlock({ { text = table.concat(idents, "/"), size = M.TEXT.medium } }, self.measure, 2)
end

-- Radio aids table rows (AIP navaid data box contents): one row per navaid of the aerodrome.
-- Built before the page is laid out: on an arrival the table sits with the header at the tape's
-- start, so its height decides where the plan begins (layoutSections).
function Builder:buildRadioAids()
    local S = self.S
    local rows = {}
    local order = { ILS = 1, LOC = 1, VORDME = 2, VOR = 2, RSBN = 3, DME = 4, LOM = 5, LMM = 6, NDB = 7, MKR = 8 }
    if self.landingAid then
        rows[#rows + 1] = { kind = "ILS", caption = self.landingAid.caption, ident = self.landingAid.ident,
            freq = self.landingAid.freq or "", extra = string.format("%03d°", round(self.finalCourse) % 360),
            priority = 200 }
    end
    for _, item in ipairs(self.navaidItems or {}) do
        local freq = M.formatFrequency(item.nav, self.T)
        if item.kind == "RSBN" and freq ~= "" then freq = S.channel .. " " .. freq end
        rows[#rows + 1] = { kind = item.kind, caption = S[item.kind] or item.kind, ident = item.ident, freq = freq,
            morse = item.kind ~= "RSBN" and item.kind ~= "MKR" and morseText(item.ident) or nil,
            priority = item.priority }
    end
    table.sort(rows, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return (order[a.kind] or 9) < (order[b.kind] or 9)
    end)
    while #rows > M.MAX_RADIO_AIDS do table.remove(rows) end
    table.sort(rows, function(a, b)
        if (order[a.kind] or 9) ~= (order[b.kind] or 9) then return (order[a.kind] or 9) < (order[b.kind] or 9) end
        return a.ident < b.ident
    end)
    self.radioAids = rows
end
M.MAX_RADIO_AIDS = 10

-- Plan insets: north arrow, MSA ring, scale bar, in free corners
function Builder:placeInsets()
    local plan = self.sections.plan
    local S, TX = self.S, M.TEXT
    local pad = 30
    local corners = {
        function(w, h) return plan.x1 - pad - w, plan.y1 - pad - h end,
        function(w, h) return plan.x0 + pad, plan.y1 - pad - h end,
        function(w, h) return plan.x1 - pad - w, plan.y0 + pad end,
        function(w, h) return plan.x0 + pad, plan.y0 + pad end,
    }
    local function place(w, h, order)
        for _, index in ipairs(order) do
            local x, y = corners[index](w, h)
            local r = { x = x, y = y, w = w, h = h }
            if self.placer:fits(r) then
                self.placer:addRect(x, y, w, h)
                return r
            end
        end
        -- No free corner: nearest free spot to the preferred corner, scanning the plan edges inward
        local cx0, cy0 = corners[order[1]](w, h)
        local best, bestD
        for y = plan.y0 + pad, plan.y1 - pad - h, 48 do
            for x = plan.x0 + pad, plan.x1 - pad - w, 48 do
                local d = (x - cx0) ^ 2 + (y - cy0) ^ 2
                if (not bestD or d < bestD) and self.placer:fits({ x = x, y = y, w = w, h = h }) then
                    best, bestD = { x = x, y = y, w = w, h = h }, d
                end
            end
        end
        if best then
            self.placer:addRect(best.x, best.y, w, h)
            return best
        end
        -- Nowhere free: take the corner anyway, insets matter more than labels
        self.placer:addRect(cx0, cy0, w, h)
        return { x = cx0, y = cy0, w = w, h = h, forced = true }
    end

    -- Scale bar: 0..15 km ticks + "1:500 000"
    local barW = 20 * self.scale + 120
    self.plan.scaleBar = place(barW, 150, { 4, 3, 2, 1 })
    self.plan.scaleBar.kmPerTick = 5
    self.plan.scaleBar.pxPerKm = self.scale
    self.plan.scaleBar.label = S.scale
    self.plan.scaleBar.unit = S.km

    -- North arrows (true and magnetic) with the variation in degrees east
    local varEast = -self.magvar
    -- Room for both north labels across the arrows and the variation behind their common foot.
    local northDir = math.rad(self.frame.screenAngle(self.magvar / 2))
    local ndx, ndy = math.abs(math.cos(northDir)), math.abs(math.sin(northDir))
    self.plan.north = place(round(math.max(280, ndx * 320 + 130)), round(math.max(280, ndy * 320 + 130)),
        { 2, 1, 4, 3 })
    self.plan.north.magneticAngle = self.frame.screenAngle(0)
    self.plan.north.trueAngle = self.frame.screenAngle(self.magvar)
    self.plan.north.varText = string.format("%+d°", round(varEast))
    self.plan.north.trueLabel = S.trueNorth
    self.plan.north.magneticLabel = S.magneticNorth

    -- MSA (MSAAT/MSHAT) ring, AIP GEN 2.3-10
    if self.msa and not self.msa.estimated then
        local ring = string.format("%d (%d) %s", round(self.msa.altFt * M_PER_FT), round(self.msa.hgtM), self.S.m)
        local cap = makeBlock({
            { text = S.msa, size = TX.small },
            { text = fmt(S.msaRadius, { r = round(self.msa.radiusKm or 46) }), size = TX.small },
        }, self.measure, 4)
        local ringW = self.measure(ring, TX.small) + 60
        local d = math.max(ringW, 240)
        local w = math.max(d, cap.w)
        local h = d + cap.h + 10
        local r = place(w, h, { 1, 3, 2, 4 })
        self.plan.msa = { rect = r, ringText = ring, diameter = d, caption = cap }
    else
        local block = makeBlock({ { text = S.msa, size = TX.small },
            { text = S.unavailable, size = TX.small } }, self.measure, 8)
        self.plan.msaUnavailable = { block = block, rect = place(block.w, block.h, { 1, 3, 2, 4 }) }
    end
end

function Builder:placeLabels()
    local placer = self.placer
    local labels = {}
    self.plan.fixNotes = {}

    local function addLabel(block, anchorX, anchorY, clear, prefer, maxDistance, extra)
        -- Fix leaders keep 8 px off other symbols, so they cannot seem to point at another fix
        local rect = placer:place(anchorX, anchorY, block.w, block.h, clear, prefer, maxDistance,
            extra and extra.kind == "fix" and 8 or 0)
        local fix = extra and extra.fix
        if not rect and fix and (fix.selected or fix.onStar or fix.onMissed) then
            rect = placer:place(anchorX, anchorY, block.w, block.h, clear, prefer,
                math.max(self.L.width, placer.bounds.h), 8)
            if not rect then
                self.plan.fixNotes[#self.plan.fixNotes + 1] = { fix = fix, block = block }
                block = makeBlock({ { text = fix.ident, size = M.TEXT.small } }, self.measure, 4, "flag")
                block.w = block.w + M.FLAG_STAFF
                rect = placer:place(anchorX, anchorY, block.w, block.h, clear, prefer,
                    math.max(self.L.width, placer.bounds.h), 8)
            end
        end
        if rect then
            local label = { block = block, rect = rect, anchor = { x = anchorX, y = anchorY }, leader = rect.leader }
            for k, v in pairs(extra or {}) do label[k] = v end
            labels[#labels + 1] = label
            return label
        end
        if os.getenv and os.getenv("PA3_CHART_DEBUG") then
            io.stderr:write("PA-3 chart: dropped ", tostring(extra and extra.kind), " label '",
                block.lines[1] and block.lines[1].text or "", "' at ", round(anchorX), ",", round(anchorY), "\n")
        end
        return nil
    end

    -- 1. Final course, large, beside the final between IF and FAF
    for _, path in ipairs(self.plan.paths) do
        if path.style == "final" and path.lengthPx > 120 and num(path.leg.course) then
            local mid = path.points[math.max(1, math.floor(#path.points / 2))]
            local a = path.points[1]
            local b = path.points[#path.points]
            local angle = math.deg(atan2(b.y - a.y, b.x - a.x))
            local block = makeBlock({ { text = string.format("%03d°", round(num(path.leg.course)) % 360),
                size = M.TEXT.large } }, self.measure, 4)
            if addLabel(block, mid.x, mid.y, 18, angle + 90, 140, { kind = "course" }) then
                break
            end
        end
    end

    -- Procedure runway designator beside its threshold
    if self.runwayTag then
        local tag = self.runwayTag
        local block = makeBlock({ { text = tag.text, size = M.TEXT.medium } }, self.measure, 2)
        local along = math.deg(atan2(-tag.outY, -tag.outX))
        if not addLabel(block, tag.x, tag.y, M.RUNWAY_MIN_WIDTH, along + 90, 200, { kind = "runway" }) then
            addLabel(block, tag.x, tag.y, M.RUNWAY_MIN_WIDTH, along - 90, 200, { kind = "runway" })
        end
    end

    -- 3. Fixes, the landing aid box and navaid tags by importance; insets go in once the key
    -- labels are placed. The landing aid box follows the fixes: it can stand off on a leader,
    -- the FAF and IF labels cannot.
    local queue = {}
    for _, fix in ipairs(self.plan.fixes) do
        local p = 10
        if fix.roles.FAF then p = 100 elseif fix.roles.MAPt then p = 98 elseif fix.roles.IF then p = 95
        elseif fix.roles.IAF and fix.selected then p = 90 elseif fix.roles.IAF then p = 85
        elseif fix.onMissed then p = 84
        elseif fix.onStar then p = 82 -- the STAR's fixes are flown, and carry altitudes
        elseif fix.selected then p = 40 end
        fix.labelPriority = p
        queue[#queue + 1] = { priority = p, fix = fix, x = fix.x, y = fix.y }
    end
    if self.landingAid then
        queue[#queue + 1] = { priority = 92, landingAid = self.landingAid, x = 0, y = 0 }
    end
    for _, path in ipairs(self.plan.paths) do
        local speed = path.style == "missed" and M.speedText(path.leg.constraints, self.lang)
        if speed then
            local p = path.arrow or path.points[math.ceil(#path.points / 2)]
            queue[#queue + 1] = { priority = 94, speed = speed, x = p.x, y = p.y }
        end
    end
    for _, group in ipairs(self.plan.navaidGroups) do
        queue[#queue + 1] = { priority = group.priority, group = group, x = group.x, y = group.y }
    end
    -- Ties in a fixed order (top to bottom, then left to right) so the layout is repeatable
    table.sort(queue, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        if a.y ~= b.y then return a.y > b.y end
        return a.x < b.x
    end)

    -- After the FAF and IF: the insets (they need corners), the landing aid box and the IAFs,
    -- then the text along the procedure, then navaid tags. A SID has no IAFs: its fixes (and
    -- their altitude constraints) go before the leg tracks.
    local insetsPlaced, linesPlaced = false, false
    local linesBelow = self.isDeparture and 40 or 80
    for _, entry in ipairs(queue) do
        if not insetsPlaced and entry.priority < 95 then
            self:placeInsets()
            insetsPlaced = true
        end
        if not linesPlaced and entry.priority < linesBelow then
            self:placeLineLabels()
            linesPlaced = true
        end
        if entry.fix then
            local fix = entry.fix
            local block = self:fixLabelBlock(fix)
            if #block.lines > 0 then
                addLabel(block, fix.x, fix.y, fix.r, nil,
                    (fix.labelPriority >= 70 or (self.isDeparture and fix.selected)) and 800 or 140,
                    { kind = "fix", fix = fix })
            end
        elseif entry.speed then
            local metric, knots = entry.speed:match("^(.-) (%([^()]+%))$")
            addLabel(makeBlock({ { text = metric, size = M.TEXT.small, bold = true },
                { text = knots, size = M.TEXT.small, bold = true } }, self.measure, 6),
                entry.x, entry.y, 18, nil, 800, { kind = "speed" })
        elseif entry.landingAid then
            local aid = entry.landingAid
            -- AIP data box: course, frequency and ident over the Morse, all centred, tight
            local block = makeBlock({ { text = aid.main, size = M.TEXT.medium, align = "center" },
                { text = morseText(aid.ident), size = M.TEXT.small, font = "morse", align = "center" } },
                self.measure, 10, "box")
            block.caption = aid.caption
            block.captionSize = 48
            block.h = block.h + block.captionSize * 0.4
            addLabel(block, aid.anchor.x, aid.anchor.y, 30, nil, 600, { kind = "landingAid" })
        else
            local group = entry.group
            local block = self:navaidLabelBlock(group)
            addLabel(block, group.x, group.y, group.r, nil, group.priority >= 60 and 200 or 80,
                { kind = "navaid", nav = group })
        end
    end
    if not insetsPlaced then
        self:placeInsets()
    end
    if not linesPlaced then
        self:placeLineLabels()
    end

    self.plan.labels = labels
end

-- Text written along the procedure: DME arcs, leg tracks and distances, holding courses.
-- Placed after the fix labels, before the navaid tags.
function Builder:placeLineLabels()
    -- DME arc labels, once per DME and radius, outside one of its arcs (longest first)
    local arcs, arcKeys = {}, {}
    for _, path in ipairs(self.plan.paths) do
        local flags = path.leg.geometry and path.leg.geometry.flags or {}
        if path.kind == "arc" and flags.arcCenter then
            local radius = num(flags.arcRadiusNm) or num(path.leg.raw and path.leg.raw.rho)
            local navaid = upper(flags.arcNavaid or path.leg.navaid)
            local key = navaid .. "|" .. tostring(radius and round(radius * 10) or "")
            if not arcs[key] then
                arcs[key] = { radiusNm = radius, navaid = navaid, center = flags.arcCenter, paths = {} }
                arcKeys[#arcKeys + 1] = key
            end
            table.insert(arcs[key].paths, path)
        end
    end
    table.sort(arcKeys)
    -- The AIP names the DME only when arcs are flown round more than one
    local arcNavaids, distinct = {}, 0
    for _, key in ipairs(arcKeys) do
        if not arcNavaids[arcs[key].navaid] then
            arcNavaids[arcs[key].navaid] = true
            distinct = distinct + 1
        end
    end
    -- Text bent along the arc as on the AIP sheet ("ДУГА ДМЕ 23.0"), outside it first
    for _, key in ipairs(arcKeys) do
        local arc = arcs[key]
        table.sort(arc.paths, function(a, b) return a.lengthPx > b.lengthPx end)
        local km = arc.radiusNm and arc.radiusNm * KM_PER_NM
        local text = fmt(self.S.dmeArc, { r = km and string.format("%.1f", km) or "" })
        if distinct > 1 then text = text .. " " .. arc.navaid end
        local cx, cy = self:px({ lat = num(arc.center.lat), lon = num(arc.center.lon) })
        local placed = false
        for _, path in ipairs(arc.paths) do
            -- Circle through the arc's ends and middle (the drawn geometry, whatever the record says)
            local pts = path.points
            local p1, p2, p3 = pts[1], pts[math.floor((#pts + 1) / 2)], pts[#pts]
            local d = 2 * (p1.x * (p2.y - p3.y) + p2.x * (p3.y - p1.y) + p3.x * (p1.y - p2.y))
            if math.abs(d) > 1e-6 then
                local s1, s2, s3 = p1.x ^ 2 + p1.y ^ 2, p2.x ^ 2 + p2.y ^ 2, p3.x ^ 2 + p3.y ^ 2
                cx = (s1 * (p2.y - p3.y) + s2 * (p3.y - p1.y) + s3 * (p1.y - p2.y)) / d
                cy = (s1 * (p3.x - p2.x) + s2 * (p1.x - p3.x) + s3 * (p2.x - p1.x)) / d
            end
            for _, frac in ipairs({ 0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74, 0.18, 0.82 }) do
                local i = math.max(1, math.min(#path.points, math.floor(#path.points * frac) + 1))
                local p = path.points[i]
                if self:placeAlongArc(text, M.TEXT.small, cx, cy, p, 1) or
                    self:placeAlongArc(text, M.TEXT.small, cx, cy, p, -1) then
                    placed = true
                    break
                end
            end
            if placed then break end
        end
    end

    -- Holds by fix, so a leg flown into a hold on its inbound course leaves the course to the hold
    local holdAt = {}
    for _, path in ipairs(self.plan.paths) do
        if path.style == "hold" and num(path.leg.course) and #path.points > 0 then
            holdAt[#holdAt + 1] = { p = path.points[1], course = num(path.leg.course) }
        end
    end
    local function intoHold(path, course)
        local e = path.points[#path.points]
        for _, h in ipairs(holdAt) do
            local d = math.abs((course - h.course + 180) % 360 - 180)
            if (e.x - h.p.x) ^ 2 + (e.y - h.p.y) ^ 2 < 30 ^ 2 and d < 3 then return true end
        end
        return false
    end

    -- Track and distance along straight legs long enough to carry them. A departure's TF legs
    -- have no coded course: their magnetic track comes from the fixes, as a steering aid for
    -- flying the SID while the NVU counts along the first route leg.
    for _, path in ipairs(self.plan.paths) do
        local course = num(path.leg.course)
        if not course and self.isDeparture and upper(path.leg.pathTerminator) == "TF" then
            local pts = legPoints(path.leg)
            if #pts >= 2 then course = bearingDistance(pts[1], pts[#pts], self.magvar) end
        end
        if path.kind == "leg" and path.style ~= "final" and path.style ~= "hold" and course and
            path.lengthPx > 8 * self.scale and not intoHold(path, course) then
            local a, b = path.points[1], path.points[#path.points]
            local angle = math.deg(atan2(b.y - a.y, b.x - a.x))
            local km = path.lengthPx / self.scale
            -- Track on one side of the leg, distance on the other, as on the AIP sheet
            local track = string.format("%03d°", round(course) % 360)
            local dist = string.format("%.1f", km)
            for _, frac in ipairs({ 0.5, 0.35, 0.65, 0.25, 0.75 }) do
                local x, y = a.x + (b.x - a.x) * frac, a.y + (b.y - a.y) * frac
                local placed = false
                for _, side in ipairs({ 90, -90 }) do
                    if self:placeAlongLine(track, M.TEXT.small, true, x, y, angle, angle + side) then
                        self:placeAlongLine(dist, M.TEXT.small, false, x, y, angle, angle - side)
                        placed = true
                        break
                    end
                end
                if placed then break end
            end
        end
    end

    -- Holding: inbound and outbound tracks beside the racetrack's straight sides
    for _, path in ipairs(self.plan.paths) do
        local course = num(path.leg.course)
        -- A course taken from the drawn track is true; the label is magnetic
        if course and path.leg.flags and path.leg.flags.courseDerived then course = course + self.magvar end
        if path.style == "hold" and course and #path.points >= 4 then
            self:labelHold(path, course)
        end
    end

end

-- Text along a line through (x, y) running at lineAngle, pushed off it towards `side` (screen
-- degrees) by half its height plus clearance. Kept upright. Returns true when placed.
function Builder:placeAlongLine(text, size, bold, x, y, lineAngle, side, extraOffset)
    local w = self.measure(text, size) * (bold and BOLD_WIDTH or 1) + 8
    local h = size * 1.05
    local s = math.rad(side)
    -- Component of the push across the line, so slanted pushes keep the same clearance
    local la = math.rad(lineAngle)
    local nx, ny = -math.sin(la), math.cos(la)
    if nx * math.cos(s) + ny * math.sin(s) < 0 then nx, ny = -nx, -ny end
    local off = h / 2 + 22 + (extraOffset or 0)
    local cx, cy = x + nx * off, y + ny * off
    local angle = lineAngle % 360
    if angle > 90 and angle <= 270 then angle = angle - 180 end
    if not self.placer:placeAlong(cx, cy, angle, w, h) then
        if os.getenv and os.getenv("PA3_CHART_DEBUG") then
            io.stderr:write(string.format("PA-3 chart: no room along line for '%s' at %d,%d\n", text, cx, cy))
        end
        return false
    end
    local list = self.plan.alongLabels or {}
    self.plan.alongLabels = list
    -- Baseline centre: the box centre less a third of the height, across the text
    local a = math.rad(angle)
    list[#list + 1] = { x = cx + math.sin(a) * h * 0.32, y = cy - math.cos(a) * h * 0.32, angle = angle,
        text = text, size = size, bold = bold }
    return true
end

-- Text bent along a circle about (cx, cy), centred on the polar angle of point p, outside the
-- circle (side 1) or inside it (side -1); glyphs are laid one by one, kept upright.
function Builder:placeAlongArc(text, size, cx, cy, p, side)
    local R = math.sqrt((p.x - cx) ^ 2 + (p.y - cy) ^ 2)
    local h = size * 1.05
    local rText = R + side * (h / 2 + 22)
    if rText < h * 2 then return false end
    local phi0 = atan2(p.y - cy, p.x - cx)
    -- Glyph tops point away from the centre when that is upward on the chart, else towards it
    local upOut = math.sin(phi0) >= 0
    local rBase = rText + (upOut and -1 or 1) * h * 0.32
    local glyphs, total = {}, 0
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local cw = self.measure(ch, size)
        glyphs[#glyphs + 1] = { ch = ch, w = cw, at = total }
        total = total + cw
    end
    local span = total / rBase
    if span > math.pi * 0.9 then return false end
    -- Upright text reads clockwise round the centre when the tops point outward
    local dir = upOut and -1 or 1
    -- Reserve squares along the text's centre line
    local tiles = {}
    local n = math.max(1, math.ceil(total / (h * 0.8)))
    for k = 0, n - 1 do
        local t = n == 1 and 0.5 or k / (n - 1)
        local a = phi0 + dir * (t - 0.5) * (span - h / rText)
        local r = { x = cx + rText * math.cos(a) - h / 2, y = cy + rText * math.sin(a) - h / 2, w = h, h = h }
        if not self.placer:fits(r) then return false end
        tiles[#tiles + 1] = r
    end
    for _, r in ipairs(tiles) do self.placer:addRect(r.x, r.y, r.w, r.h) end
    local out = {}
    for _, g in ipairs(glyphs) do
        local a = phi0 + dir * ((g.at + g.w / 2) / rBase - span / 2)
        local up = upOut and a or a + math.pi
        out[#out + 1] = { x = cx + rBase * math.cos(a), y = cy + rBase * math.sin(a), ch = g.ch,
            angle = math.deg(up) - 90 }
    end
    local list = self.plan.alongLabels or {}
    self.plan.alongLabels = list
    list[#list + 1] = { glyphs = out, size = size, text = text }
    return true
end

-- Hold racetrack: inbound course along the side through the fix, outbound along the other
function Builder:labelHold(path, course)
    local pts = path.points
    local a = math.rad(self.frame.screenAngle(course))
    local ux, uy = math.cos(a), math.sin(a)
    local nx, ny = -uy, ux
    local fix = pts[1]
    local nFix = fix.x * nx + fix.y * ny
    local far, minU, maxU = nFix, math.huge, -math.huge
    for _, p in ipairs(pts) do
        local n = p.x * nx + p.y * ny
        if math.abs(n - nFix) > math.abs(far - nFix) then far = n end
        local u = p.x * ux + p.y * uy
        minU, maxU = math.min(minU, u), math.max(maxU, u)
    end
    if math.abs(far - nFix) < 20 then return end
    local side = far > nFix and 1 or -1
    local lineAngle = math.deg(a)
    local outwardIn = math.deg(atan2(-ny * side, -nx * side))
    local outwardOut = math.deg(atan2(ny * side, nx * side))
    -- Straight sides run between the turns: try along their middle half
    local function try(text, bold, n, outward)
        for _, frac in ipairs({ 0.5, 0.35, 0.65 }) do
            local u = minU + (maxU - minU) * frac
            if self:placeAlongLine(text, M.TEXT.small, bold, ux * u + nx * n, uy * u + ny * n, lineAngle, outward) then
                return
            end
        end
    end
    try(string.format("%03d°", round(course) % 360), true, nFix, outwardIn)
    try(string.format("%03d°", round(course + 180) % 360), false, far, outwardOut)
end

-- Latitude/longitude ticks on the plan frame every 10', labelled "54-40" where room allows
function Builder:buildGraticuleTicks()
    local plan = self.sections.plan
    local W = self.L.width
    local frame = self.frame
    local function geo(x, y)
        return frame.fromKm((x - self.axisX) / self.scale, (y - self.originY) / self.scale)
    end
    -- Screen directions of a parallel (east) and a meridian (north)
    local east = math.rad(frame.screenAngle(90 + self.magvar))
    local north = math.rad(frame.screenAngle(self.magvar))
    local edges = {
        { x0 = 0, y0 = plan.y0, x1 = W, y1 = plan.y0, inX = 0, inY = 1 },
        { x0 = 0, y0 = plan.y1, x1 = W, y1 = plan.y1, inX = 0, inY = -1 },
        { x0 = 0, y0 = plan.y0, x1 = 0, y1 = plan.y1, inX = 1, inY = 0 },
        { x0 = W, y0 = plan.y0, x1 = W, y1 = plan.y1, inX = -1, inY = 0 },
    }
    local ticks = {}
    local STEP = 10 -- minutes
    local function label(value, isLat)
        local deg = math.floor(math.abs(value) + 1e-9)
        local min = round((math.abs(value) - deg) * 60) % 60
        local hemi = ""
        if value < 0 then hemi = isLat and "S" or "W" end
        return string.format("%d-%02d%s", deg, min, hemi)
    end
    for _, e in ipairs(edges) do
        local len = math.sqrt((e.x1 - e.x0) ^ 2 + (e.y1 - e.y0) ^ 2)
        local n = math.floor(len / 4)
        local prevLat, prevLon
        for i = 0, n do
            local t = i / n
            local x, y = e.x0 + (e.x1 - e.x0) * t, e.y0 + (e.y1 - e.y0) * t
            local lat, lon = geo(x, y)
            local cLat, cLon = math.floor(lat * 60 / STEP), math.floor(lon * 60 / STEP)
            for _, which in ipairs({ "lat", "lon" }) do
                local cur, prev = which == "lat" and cLat or cLon, which == "lat" and prevLat or prevLon
                if prev and cur ~= prev then
                    local value = math.max(cur, prev) * STEP / 60
                    -- The tick runs along its graticule line, into the plan
                    local d = which == "lat" and east or north
                    local dx, dy = math.cos(d), math.sin(d)
                    if dx * e.inX + dy * e.inY < 0 then dx, dy = -dx, -dy end
                    -- Skip lines almost parallel to this edge
                    if dx * e.inX + dy * e.inY > 0.25 then
                        ticks[#ticks + 1] = { x = x, y = y, dx = dx, dy = dy, isLat = which == "lat",
                            text = label(value, which == "lat"), inX = e.inX, inY = e.inY,
                            perp = dx * e.inX + dy * e.inY }
                    end
                end
            end
            prevLat, prevLon = cLat, cLon
        end
    end
    -- Labels beside the tick, inside the frame, where the plan is free; on each edge only the
    -- lines meeting it squarely are labelled (on a turned chart both families cross every edge)
    local size = M.TEXT.small
    for _, tk in ipairs(ticks) do
        tk.x2, tk.y2 = tk.x + tk.dx * 34, tk.y + tk.dy * 34
    end
    for _, tk in ipairs(ticks) do
        if tk.perp >= 0.7 then
            local w = self.measure(tk.text, size) + 8
            local h = size * 1.05
            local candidates
            if tk.inY ~= 0 then
                -- Top or bottom edge: label right or left of the tick, against the frame
                local y = tk.inY > 0 and tk.y + 10 or tk.y - 10 - h
                candidates = { { x = tk.x + 12, y = y }, { x = tk.x - 12 - w, y = y } }
            else
                local x = tk.inX > 0 and tk.x + 10 or tk.x - 10 - w
                candidates = { { x = x, y = tk.y + 12 }, { x = x, y = tk.y - 12 - h } }
            end
            for _, c in ipairs(candidates) do
                local r = { x = c.x, y = c.y, w = w, h = h }
                if self.placer:fits(r) then
                    self.placer:addRect(r.x, r.y, r.w, r.h)
                    tk.label = { x = r.x + 4, y = r.y + h * 0.22 }
                    break
                end
            end
        end
        end
    self.plan.graticule = ticks
end

--------------------------------------------------------------------------------
-- Profile, DME table, GS table (arrival)
--------------------------------------------------------------------------------

-- Glide path altitude (ft) at a distance from the threshold
local function gpAltitudeFt(distKm, thrFt, gp)
    return thrFt + TCH_FT + distKm * 1000 * math.tan(math.rad(gp)) * FT_PER_M
end

-- PANS-OPS intermediate segment: descent at no more than 5.2 %, then level for 2.8 km (1.5 NM)
-- before the next fix where that gradient allows it; the AIP profile draws it so
local MAX_DESCENT_GRADIENT = 0.052
local LEVEL_BEFORE_FIX_KM = 2.8
-- Fix altitude on the profile: the plan's AIP lines, then the height above the threshold
function Builder:profileAltitudeLines(constraints)
    local lines = M.altitudeLines(constraints, self.thrElevFt, self.lang)
    local ft = num(constraints and constraints.altitude1)
    local raw = upper(constraints and constraints.altitude1Raw)
    if raw:match("^FL%d+$") then ft = tonumber(raw:sub(3)) * 100 end
    if #lines > 0 and ft and self.thrElevFt then
        lines[#lines + 1] = string.format("%s %s %s", self.S.hgt, heightText(ft, self.thrElevFt), self.S.m)
    end
    return lines
end

-- Fix column label: role bold, ranges italic over a rule, altitude bold, height
function Builder:profileFixBlock(fp)
    local TX = M.TEXT
    local lines = { { text = fp.label, size = TX.medium, bold = true, align = "center" } }
    for _, d in ipairs(fp.descLines) do
        lines[#lines + 1] = { text = d, size = TX.small, italic = true, align = "center" }
    end
    local alt = fp.constraints and self:profileAltitudeLines(fp.constraints) or {}
    if #alt > 0 then lines[#lines].rule = true end
    for i, text in ipairs(alt) do
        local plain = i > 1 and (text == self.S.orAbove or text == self.S.orBelow or text:find(self.S.hgt, 1, true) == 1)
        lines[#lines + 1] = { text = text, size = TX.small, bold = not plain, align = "center" }
    end
    return makeBlock(lines, self.measure, 6)
end

-- Missed approach description from the CIFP legs, worded as on the AIP sheet:
-- "Climb on track 138° to D10.0 RG, turn LEFT to VOR/DME RG, then proceed on R291° RG to
-- D23.0 RG climbing to at least 914 m (3000')."
function Builder:missedApproachText()
    local S = self.S
    local navKinds = {}
    -- Items are sorted by importance: a VOR/DME wins over an RSBN of the same callsign
    for _, item in ipairs(self.navaidItems or {}) do navKinds[item.ident] = navKinds[item.ident] or item.kind end
    local function fixText(leg)
        local ident = upper(leg.fix)
        local raw = leg.raw or {}
        local nav = upper(leg.navaid)
        if isCodedFix(ident) and nav ~= "" and num(raw.rho) then
            return string.format("D%.1f %s", num(raw.rho) * KM_PER_NM, nav)
        end
        local kind = navKinds[ident]
        return kind and S[kind] and (S[kind] .. " " .. ident) or ident
    end
    local function altText(c)
        local ft = num(c and c.altitude1)
        local raw = upper(c and c.altitude1Raw)
        local text
        if raw:match("^FL%d+$") then
            text = M.formatAltitude(tonumber(raw:sub(3)) * 100, self.lang, raw)
        elseif ft and ft > 0 then
            text = M.formatAltitude(ft, self.lang)
        else
            return nil
        end
        local desc = upper(c.altitudeDescriptor)
        if desc == "+" then return fmt(S.maAtLeast, { a = text }) end
        if desc == "-" then return fmt(S.maAtMost, { a = text }) end
        return text
    end

    local clauses = {}
    for _, leg in ipairs(self.missedLegs or {}) do
        local pt = upper(leg.pathTerminator)
        if leg.kind == "hold" or pt:match("^H") then break end
        local raw = leg.raw or {}
        local course = num(leg.course)
        local nav = upper(leg.navaid)
        local c = { turn = upper(leg.turn) }
        local alt = altText(leg.constraints)
        local path = course and fmt(pt:sub(1, 1) == "V" and S.maHeading or S.maTrack,
            { c = string.format("%03d", round(course) % 360) })
        if pt == "CA" or pt == "VA" or pt == "FA" then
            c.path = path
            c.target = alt and fmt(S.maToAltitude, { x = alt })
            alt = nil
        elseif pt == "CD" or pt == "VD" or pt == "FD" then
            c.path = path
            local d = num(leg.distance)
            if d and nav ~= "" then c.target = fmt(S.maToLimit, { x = string.format("D%.1f %s", d * KM_PER_NM, nav) }) end
        elseif pt == "CF" then
            local theta = num(raw.theta)
            if course and theta and nav ~= "" and math.abs((course - theta + 540) % 360 - 180) < 3 then
                c.path = fmt(S.maRadial, { r = string.format("%03d", round(theta) % 360), id = nav })
            elseif course then
                c.path = path
            end
            c.target = fmt(S.maToFix, { x = fixText(leg) })
        elseif pt == "CI" or pt == "VI" or pt == "CR" or pt == "VR" or pt == "VM" or pt == "FM" then
            c.path = path
        elseif upper(leg.fix) ~= "" and not isRunwayFix(leg.fix) then
            c.target = fmt(S.maToFix, { x = fixText(leg) })
        end
        c.alt = alt and fmt(S.maClimbing, { a = alt })
        c.speed = M.speedText(leg.constraints, self.lang)
        if c.path or c.target or c.alt or c.speed then clauses[#clauses + 1] = c end
    end
    if #clauses == 0 then return nil end

    local out = {}
    for i, c in ipairs(clauses) do
        local parts = {}
        if i == 1 then
            parts[1] = S.maClimb .. ((c.turn == "L" or c.turn == "R") and "," or "")
        elseif i == #clauses and i > 2 and c.turn ~= "L" and c.turn ~= "R" then
            parts[1] = S.maThen
        end
        if c.turn == "L" then parts[#parts + 1] = S.maTurnL end
        if c.turn == "R" then parts[#parts + 1] = S.maTurnR end
        parts[#parts + 1] = c.path
        parts[#parts + 1] = c.target
        parts[#parts + 1] = c.alt
        if c.speed then parts[#parts + 1] = "[" .. c.speed .. "]" end
        out[#out + 1] = table.concat(parts, " ")
    end
    return table.concat(out, ", ") .. "."
end

-- Greedy word wrap to a pixel width
local function wrapText(text, size, widthPx, measure)
    local lines, current = {}, nil
    for word in text:gmatch("%S+") do
        local candidate = current and (current .. " " .. word) or word
        if current and measure(candidate, size) > widthPx then
            lines[#lines + 1] = current
            current = word
        else
            current = candidate
        end
    end
    if current then lines[#lines + 1] = current end
    return lines
end

function Builder:buildProfile()
    if self.isDeparture or not self.threshold then return end
    local S = self.S
    local TX = M.TEXT

    -- Distances to the threshold along the final legs, walking backwards
    local finals = {}
    for _, item in ipairs(self.legs) do
        if item.style == "final" then finals[#finals + 1] = item end
    end
    if #finals == 0 then return end

    local points = {}
    -- A MAPt before the threshold ends the last final leg (NDB P, MD14R)
    local lastItem = finals[#finals]
    if upper(lastItem.leg.fix) ~= "" and not isRunwayFix(lastItem.leg.fix) then
        local pt = lastItem.points[#lastItem.points]
        points[1] = { ident = upper(lastItem.leg.fix), role = lastItem.leg.role,
            distKm = pointDistanceKm(self.threshold, pt), constraints = lastItem.leg.constraints,
            navaid = upper(lastItem.leg.navaid), point = pt }
    end
    local dist = 0
    local prev = self.threshold
    for i = #finals, 1, -1 do
        local item = finals[i]
        local pts = item.points
        local leg = item.leg
        -- The leg's own path, from its end back to its start (an IF is a point, not a path)
        if leg.kind ~= "initial_fix" then
            for j = #pts, 1, -1 do
                dist = dist + pointDistanceKm(prev, pts[j])
                prev = pts[j]
            end
        end
        local startLeg = finals[i - 1]
        if startLeg then
            local fixLeg = startLeg.leg
            if not isRunwayFix(fixLeg.fix) then
                points[#points + 1] = { ident = upper(fixLeg.fix), role = fixLeg.role, distKm = dist,
                    constraints = fixLeg.constraints, navaid = upper(fixLeg.navaid),
                    point = startLeg.points[#startLeg.points] }
            end
        end
        if leg.kind == "initial_fix" and not isRunwayFix(leg.fix) then
            -- IF at the start of the final segment
            local exists = false
            for _, p in ipairs(points) do if p.ident == upper(leg.fix) then exists = true end end
            if not exists then
                points[#points + 1] = { ident = upper(leg.fix), role = leg.role, distKm = dist,
                    constraints = leg.constraints, navaid = upper(leg.navaid), point = pts[1] }
            end
        end
    end
    table.sort(points, function(a, b) return a.distKm > b.distKm end)
    if #points == 0 then return end

    local gp
    for _, item in ipairs(finals) do
        local va = num(item.leg.constraints and item.leg.constraints.verticalAngle)
        if va and va ~= 0 then
            -- CIFP stores the angle in tenths (-30 = 3.0 deg)
            gp = math.abs(va) >= 10 and math.abs(va) / 10 or math.abs(va)
        end
    end
    local gpAssumed = gp == nil
    gp = gp or 3.0
    self.gpAngle = gp

    local thrFt = self.thrElevFt or 0
    local identKind = upper(self.selection and self.selection.ident):sub(1, 1)
    local precision = identKind == "I" or identKind == "P"

    -- Use a station's position when available; an ILS ident alone does not establish a DME datum.
    local finalDme = self.finalNavaid and self:findDme(self.finalNavaid) or nil
    local dmeLabel, dmeOffsetKm = S.distThr, 0
    if finalDme then
        local along, cross = self:finalOffset(finalDme)
        if along and cross < 1.0 then
            dmeLabel, dmeOffsetKm = fmt(S.dmeRow, { id = upper(finalDme.id) }), -along
        end
    end
    local function rangeText(p)
        return self:finalRangeText(p.point)
    end

    -- The second range on the AIP fix label: from the procedure's VOR/DME ("D13.6 RG")
    local dme = self:procedureDme(self.finalNavaid)
    for _, p in ipairs(points) do
        p.altFt = num(p.constraints and p.constraints.altitude1)
        p.label = (p.role and self:roleTitle(p.role)) or p.ident
        p.descLines = { rangeText(p) }
        if dme and p.point then
            p.descLines[#p.descLines + 1] = string.format("D%.1f %s", pointDistanceKm(dme, p.point), upper(dme.id))
        end
        if p.role == "FAF" then self.fafDistanceKm = p.distKm end
        p.block = self:profileFixBlock(p)
    end

    -- Navaids on the extended centreline: locators and markers as a fan (GEN 2.3-10), VOR/DME
    -- and other aids as a staff with a foot triangle, as the AIP profile shows VORDME RG
    local startKm = math.ceil(points[1].distKm + 1.5)
    local navaids = {}
    local farthestPast = 0
    for _, item in ipairs(self.navaidItems or {}) do
        local along, cross = self:finalOffset(item.nav)
        if along and cross < 1.0 and along > -8 and along < startKm - 0.5 then
            local fan = item.kind == "LOM" or item.kind == "LMM" or item.kind == "MKR"
            local lines = { { text = (S[item.kind] or item.kind) .. " " .. item.ident, size = TX.small, bold = true } }
            if along > 0.2 and item.ident ~= upper(finalDme and finalDme.id) then
                lines[#lines + 1] = { text = rangeText({ distKm = along, point = item.nav }), size = TX.small, italic = true }
            end
            if fan and along > 0 then
                -- Height of the glide path over the marker, m above the threshold
                lines[#lines + 1] = { text = string.format("%d %s", round((gpAltitudeFt(along, thrFt, gp) - thrFt) * M_PER_FT), S.m),
                    size = TX.small }
            end
            navaids[#navaids + 1] = { kind = item.kind, ident = item.ident, distKm = along, fan = fan,
                block = makeBlock(lines, self.measure, 6) }
            farthestPast = math.min(farthestPast, along)
        end
    end

    -- Flown path: fixes, a level stretch before each lower fix, then the descent to the
    -- threshold crossing height
    local path = {}
    for _, p in ipairs(points) do
        if p.altFt then
            local last = path[#path]
            if last and last.altFt > p.altFt + 1 then
                local segKm = last.distKm - p.distKm
                local dropKm = (last.altFt - p.altFt) * M_PER_FT / 1000
                local levelKm = math.max(0, math.min(LEVEL_BEFORE_FIX_KM, segKm - dropKm / MAX_DESCENT_GRADIENT))
                if levelKm > 0.05 then
                    path[#path + 1] = { distKm = p.distKm + levelKm, altFt = p.altFt }
                end
            end
            path[#path + 1] = { distKm = p.distKm, altFt = p.altFt }
        end
    end
    path[#path + 1] = { distKm = 0, altFt = thrFt + TCH_FT }

    local maxAlt = thrFt + 1000
    for _, p in ipairs(points) do maxAlt = math.max(maxAlt, p.altFt or 0) end

    -- Show the coded MAPt, or a schematic connection at the threshold; no decision height is inferred.
    local missedStartKm, missedStartFt = 0, thrFt + TCH_FT
    for _, p in ipairs(points) do
        if p.role == "MAPt" then
            missedStartKm = p.distKm
            missedStartFt = p.altFt or gpAltitudeFt(p.distKm, thrFt, gp)
        end
    end
    local missedCourse = self.finalCourse
    for _, leg in ipairs(self.missedLegs or {}) do
        if num(leg.course) then
            missedCourse = norm360(num(leg.course))
            break
        end
    end

    -- Missed approach description: a band across the top of the profile
    local missedBlock
    local missedText = self:missedApproachText()
    local lines = {}
    if missedText then
        lines[#lines + 1] = { text = S.missed, size = TX.small, bold = true }
        for _, l in ipairs(wrapText(missedText, TX.small, self.L.width - 3 * self.L.pad, self.measure)) do
            lines[#lines + 1] = { text = l, size = TX.small }
        end
    end
    local note = S.schematic .. "; " .. S.tchAssumption
    if gpAssumed then note = note .. "; " .. S.gp .. " 3.0° " .. S.assumed end
    for _, l in ipairs(wrapText(note, TX.small, self.L.width - 3 * self.L.pad, self.measure)) do
        lines[#lines + 1] = { text = l, size = TX.small }
    end
    missedBlock = makeBlock(lines, self.measure, self.L.pad)

    local maxBlockH = 0
    for _, p in ipairs(points) do maxBlockH = math.max(maxBlockH, p.block.h) end
    local runwayKm = self.runwayCenter and 2 * pointDistanceKm(self.threshold, self.runwayCenter) or 3

    self.profile = {
        points = points,
        path = path,
        navaids = navaids,
        gpAngle = gp,
        gpAssumed = gpAssumed,
        thrElevFt = thrFt,
        tchFt = TCH_FT,
        maxAltFt = maxAlt,
        startKm = startKm,
        endKm = math.min(-4, math.floor(farthestPast - 1.2)),
        runwayKm = runwayKm,
        dmeLabel = dmeLabel,
        dmeOffsetKm = dmeOffsetKm, -- DME reading at the threshold
        finalCourse = self.finalCourse,
        missedCourse = missedCourse,
        missedStartKm = missedStartKm,
        missedStartFt = missedStartFt,
        missedTitle = S.missed,
        missedText = missedText,
        missedBlock = missedBlock,
        gpLabel = string.format("%s %.1f° (%.1f%%)%s", S.gp, gp, math.tan(math.rad(gp)) * 100,
            gpAssumed and (" " .. S.assumed) or ""),
        -- ILS / GLS: glide slope wedge (GEN 2.3-10); other approaches show the descent path only
        precision = precision,
        fafKm = self.fafDistanceKm,
        gpOriginKm = -TCH_FT * M_PER_FT / 1000 / math.tan(math.rad(gp)),
        tchText = string.format("%s %d %s (%d')*", S.tch, round(TCH_FT * M_PER_FT), S.m, TCH_FT),
        -- Two lines, narrow enough for the gap between the markers and the runway aids
        tchLines = { S.tch, string.format("%d %s (%d')*", round(TCH_FT * M_PER_FT), S.m, TCH_FT) },
        unit = S.km,
        labelHeight = maxBlockH,
        -- Section height: missed band, fix labels, plot, distance scale
        heightPx = (missedBlock and missedBlock.h or 0) + 20 + maxBlockH + 40 + self.L.profilePlot + self.L.profileAxis,
    }
end

local function lerp(a, b, t)
    return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t }
end

-- Positions the profile in chart px: scale, path, glide slope wedge, fix columns, navaids,
-- missed approach and the labels along them, kept apart by a placer of their own
function Builder:layoutProfile()
    local p = self.profile
    local sec = self.sections.profile
    if not (p and sec) then return end
    local TX = M.TEXT
    local W = self.L.width
    local out = {}
    p.layout = out

    local bodyTop = sec.y1
    if p.missedBlock then
        bodyTop = sec.y1 - p.missedBlock.h
        out.missed = { block = p.missedBlock, rect = { x = 0, y = bodyTop, w = W, h = p.missedBlock.h } }
    end
    local x0, x1 = 60, W - 60
    local base = sec.y0 + self.L.profileAxis
    local labelTop = bodyTop - 20
    local top = labelTop - p.labelHeight - 40
    out.x0, out.x1, out.base, out.top = x0, x1, base, top
    local function X(d) return x0 + (p.startKm - d) / (p.startKm - p.endKm) * (x1 - x0) end
    local function Y(ft) return base + (ft - p.thrElevFt) / math.max(1, p.maxAltFt - p.thrElevFt) * (top - base) end

    local placer = M.newPlacer({ x = 8, y = base + 8, w = W - 16, h = bodyTop - base - 16 }, 10)
    local labels = {}
    out.labels = labels

    -- Distance scale: ticks every km, numbers every 2 km clear of the unit
    out.ticks = {}
    for d = math.floor(p.startKm), math.ceil(p.endKm), -1 do
        local x = X(d)
        if x >= x0 and x <= x1 then
            local tick = { x = x, major = d % 2 == 0 }
            if tick.major and x > x0 + 110 then tick.label = tostring(math.abs(d)) end
            out.ticks[#out.ticks + 1] = tick
        end
    end
    out.runway = { xa = X(0), xb = math.min(x1, X(-p.runwayKm)) }
    placer:addSegment(out.runway.xa, base, out.runway.xb, base, 14)

    -- Flown path
    local pts = {}
    for _, q in ipairs(p.path) do pts[#pts + 1] = { x = X(q.distKm), y = Y(q.altFt) } end
    out.path = pts
    placer:addPolyline(pts, 10)
    -- The final descent: from the FAF to the next point (a MAPt, else the threshold)
    local thrPt = pts[#pts]
    local fafPt, descEnd = pts[#pts - 1], thrPt
    for i, q in ipairs(p.path) do
        if p.fafKm and math.abs(q.distKm - p.fafKm) < 1e-6 and pts[i + 1] then
            fafPt, descEnd = pts[i], pts[i + 1]
        end
    end
    if fafPt then
        local angle = math.deg(atan2(descEnd.y - fafPt.y, descEnd.x - fafPt.x))
        local a = lerp(fafPt, descEnd, 0.62)
        out.arrow = { x = a.x, y = a.y, angle = angle }
    end

    -- ILS glide slope wedge (GEN 2.3-10 profile symbol): from the GP origin a little past the
    -- FAF, upper half shaded, the glide path on its centre line
    local wedgeHalf = 30
    if p.precision then
        local tanGp = math.tan(math.rad(p.gpAngle))
        local far = math.min(p.startKm - 0.4, (p.fafKm or p.startKm) + 2.5)
        local o = { x = X(p.gpOriginKm), y = Y(p.thrElevFt) }
        local f = { x = X(far), y = Y(p.thrElevFt + p.tchFt + far * 1000 * tanGp * FT_PER_M) }
        local dx, dy = f.x - o.x, f.y - o.y
        local len = math.sqrt(dx * dx + dy * dy)
        local nx, ny = -dy / len, dx / len
        if ny < 0 then nx, ny = -nx, -ny end -- pointing up
        out.wedge = { origin = o, far = f, upper = { x = f.x + nx * wedgeHalf, y = f.y + ny * wedgeHalf },
            lower = { x = f.x - nx * wedgeHalf, y = f.y - ny * wedgeHalf } }
        placer:addSegment(o.x, o.y, out.wedge.upper.x, out.wedge.upper.y, 6)
        placer:addSegment(o.x, o.y, out.wedge.lower.x, out.wedge.lower.y, 6)
        placer:addSegment(out.wedge.upper.x, out.wedge.upper.y, out.wedge.lower.x, out.wedge.lower.y, 6)
    end

    -- Fix columns: label block over the fix, centred where there is room, pushed right of the
    -- previous one where not; a drop line from the label to the scale
    out.fixes = {}
    local prevRight = x0 - 10
    for _, fp in ipairs(p.points) do
        local x = X(fp.distKm)
        local y = fp.altFt and Y(fp.altFt) or base
        local b = fp.block
        local bx = math.max(x0, math.min(x1 - b.w, x - b.w / 2))
        bx = math.max(bx, prevRight + 20)
        local rect = { x = bx, y = labelTop - b.h, w = b.w, h = b.h }
        prevRight = rect.x + rect.w
        placer:addRect(rect.x, rect.y, rect.w, rect.h)
        placer:addSegment(x, base, x, rect.y, 6)
        out.fixes[#out.fixes + 1] = { x = x, y = y, role = fp.role, block = b, rect = rect }
    end

    -- Navaids on the centreline
    out.navaids = {}
    for _, nv in ipairs(p.navaids) do
        local x = X(nv.distKm)
        if x > x0 and x < x1 then
            placer:addSegment(x, base, x, top, nv.fan and 18 or 6)
            out.navaids[#out.navaids + 1] = { x = x, fan = nv.fan, block = nv.block }
        end
    end
    -- Missed approach: heavy dashed climb on the missed course from its start point, solid
    -- arrowhead, the course written along it
    local ms = { x = X(p.missedStartKm), y = Y(p.missedStartFt) }
    local me = { x = x1 - 20, y = base + (top - base) * 0.55 }
    if me.x - ms.x > 120 then
        out.missedPath = { from = ms, to = me }
        placer:addSegment(ms.x, ms.y, me.x, me.y, 8)
    end

    -- Texts along the lines (screen angle; rotated text is reserved as a row of squares)
    local function along(textStr, size, bold, a, b, side, gap, ts)
        local angle = math.deg(atan2(b.y - a.y, b.x - a.x))
        local w = self.measure(textStr, size) * (bold and BOLD_WIDTH or 1)
        local h = size
        local len = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        local nx, ny = -(b.y - a.y) / len * side, (b.x - a.x) / len * side
        -- The squares reach closer to a slanted line by their corners
        local ar = math.rad(angle)
        gap = gap + h / 2 * (math.abs(math.cos(ar)) + math.abs(math.sin(ar)) - 1)
        for _, t in ipairs(ts) do
            local c = lerp(a, b, t)
            local cx, cy = c.x + nx * (gap + h / 2), c.y + ny * (gap + h / 2)
            if placer:placeAlong(cx, cy, angle, w, h) then
                -- Baseline point of centred text
                labels[#labels + 1] = { text = textStr, size = size, bold = bold, angle = angle,
                    x = cx - nx * h * 0.35, y = cy - ny * h * 0.35 }
                return true
            end
        end
        return false
    end
    if fafPt and p.finalCourse then
        along(string.format("%03d°", round(p.finalCourse) % 360), TX.medium, true, fafPt, descEnd, 1,
            (p.precision and wedgeHalf or 0) + 24, { 0.12, 0.2, 0.3, 0.4 })
    end
    if out.missedPath and p.missedCourse then
        along(string.format("%03d°", round(p.missedCourse) % 360), TX.small, true, ms, me, 1, 24,
            { 0.6, 0.45, 0.75, 0.3 })
    end

    -- Glide path angle and gradient under the final descent
    if fafPt then
        local b = makeBlock({ { text = p.gpLabel, size = TX.small } }, self.measure, 4)
        local a = lerp(fafPt, descEnd, 0.5)
        local r = placer:place(a.x, a.y, b.w, b.h, 8, 300, 400)
        if r then out.gpLabel = { block = b, rect = r, anchor = { x = a.x, y = a.y } } end
    end

    -- Threshold crossing height, framed, near the threshold, after the texts along the lines
    if p.tchText then
        local b = makeBlock({ { text = p.tchText, size = TX.small, align = "center" } }, self.measure, 10)
        local r = placer:place(thrPt.x, thrPt.y, b.w, b.h, 10, 120, 600)
        if not r then
            b = makeBlock({ { text = p.tchLines[1], size = TX.small, align = "center" },
                { text = p.tchLines[2], size = TX.small, align = "center" } }, self.measure, 10)
            r = placer:place(thrPt.x, thrPt.y, b.w, b.h, 10, 120, 600)
        end
        if r then out.rdh = { block = b, rect = r } end
    end

    -- Navaid labels over the staff tops, after the path's own texts; a wide margin so
    -- neighbours do not read as one line
    local margin = 30
    for _, nv in ipairs(out.navaids) do
        local b = nv.block
        local r = placer:place(nv.x, top, b.w + 2 * margin, b.h, 4, 90, 400)
        if r then nv.rect = { x = r.x + margin, y = r.y, w = b.w, h = b.h } end
    end
end

function Builder:buildTables()
    if self.isDeparture or not self.profile then return end
    local S = self.S
    local thrFt = self.profile.thrElevFt
    local gp = self.profile.gpAngle
    local fafKm = self.fafDistanceKm or self.profile.points[#self.profile.points].distKm

    -- Columns at even DME readings below the FAF; the reading is offset from the distance to
    -- the threshold when the DME stands away from it
    local offset = self.profile.dmeOffsetKm or 0
    local cells = {}
    local d = math.floor(fafKm + offset - 0.5)
    if d % 2 == 1 then d = d - 1 end
    while d - offset >= 1.5 and #cells < 6 do
        local alt = gpAltitudeFt(d - offset, thrFt, gp)
        local altM = round(alt * M_PER_FT / 5) * 5
        cells[#cells + 1] = { distKm = d, text = string.format("%d (%s)", altM, heightText(alt, thrFt)) }
        d = d - 2
    end
    self.dmeTable = { label = self.profile.dmeLabel, altLabel = S.altHgt, cells = cells }

    local speeds = { 150, 180, 210, 240, 270, 300, 330, 360, 390 }
    local cols = {}
    local tanGp = math.tan(math.rad(gp))
    for _, kmh in ipairs(speeds) do
        local ms = kmh / 3.6 * tanGp
        local seconds = round(fafKm > 0 and fafKm / kmh * 3600 or 0)
        cols[#cols + 1] = {
            kmh = tostring(kmh),
            kt = tostring(round(kmh / KM_PER_NM)),
            ms = string.format("%.1f", ms),
            fpm = tostring(round(ms * 196.8504)),
            time = string.format("%d:%02d", math.floor(seconds / 60), seconds % 60),
        }
    end
    self.gsTable = {
        rows = {
            { label = S.gsKmh, key = "kmh" },
            { label = S.gsKt, key = "kt" },
            { label = S.rodMs, key = "ms" },
            { label = S.rodFpm, key = "fpm" },
            { label = S.time, key = "time" },
        },
        cols = cols,
    }
end

--------------------------------------------------------------------------------
-- Header
--------------------------------------------------------------------------------

function Builder:buildHeader(opts)
    local S = self.S
    local airport = self.airport
    local thrFt = self.thrElevFt
    local elevFt = num(airport.elevationFt)
    local meta = airport.meta or {}
    local left, right = {}, {}
    if meta.transitionLevel then left[#left + 1] = S.trl .. " " .. meta.transitionLevel end
    if meta.transitionAltitudeFt then
        left[#left + 1] = S.ta .. " " .. M.formatAltitude(meta.transitionAltitudeFt, self.lang)
        if thrFt then
            left[#left + 1] = string.format("%s %d %s", S.th,
                round((meta.transitionAltitudeFt - thrFt) * M_PER_FT / 10) * 10, S.m)
        end
    end
    if elevFt then
        right[#right + 1] = string.format("%s %d %s (%d')", S.adElev, round(elevFt * M_PER_FT), S.m, round(elevFt))
    end
    if thrFt and self.runway ~= "" then
        right[#right + 1] = string.format("%s %s %.1f %s (%d')", S.thrElev, runwayLabel(self.runway, self.lang),
            thrFt * M_PER_FT, S.m, round(thrFt))
    end
    right[#right + 1] = string.format("%s %+d°", S.var, round(-self.magvar))

    -- The page is the arrival, not just the approach: the STAR is named before the approach
    local procedureName = M.procedureDisplayName(self.selection, self.lang)
    if self.hasStar and self.starIdent ~= "" then
        procedureName = self.hasProcedure and (self.starIdent .. " / " .. procedureName) or self.starIdent
    end
    if self.selection and self.selection.kind ~= "APPCH" and self.selection.procedure and self.selection.procedure.isRNAV then
        procedureName = "RNAV " .. procedureName
    end

    self.header = {
        icao = upper(airport.icao),
        city = M.upperText(opts.cityName or airport.name or airport.icao),
        procedure = procedureName,
        star = self.hasStar and self.starIdent or nil,
        chartTitle = self.isDeparture and S.departure or S.approach,
        left = left,
        right = right,
        units = S.units,
    }
    local h = self.header
    local W, pad, gap = self.L.width, 30, 30
    h.notes = wrapText(h.chartTitle, 60, W - 2 * pad, self.measure)
    local transition = upper(self.selection and self.selection.transition)
    if transition ~= "" then h.notes[#h.notes + 1] = S.transition .. " " .. transition end
    for _, line in ipairs(wrapText(h.units, 60, W - 2 * pad, self.measure)) do h.notes[#h.notes + 1] = line end
    h.notesHeight = #h.notes * 72 + 20
    local icaoRight = pad + self.measure(h.icao, 80) * BOLD_WIDTH
    local cityWidth = self.measure(h.city, 104)
    local procedureLeft = W - pad - self.measure(h.procedure, 80) * BOLD_WIDTH
    h.titleHeight = 140
    h.titleLines = {
        { text = h.icao, x = pad, y = -106, size = 80, align = "left", bold = true },
    }
    if W / 2 - cityWidth / 2 >= icaoRight + gap and W / 2 + cityWidth / 2 <= procedureLeft - gap then
        h.titleLines[2] = { text = h.city, x = W / 2, y = -110, size = 104, align = "center" }
        h.titleLines[3] = { text = h.procedure, x = W - pad, y = -106, size = 80, align = "right", bold = true }
    else
        -- Keep seat-legible type: long titles grow the page instead of shrinking into each other.
        local cityLeft = icaoRight + gap
        local cityLines = wrapText(h.city, 104, W - pad - cityLeft, self.measure)
        local procedureLines = wrapText(h.procedure, 80, (W - 2 * pad) / BOLD_WIDTH, self.measure)
        for i, line in ipairs(cityLines) do
            h.titleLines[#h.titleLines + 1] = { text = line, x = (cityLeft + W - pad) / 2,
                y = -110 - (i - 1) * 120, size = 104, align = "center" }
        end
        for i, line in ipairs(procedureLines) do
            h.titleLines[#h.titleLines + 1] = { text = line, x = W - pad,
                y = -110 - #cityLines * 120 - (i - 1) * 100, size = 80, align = "right", bold = true }
        end
        h.titleHeight = 40 + #cityLines * 120 + #procedureLines * 100
    end
end

--------------------------------------------------------------------------------
-- Entry point
--------------------------------------------------------------------------------

--[[
    opts:
      kind            "arrival" | "departure"
      lang            "ru" | "en"
      orientation     "runway" (default) | "north"
      airport         { icao, name, lat, lon, elevationFt, magvar (west +), runways (apt.dat geometry),
                        navaids, meta = { transitionAltitudeFt, transitionLevel } }
      cityName        display name of the city (Russian for lang = "ru")
      selection       FPL procedure selection (cifp_database.resolveSelection)
      activeLegs      gis.buildProcedureSelection(selection).legs
      transitions     { { ident, legs } } other transitions of the procedure (their own legs only)
      missedLegs      missed approach legs
      starLegs        STAR legs of the arrival: drawn before the approach, part of the scheme
      starIdent       STAR ident, as on the FPL ("KOGO3K", "OGME3T")
      aerodromeEntry  { lat, lon }: the route ППМ the crew enters the aerodrome frame over, whose
                      Z/S in that frame the chart shows (РЛЭ 4.3.13.2 (5)).
                      Defaults to the STAR's first fix
      threshold       { lat, lon } CIFP landing threshold (optional)
      thrElevFt       threshold elevation, ft (CIFP RWY record)
      msa             pa3_msa.lookup result
      measure         function(text, size, font) -> width px
      planExtend      px added to the plan ahead (up the chart), past the fitted content
      navTypes        nav type codes (defaults to X-Plane SDK values; add RSBN)
      topo            function(frameToKm, rectKm) -> { lines = { {x1,y1,...} km }, labels = { {x,y,text} } }
]]
function M.buildChart(opts)
    opts = opts or {}
    local airport = opts.airport or {}
    local self = setmetatable({}, Builder)
    self.L = opts.layout or M.LAYOUT
    self.lang = opts.lang == "ru" and "ru" or "en"
    self.S = strings(self.lang)
    self.T = opts.navTypes or navTypes()
    self.measure = opts.measure or defaultMeasure
    self.airport = airport
    self.kind = opts.kind or "arrival"
    self.isDeparture = self.kind == "departure"
    self.selection = opts.selection
    self.hasProcedure = opts.selection ~= nil and opts.selection.procedure ~= nil
    -- An arrival carries its STAR when the FPL has one: the first part of the scheme
    self.starIdent = upper(opts.starIdent)
    self.starLegs = opts.starLegs or {}
    self.hasStar = self.kind ~= "departure" and #self.starLegs > 0
    self.aerodromeEntry = (self.kind ~= "departure") and opts.aerodromeEntry or nil
    self.runway = M.procedureRunway(opts.selection)
    -- ILS / GLS: the final approach starts at a FAP (glide path intercept), not just a FAF
    local identKind = upper(opts.selection and opts.selection.ident):sub(1, 1)
    self.precision = self.kind ~= "departure" and (identKind == "I" or identKind == "P")
    self.magvar = num(airport.magvar) or 0
    self.scale = num(opts.pxPerKm) or M.PX_PER_KM
    self.planExtend = num(opts.planExtend) or 0
    self.axisX = self.L.width / 2
    self.thrElevFt = num(opts.thrElevFt)
    self.msa = opts.msa
    self.missedLegs = opts.missedLegs or {}
    self.bounds = {}

    self:collectLegs(opts)
    self:resolveRunway(opts)
    for _, item in ipairs(self.legs) do
        if item.style == "final" and upper(item.leg.navaid) ~= "" then
            self.finalNavaid = upper(item.leg.navaid)
        end
    end

    -- The route ППМ the crew enters the aerodrome frame over is the STAR's first fix (the route's
    -- last ППМ); its Z/S in this frame are the numbers set before the switch (РЛЭ 4.3.13.2 (5)).
    -- opts.aerodromeEntry overrides it when the FPL's last ППМ is a different point.
    if not self.aerodromeEntry and self.hasStar then
        for _, item in ipairs(self.legs) do
            local first = item.style == "star" and item.points[1]
            if first then
                self.aerodromeEntry = { lat = first.lat, lon = first.lon }
                break
            end
        end
    end

    -- Frame origin and orientation
    local origin = self.runwayCenter or { lat = num(airport.lat) or 0, lon = num(airport.lon) or 0 }
    local up = 0
    if opts.orientation ~= "north" then
        up = self.isDeparture and self.runwayCourse or (self.runwayCourse or self.finalCourse) or 0
        -- Departure: the NVU counts along the first route leg from the aerodrome (РЛЭ
        -- §4.3.13.2.1, §4.3.13.1), so the chart is drawn in that leg's frame: its line on
        -- the tape axis, its course up, the aerodrome off the axis by its Z (none when the
        -- leg starts at the take-off runway centre)
        local legFrame = self.isDeparture and opts.departureFrame and opts.departureFrame(origin.lat, origin.lon)
        if legFrame then
            self.legFrame = legFrame
            origin = { lat = legFrame.lat, lon = legFrame.lon }
            up = norm360(legFrame.true_course + self.magvar)
        end
    end
    self.upCourse = up
    self.frame = M.newFrame(origin.lat, origin.lon, self.magvar, up)
    if self.legFrame then
        self.frame.toKm, self.frame.fromKm = self.legFrame.toKm, self.legFrame.fromKm
    elseif not self.isDeparture and opts.orientation ~= "north" and self.arrivalFrame then
        self.frame.toKm, self.frame.fromKm = self.arrivalFrame.toKm, self.arrivalFrame.fromKm
    end

    self:collectFixes()
    self:collectNavaids()

    -- Plan bounds: procedure, runways, procedure navaids; the first ППМ on a departure
    self:addBounds(0, 0)
    if self.legFrame then
        self:addBounds(0, -self.legFrame.s)
    end
    for _, item in ipairs(self.legs) do
        for _, p in ipairs(item.points) do self:addBounds(self:km(p)) end
    end
    for _, item in ipairs(self.navaidItems) do
        if item.priority >= 80 then self:addBounds(self:km(item.nav)) end
    end
    if not self.hasProcedure then
        self:addBounds(-25, -25)
        self:addBounds(25, 25)
    end

    -- Landing aid data and the radio aids rows first: the rows' count sizes the arrival page's
    -- bottom block (header + table at the tape's start, see layoutSections)
    self:buildLandingAid()
    self:buildRadioAids()
    self:buildReferences()
    self:buildHeader(opts)
    self:buildProfile() -- also finds the FAF distance for the localizer feather; sizes the section
    local height = self:layoutSections()
    local plan = self.sections.plan
    self.plan = {}
    self.placer = M.newPlacer({ x = 8, y = plan.y0 + 8, w = self.L.width - 16, h = plan.y1 - plan.y0 - 16 }, 10)

    -- The last route leg's line: the en-route strip above the chart runs along it into the
    -- aerodrome frame, so the chart shows where that frame begins
    if self.aerodromeEntry and validPoint(self.aerodromeEntry) then
        local ex, ey = self:px(self.aerodromeEntry)
        self.plan.routeLine = { { x = ex, y = ey }, { x = self.axisX, y = self.originY } }
    end

    self:layoutProfile()
    self:buildPaths()
    self:buildRunways()
    self:buildLocalizer()
    if self.plan.feather then
        local f = self.plan.feather
        self.placer:addSegment(f.tip.x, f.tip.y, f.left.x, f.left.y, 6)
        self.placer:addSegment(f.tip.x, f.tip.y, f.right.x, f.right.y, 6)
    end
    self:buildNavaidSymbols()
    self:buildFixSymbols()
    self:placeLabels()
    self:buildTables()

    -- Crowded symbols must not erase flown restrictions; put unplaceable labels in a named table.
    if #self.plan.fixNotes > 0 then
        local y = height + 100
        self.sections.fixNotes = { y0 = height, title = self.S.fixNotes }
        for _, note in ipairs(self.plan.fixNotes) do
            local parts = { note.fix.ident }
            for _, line in ipairs(note.block.lines) do
                if line.text ~= note.fix.ident then parts[#parts + 1] = line.text end
            end
            local lines = {}
            for _, line in ipairs(wrapText(table.concat(parts, " / "), M.TEXT.small, self.L.width - 48, self.measure)) do
                lines[#lines + 1] = { text = line, size = M.TEXT.small }
            end
            note.block = makeBlock(lines, self.measure, 8)
            note.rect = { x = 16, y = y, w = self.L.width - 32, h = note.block.h }
            y = y + note.block.h + 16
        end
        height = y
        self.sections.fixNotes.y1 = height
    end

    -- Topographic base (rivers), clipped to the plan
    if opts.topo then
        local rectKm = {
            minZ = (0 - self.axisX) / self.scale, maxZ = (self.L.width - self.axisX) / self.scale,
            minS = (plan.y0 - self.originY) / self.scale, maxS = (plan.y1 - self.originY) / self.scale,
        }
        local ok, topo = pcall(opts.topo, self.frame.toKm, rectKm, self.frame)
        if ok and topo then
            local lines = {}
            for _, pl in ipairs(topo.lines or {}) do
                local out = {}
                for i = 1, #pl - 1, 2 do
                    out[#out + 1] = self.axisX + pl[i] * self.scale
                    out[#out + 1] = self.originY + pl[i + 1] * self.scale
                end
                lines[#lines + 1] = out
            end
            self.plan.rivers = lines
            local riverLabels = {}
            for _, l in ipairs(topo.labels or {}) do
                local block = makeBlock({ { text = l.text, size = M.TEXT.small } }, self.measure, 2)
                local x, y = self.axisX + l.x * self.scale, self.originY + l.y * self.scale
                local rect = self.placer:place(x, y, block.w, block.h, 4, nil, 60)
                if rect then
                    riverLabels[#riverLabels + 1] = { block = block, rect = rect }
                end
            end
            self.plan.riverLabels = riverLabels
        end
    end
    self:buildGraticuleTicks()

    return {
        kind = self.kind,
        isDeparture = self.isDeparture,
        lang = self.lang,
        icao = airport.icao,
        hasProcedure = self.hasProcedure,
        hasStar = self.hasStar,
        starIdent = self.hasStar and self.starIdent or nil,
        procedureLabel = self.header.procedure,
        header = self.header,
        plan = self.plan,
        profile = self.profile,
        dmeTable = self.dmeTable,
        gsTable = self.gsTable,
        radioAids = self.radioAids,
        references = self.references,
        layout = {
            chartWidth = self.L.width,
            chartHeight = height,
            sections = self.sections,
            pxPerKm = self.scale,
            axisX = self.axisX,
            -- Frame origin on the chart: the runway centre, or on a departure the foot of the
            -- aerodrome on the first leg
            originY = self.originY,
            -- Where the NVU S reaches 0: the runway centre (arrival) or the first ППМ (departure)
            markY = self.originY - (self.legFrame and self.legFrame.s or 0) * self.scale,
            upCourse = self.upCourse,
            -- МКпос as printed: the published landing course, not the apt.dat runway bearing
            landingCourse = self:landingCourse(),
            pad = self.L.pad,
            aidRowHeight = self.L.aidRowHeight,
        },
        frame = self.frame,
    }
end

return M
