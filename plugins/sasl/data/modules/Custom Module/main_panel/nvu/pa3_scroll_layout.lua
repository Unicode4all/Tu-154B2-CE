--[[
    PA-3 scroll layout: what goes on an en-route leg and where its labels go.

    Pure Lua (no SASL), so it runs under plain LuaJIT tests. moving_map.lua feeds it the
    leg's cached navaids/airways and draws what it returns.

    Content rules (in priority order):
      1. RSBN, VOR, NDB inside the cursor's range, with channel/frequency and callsign
      2. Airports (ICAO-coded) inside the cursor's range
      3. Fixes: only 5-letter en-route fixes near the track, and only when enabled
         (terminal/RNAV procedure fixes like CF23, D030G, TJ014 are never drawn en-route)
    Navaids within MERGE_KM of each other share one symbol and one stacked label.
    Labels go through one collision-aware placer per leg; a label that fits nowhere is dropped.
]]

local fork_model = request("main_panel/nvu/vn/vn_fork_model.lua")
local M = {}

-- РЛЭ 4.203-4.204: a near-straight waypoint transition, prepared 20-30 km beforehand.
-- Geometry-only suggestion near mid-route; the crew must establish that the return point is passed.
function M.forkTransition(plan)
    local fork = tonumber(plan and plan.vilka)
    local legs = plan and plan.Legs or {}
    if not fork or fork ~= fork or math.abs(fork) == math.huge or math.abs(fork) < 0.01 then return nil end
    local total = 0
    for _, leg in ipairs(legs) do total = total + math.max(tonumber(leg.S) or 0, 0) end
    if total <= 0 then return nil end
    local along, best, bestDistance = 0, nil, math.huge
    for i = 1, #legs - 1 do
        local leg, nextLeg = legs[i], legs[i + 1]
        local length, nextLength = tonumber(leg.S) or 0, tonumber(nextLeg.S) or 0
        along = along + math.max(length, 0)
        -- Both courses use the same departure reference, so their difference is the turn at the fix.
        local inbound = tonumber(leg.DTK) or tonumber(leg.OZMPU_v)
        local outbound = tonumber(nextLeg.DTK) or tonumber(nextLeg.OZMPU_v)
        local turn = inbound and outbound and math.abs((outbound - inbound + 540) % 360 - 180)
        local distance = math.abs(along - total / 2)
        if length >= 30 and nextLength >= 30 and turn and turn <= 10 and
                along >= total * 0.25 and along <= total * 0.75 and distance < bestDistance then
            best, bestDistance = { leg = i, fork = fork }, distance
        end
    end
    return best
end

-- Printed settings follow the suggested reference change; plan geometry is unchanged.
function M.courseForLeg(plan, index)
    local leg = plan.Legs[index]
    if not leg then return nil end
    local transition = M.forkTransition(plan)
    if transition and index > transition.leg then
        return fork_model.arrivalCourse(leg, transition.fork)
    end
    return tonumber(leg.DTK) or tonumber(leg.OZMPU_v)
end

-- Text tiers, map px (GLOBAL_SCALE 2; 2048 px ≈ the 160 mm tablet window)
-- Sized for reading from the seat: the tablet shows the 2048 px texture at roughly 1/8 scale,
-- so 60 px is about the smallest text that stays legible (the original scroll used 62-120 px).
M.TEXT = {
    large = 104, -- waypoint names, leg header title
    medium = 80, -- navaid ident + frequency, Morse callsign
    small = 60,  -- navaid names, airway idents, map labels
}

M.NAV_PRIORITY = {} -- filled by setNavTypes

M.MERGE_KM = 8        -- navaids closer than this share a symbol (symbols overlap below ~8 km at 1:2M)
M.FIX_Z_LIMIT_KM = 25 -- fixes, when shown, only this close to the track
M.MAX_GROUP_NAVAIDS = 2 -- navaid lines per co-located group label (plus Morse and one name line)

-- Nav type codes come from SASL/X-Plane globals; inject them so tests can use their own
function M.setNavTypes(types)
    M.T = types
    M.NAV_PRIORITY = {
        [types.RSBN] = 1,
        [types.VOR] = 2,
        [types.NDB] = 3,
        [types.AIRPORT] = 4,
        [types.FIX] = 5,
    }
end

-- En-route fixes are 5-letter pronounceable names; anything with digits or other lengths
-- belongs to terminal procedures (CF23, FF05, D233E, TJ014, HH002)
function M.isEnrouteFixId(id)
    return type(id) == "string" and #id == 5 and id:match("^%a+$") ~= nil
end

function M.isIcaoAirportId(id)
    return type(id) == "string" and #id == 4 and id:match("^%a+$") ~= nil
end

--------------------------------------------------------------------------------
-- Feature selection
--------------------------------------------------------------------------------

-- navaids: leg-cached navaids with S_offset/Z_offset (km from leg start / track)
-- opts: zLimit, sMin, sMax, isVisible(nav) -> bool, showFixes, routeIds (set of route waypoint ids)
-- Returns kept navaids sorted by priority, then by distance from the track
function M.selectNavaids(navaids, opts)
    local T = M.T
    local kept = {}
    for _, nav in ipairs(navaids or {}) do
        local s, z = nav.S_offset, nav.Z_offset
        local keep = s and z and s >= opts.sMin and s <= opts.sMax and math.abs(z) <= opts.zLimit
        if keep and opts.isVisible and not opts.isVisible(nav) then keep = false end
        if keep and nav.type == T.FIX then
            -- Route waypoints are drawn by the route itself
            keep = opts.showFixes and M.isEnrouteFixId(nav.id) and math.abs(z) <= M.FIX_Z_LIMIT_KM
                and not (opts.routeIds and opts.routeIds[nav.id])
        elseif keep and nav.type == T.AIRPORT then
            keep = M.isIcaoAirportId(nav.id)
        elseif keep and not M.NAV_PRIORITY[nav.type] then
            keep = false
        end
        if keep then kept[#kept + 1] = nav end
    end
    table.sort(kept, function(a, b)
        local pa, pb = M.NAV_PRIORITY[a.type], M.NAV_PRIORITY[b.type]
        if pa ~= pb then return pa < pb end
        return math.abs(a.Z_offset) < math.abs(b.Z_offset)
    end)
    return kept
end

-- Groups co-located navaids (e.g. VOR + NDB at one airport). Input must be priority-sorted;
-- each group is anchored on its highest-priority member.
function M.groupColocated(navaids, mergeKm)
    mergeKm = mergeKm or M.MERGE_KM
    local groups = {}
    for _, nav in ipairs(navaids) do
        local target = nil
        for _, g in ipairs(groups) do
            local ds, dz = nav.S_offset - g.S, nav.Z_offset - g.Z
            if ds * ds + dz * dz <= mergeKm * mergeKm then
                target = g
                break
            end
        end
        if target then
            target.members[#target.members + 1] = nav
        else
            groups[#groups + 1] = { S = nav.S_offset, Z = nav.Z_offset, members = { nav } }
        end
    end
    return groups
end

--------------------------------------------------------------------------------
-- Label text
--------------------------------------------------------------------------------

-- Optional English -> Russian name table lookup (moving_map injects translateAirportName)
M.translateName = nil

-- Latin -> Cyrillic transliteration for names with no Russian form on file, upper case.
-- Follows the BGN/PCGN conventions English-language sources use for Soviet names; the
-- rules were tuned against the English -> Russian airport name table (203 of 282 exact,
-- the rest are translations such as Kyiv -> Киев that no letter rule can produce).
local TRANSLIT_MULTI = {
    { "SHCH", "Щ" }, { "SCH", "Щ" }, { "ZH", "Ж" }, { "KH", "Х" }, { "TS", "Ц" }, { "CH", "Ч" },
    { "SH", "Ш" }, { "YU", "Ю" }, { "YA", "Я" }, { "YE", "Е" }, { "YO", "Ё" },
}
local TRANSLIT_SINGLE = {
    A = "А", B = "Б", V = "В", G = "Г", D = "Д", E = "Е", Z = "З", I = "И", K = "К", L = "Л",
    M = "М", N = "Н", O = "О", P = "П", R = "Р", S = "С", T = "Т", U = "У", F = "Ф", H = "Х",
    C = "К", W = "В", X = "КС", J = "ДЖ", Q = "К",
}
local VOWELS = { A = true, E = true, I = true, O = true, U = true, Y = true }
-- Common stems whose soft sign the romanization drops (Ульяновск, Тольятти, Емельяново)
local TRANSLIT_STEMS = {
    { "ULYAN", "UL'YAN" }, { "TOLYATT", "TOL'YATT" }, { "YEMELYAN", "YEMEL'YAN" },
    { "BRSK", "BR'SK" }, -- Октябрьский, Ноябрьск
}
-- English qualifiers in navaid/airport names, as romanized Russian
local TRANSLIT_WORDS = {
    NORTH = "SEVERNYY", SOUTH = "YUZHNYY", EAST = "VOSTOCHNYY", WEST = "ZAPADNYY",
    CENTRAL = "TSENTRALNYY", NEW = "NOVYY", OLD = "STARYY",
}
-- Words that describe the facility, not the place
local TRANSLIT_DROP = { "INTL", "INTERNATIONAL", "AIRPORT", "AIRFIELD", "AIRBASE" }

local function isConsonant(ch)
    return ch:match("%a") ~= nil and not VOWELS[ch]
end

function M.toCyrillic(name)
    if not name or not name:find("%a") then return name end
    local up = name:upper():gsub("\226\128\153", "'") -- ’ is a soft sign marker too
    for _, stem in ipairs(TRANSLIT_STEMS) do up = up:gsub(stem[1], stem[2]) end
    for _, word in ipairs(TRANSLIT_DROP) do up = up:gsub("%s+" .. word .. "%f[^%a]", "") end
    up = up:gsub("%a+", function(w) return TRANSLIT_WORDS[w] end)
    up = up:gsub("KY%f[^%a]", "KIY")          -- -SKY / -KY: adjective ending -СКИЙ / -КИЙ
    up = up:gsub("ZHNY%f[^%a]", "ZHNIY")      -- Nizhny -> НИЖНИЙ
    up = up:gsub("([NV])Y%f[^%a]", "%1YY")    -- Mirny, Novy -> -НЫЙ, -ВЫЙ
    up = up:gsub("%f[%a]STARY%f[^%a]", "STARYY") -- Stary Oskol; other -RY are plurals (Чебоксары)
    up = up:gsub("([AUO])TSK", "%1T~SK")      -- Yakutsk -> ЯКУТСК (but Donetsk -> ДОНЕЦК)

    local out, i = {}, 1
    while i <= #up do
        local ch = up:sub(i, i)
        local prev = up:sub(i - 1, i - 1)
        local done = true
        if ch == "~" then
            -- digraph breaker, emits nothing
        elseif ch == "'" then
            out[#out + 1] = "Ь"
        elseif ch == "L" then
            -- L before S is soft: Никольское, Норильск, Тобольск, Большое
            out[#out + 1] = up:sub(i + 1, i + 1) == "S" and "ЛЬ" or "Л"
        elseif ch == "Y" and up:sub(i + 1, i + 1) == "E" and isConsonant(prev) then
            -- YE after a consonant marks ье (Шереметьево); plain е after a consonant is E
            out[#out + 1] = "ЬЕ"
            i = i + 1
        elseif ch == "E" and (not prev:match("%a") or
                ((prev == "A" or prev == "O" or prev == "U") and up:sub(i + 1, i + 1):match("%a"))) then
            -- E at a word start or inside a word after a/o/u is э (Элиста, Аэропорт); е there is
            -- YE. A word-final -oe is the neuter ending -ое (Donskoe).
            out[#out + 1] = "Э"
        else
            done = false
        end
        if done then
            i = i + 1
        else
            local matched = false
            for _, pair in ipairs(TRANSLIT_MULTI) do
                if up:sub(i, i + #pair[1] - 1) == pair[1] then
                    out[#out + 1] = pair[2]
                    i = i + #pair[1]
                    matched = true
                    break
                end
            end
            if not matched then
                if ch == "Y" then
                    -- Ы after a consonant (KOGALYM), Й after a vowel or at a word edge (NOVYY)
                    out[#out + 1] = isConsonant(prev) and "Ы" or "Й"
                else
                    out[#out + 1] = TRANSLIT_SINGLE[ch] or ch
                end
                i = i + 1
            end
        end
    end
    return table.concat(out)
end

-- Russian form of a place name: name table first, transliteration otherwise
function M.russianName(name)
    if not name or name == "" then return nil end
    if M.translateName then
        -- Navaid names are upper case (BUGULMA), the table is keyed in title case (Bugulma)
        local titled = name:lower():gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end)
        for _, key in ipairs({ name, titled }) do
            local ru = M.translateName(key)
            if ru and ru ~= key then return ru end
        end
    end
    return M.toCyrillic(name)
end

-- Callsign spaced for the Morse font (one glyph per letter)
function M.morseText(id)
    return (id or ""):upper():gsub("%W", ""):gsub(".", "%0 "):sub(1, -2)
end

-- Returns { primary = "ID freq", secondary = "Name" or nil } for one navaid
function M.labelLines(nav)
    local T = M.T
    local id = nav.id or ""
    local name = nav.name ~= nil and nav.name ~= "" and nav.name or nil
    local primary = id
    if nav.type == T.VOR then
        if nav.freq and nav.freq > 0 then primary = string.format("%s %.2f", id, nav.freq / 100) end
    elseif nav.type == T.NDB then
        if nav.freq and nav.freq > 0 then primary = string.format("%s %d", id, math.floor(nav.freq)) end
    elseif nav.type == T.RSBN then
        if nav.freq and nav.freq > 0 then primary = string.format("%s кн %d", id, math.floor(nav.freq)) end
    elseif nav.type == T.FIX then
        name = nil
    end
    if name then
        -- The symbol already shows the type
        for _, suffix in ipairs({ " VOR/DME", " VORTAC", " VOR", " NDB/DME", " NDB", " DME", " TACAN" }) do
            if name:upper() == suffix:sub(2) then
                name = ""
                break
            elseif name:upper():sub(-#suffix) == suffix then
                name = name:sub(1, #name - #suffix)
                break
            end
        end
        if name == "" or name:upper() == id:upper() then name = nil end
    end
    return { primary = primary, secondary = name }
end

-- Lines for a co-located group: each member's primary line (Morse under the anchor's
-- callsign for VOR/NDB), then one place name, airport's first, in Russian.
-- Returns list of { text, tier, font }
function M.groupLabelLines(group)
    local T = M.T
    local lines = {}
    local placeName, airportName = nil, nil
    for i, nav in ipairs(group.members) do
        local l = M.labelLines(nav)
        if i <= M.MAX_GROUP_NAVAIDS then
            lines[#lines + 1] = { text = l.primary, tier = i == 1 and "medium" or "small" }
            if i == 1 and (nav.type == T.VOR or nav.type == T.NDB) and nav.id and nav.id ~= "" then
                lines[#lines + 1] = { text = M.morseText(nav.id), tier = "small", font = "morse" }
            end
        end
        if nav.type == T.AIRPORT then airportName = airportName or nav.name end
        placeName = placeName or l.secondary
    end
    local name = airportName or placeName
    if name then
        -- RSBN names are already Russian
        local isCyrillic = name:find("[89]") ~= nil
        lines[#lines + 1] = { text = isCyrillic and name or M.russianName(name), tier = "small" }
    end
    return lines
end

--------------------------------------------------------------------------------
-- Label placer
--------------------------------------------------------------------------------

local Placer = {}
Placer.__index = Placer

-- gap: minimum clearance between placed rects, px
-- placements may be shared by identical tile passes within one map redraw only.
function M.newPlacer(gap, placements)
    return setmetatable({ rects = {}, gap = gap or 6, placements = placements, placementIndex = 0 }, Placer)
end

function Placer:reserve(x, y, w, h)
    local r = { x = x, y = y, w = w, h = h }
    self.rects[#self.rects + 1] = r
    return r
end

local function overlaps(a, b, gap)
    return a.x < b.x + b.w + gap and b.x < a.x + a.w + gap and
        a.y < b.y + b.h + gap and b.y < a.y + a.h + gap
end

function Placer:fits(r, bounds)
    if bounds and (r.x < bounds.x or r.y < bounds.y or
            r.x + r.w > bounds.x + bounds.w or r.y + r.h > bounds.y + bounds.h) then
        return false
    end
    for _, o in ipairs(self.rects) do
        if overlaps(r, o, self.gap) then return false end
    end
    return true
end

-- Tries positions around an anchor (symbol of radius `clear`), reserves and returns the
-- first free rect, or nil. Order: right, left, up-right, down-right, up-left, down-left, up, down.
function Placer:place(ax, ay, w, h, clear, bounds)
    local cache = self.placements
    self.placementIndex = self.placementIndex + 1
    if cache and cache[self.placementIndex] ~= nil then
        local r = cache[self.placementIndex]
        if r then self.rects[#self.rects + 1] = r end
        return r or nil
    end
    -- Step past the clearance gap so a label never collides with its own anchor's reservation
    local c = (clear or 0) + self.gap
    local candidates = {
        { ax + c, ay - h / 2 },
        { ax - c - w, ay - h / 2 },
        { ax + c * 0.7, ay + c * 0.7 },
        { ax + c * 0.7, ay - c * 0.7 - h },
        { ax - c * 0.7 - w, ay + c * 0.7 },
        { ax - c * 0.7 - w, ay - c * 0.7 - h },
        { ax - w / 2, ay + c },
        { ax - w / 2, ay - c - h },
    }
    for _, p in ipairs(candidates) do
        local r = { x = p[1], y = p[2], w = w, h = h }
        if self:fits(r, bounds) then
            self.rects[#self.rects + 1] = r
            if cache then cache[self.placementIndex] = r end
            return r
        end
    end
    if cache then cache[self.placementIndex] = false end
    return nil
end

--------------------------------------------------------------------------------
-- Airways
--------------------------------------------------------------------------------

-- Points where airway segments cross the leg track (Z = 0) within [sMin, sMax].
-- Segments sharing a crossing within mergeKm are combined; returns { S, ids = {...} }
function M.airwayTrackCrossings(airways, sMin, sMax, mergeKm, isVisible)
    mergeKm = mergeKm or 5
    local crossings = {}
    for _, a in ipairs(airways or {}) do
        if (not isVisible or isVisible(a.airway_class)) and a.from_Z and a.to_Z and
            (a.from_Z <= 0) ~= (a.to_Z <= 0) then
            local t = a.from_Z / (a.from_Z - a.to_Z)
            local s = a.from_S + (a.to_S - a.from_S) * t
            if s >= sMin and s <= sMax and a.airway_id and a.airway_id ~= "" then
                local hit = nil
                for _, c in ipairs(crossings) do
                    if math.abs(c.S - s) <= mergeKm then hit = c break end
                end
                if not hit then
                    hit = { S = s, ids = {}, seen = {} }
                    crossings[#crossings + 1] = hit
                end
                if not hit.seen[a.airway_id] then
                    hit.seen[a.airway_id] = true
                    hit.ids[#hit.ids + 1] = a.airway_id
                end
            end
        end
    end
    table.sort(crossings, function(a, b) return a.S < b.S end)
    return crossings
end

return M
