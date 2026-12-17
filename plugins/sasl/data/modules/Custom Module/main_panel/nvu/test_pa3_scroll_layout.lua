-- PA-3 scroll layout tests. Run with:
--   luajit main_panel/nvu/test_pa3_scroll_layout.lua            (from Custom Module)
--   local test = request("main_panel/nvu/test_pa3_scroll_layout.lua"); test.runAllTests()

local function ensure_request()
    if request then
        return
    end

    local source = debug.getinfo(1, "S").source:gsub("^@", "")
    local root = source:gsub("main_panel[/\\]nvu[/\\][^/\\]+$", "")
    local cache = {}
    function request(path)
        local full = root .. path
        if cache[full] == nil then
            cache[full] = dofile(full)
        end
        return cache[full]
    end
end

ensure_request()

local layout = request("main_panel/nvu/pa3_scroll_layout.lua")
local T = { RSBN = 100, VOR = 4, NDB = 2, AIRPORT = 1, FIX = 512 }
layout.setNavTypes(T)

local M = {}

local function assert_true(value, message)
    if not value then
        error(message or "assertion failed", 2)
    end
end

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        error(string.format("%s expected=%s actual=%s", message or "assert_eq", tostring(expected), tostring(actual)), 2)
    end
end

local function nav(type, id, S, Z, extra)
    local n = { type = type, id = id, S_offset = S, Z_offset = Z }
    for k, v in pairs(extra or {}) do n[k] = v end
    return n
end

local function ids(list)
    local out = {}
    for _, n in ipairs(list) do out[#out + 1] = n.id end
    return table.concat(out, ",")
end

local baseOpts = { zLimit = 160, sMin = -100, sMax = 600 }

function M.testForkTransitionNearMidroute()
    local plan = { vilka = 13.69, Legs = {
        { NAME = "UUEE-KOGOM", S = 143.9, DTK = 76.53 },
        { NAME = "KOGOM-EKPIR", S = 8.5, DTK = 47.96 },
        { NAME = "EKPIR-INKEB", S = 302, DTK = 72.03 },
        { NAME = "INKEB-NAMER", S = 115.6, DTK = 73.73 },
        { NAME = "NAMER-GEMKI", S = 329.5, DTK = 68.51 },
        { NAME = "GEMKI-NATBI", S = 49.1, DTK = 62.08 },
        { NAME = "NATBI-OGMEL", S = 155.7, DTK = 103.47 },
        { NAME = "OGMEL-UWUU", S = 109.3, DTK = 102.4 },
    } }
    local transition = layout.forkTransition(plan)
    assert_eq(transition.leg, 4, "NAMER: nearest mid-route fix with a small turn and time to prepare")
    assert_eq(transition.fork, 13.69, "signed plan value preserved")
    plan.Legs[5].OZMPU_p = 82.2
    assert_eq(layout.courseForLeg(plan, 4), 73.73, "departure course before the change")
    assert_eq(layout.courseForLeg(plan, 5), 82.2, "planned arrival course after NAMER")
    assert_true(math.abs(layout.courseForLeg(plan, 6) - 75.77) < 0.001, "DTK + fork when arrival course is absent")
    assert_eq(plan.Legs[5].DTK, 68.51, "printing does not alter route geometry or device settings")
    plan.vilka = -13.69
    assert_eq(layout.forkTransition(plan).fork, -13.69, "negative fork preserved")
    plan.Legs[5].DTK = 160
    assert_eq(layout.forkTransition(plan).leg, 3, "avoid the now-sharp turn at NAMER")
    for _, fork in ipairs { 0, "invalid", math.huge, 0 / 0 } do
        plan.vilka = fork
        assert_eq(layout.forkTransition(plan), nil, "no marker for absent or invalid fork")
    end
end

function M.testForkTransitionNeedsUsableLegPair()
    local plan = { vilka = 5, Legs = { { S = 100, DTK = 359 }, { S = 100, DTK = 1 } } }
    assert_eq(layout.forkTransition(plan).leg, 1, "course wrap is a small turn")
    plan.Legs[2].DTK = 90
    assert_eq(layout.forkTransition(plan), nil, "no near-straight transition")
    plan.Legs = { { S = 20, DTK = 0 }, { S = 20, DTK = 0 } }
    assert_eq(layout.forkTransition(plan), nil, "not enough distance for 20-30 km preparation")
    plan.Legs = { { S = 100, DTK = 0 } }
    assert_eq(layout.forkTransition(plan), nil, "no interior waypoint")
    assert_eq(layout.forkTransition(nil), nil, "no plan")
end

function M.testEnrouteFixIds()
    assert_true(layout.isEnrouteFixId("ANIKI"), "5-letter fix is en-route")
    assert_true(not layout.isEnrouteFixId("CF23"), "CF23 is terminal")
    assert_true(not layout.isEnrouteFixId("D030G"), "DME fix is terminal")
    assert_true(not layout.isEnrouteFixId("TJ014"), "RNAV fix with digits is terminal")
    assert_true(not layout.isEnrouteFixId(nil), "nil id")
end

function M.testFixesOffByDefault()
    local kept = layout.selectNavaids({ nav(T.FIX, "ABALI", 100, 5) }, baseOpts)
    assert_eq(#kept, 0, "fixes are hidden unless enabled")
end

function M.testFixFilteringWhenEnabled()
    local opts = { zLimit = 160, sMin = -100, sMax = 600, showFixes = true, routeIds = { ANIKI = true } }
    local kept = layout.selectNavaids({
        nav(T.FIX, "ABALI", 100, 5),  -- kept
        nav(T.FIX, "LETIK", 100, 60), -- too far from track
        nav(T.FIX, "CF23", 100, 2),   -- terminal
        nav(T.FIX, "ANIKI", 300, 0),  -- route waypoint, drawn by the route
    }, opts)
    assert_eq(ids(kept), "ABALI", "only near-track en-route fixes off the route")
end

function M.testRangeAndTypes()
    local kept = layout.selectNavaids({
        nav(T.VOR, "GV", 50, -11),
        nav(T.NDB, "NH", 50, 170),       -- outside cursor range
        nav(T.NDB, "K", 900, 10),        -- beyond the leg section
        nav(T.AIRPORT, "USRR", 50, -10),
        nav(T.AIRPORT, "XX01", 50, 20),  -- not an ICAO code
        nav(64, "OM", 50, 0),            -- marker beacons are not en-route content
    }, baseOpts)
    assert_eq(ids(kept), "GV,USRR", "range, ICAO and type filters")
end

function M.testPriorityOrder()
    local kept = layout.selectNavaids({
        nav(T.AIRPORT, "USRR", 10, 1),
        nav(T.NDB, "AM", 10, 1),
        nav(T.VOR, "GV", 10, 1),
        nav(T.RSBN, "AM", 10, 1),
    }, baseOpts)
    local types = {}
    for _, n in ipairs(kept) do types[#types + 1] = n.type end
    assert_eq(table.concat(types, ","), "100,4,2,1", "RSBN, VOR, NDB, airport")
end

function M.testGroupingAndLabels()
    local sorted = layout.selectNavaids({
        nav(T.RSBN, "AM", -92.8, -11.0, { freq = 40, name = "СУРГУТ" }),
        nav(T.VOR, "GV", -92.5, -11.2, { freq = 10920, name = "SURGUT VOR/DME" }),
        nav(T.NDB, "A", -92.9, -12.7, { freq = 668 }),
        nav(T.NDB, "GK", -89.5, -5.6, { freq = 325 }),
        nav(T.VOR, "PSK", 500, -78, { freq = 11250 }),
    }, baseOpts)
    local groups = layout.groupColocated(sorted)
    assert_eq(#groups, 2, "Surgut cluster merges, PSK stays apart")
    assert_eq(groups[1].members[1].type, T.RSBN, "group anchored on highest priority")

    local lines = layout.groupLabelLines(groups[1])
    assert_eq(#lines, layout.MAX_GROUP_NAVAIDS + 1, "capped navaid lines plus the name")
    assert_eq(lines[1].text, "AM кн 40", "RSBN channel")
    assert_eq(lines[1].tier, "medium", "anchor line is medium")
    assert_eq(lines[2].text, "GV 109.20", "VOR frequency")
    assert_eq(lines[#lines].text, "СУРГУТ", "anchor name last")
end

function M.testNameDropsTypeSuffix()
    local l = layout.labelLines(nav(T.VOR, "BMK", 0, 0, { freq = 11340, name = "ULYANOVSK-BARATAYEVKA VOR/DME" }))
    assert_eq(l.secondary, "ULYANOVSK-BARATAYEVKA", "VOR/DME suffix dropped")
    l = layout.labelLines(nav(T.NDB, "LB", 0, 0, { freq = 325, name = "BUGULMA NDB" }))
    assert_eq(l.primary, "LB 325", "NDB frequency")
    assert_eq(l.secondary, "BUGULMA", "NDB suffix dropped")
    l = layout.labelLines(nav(T.NDB, "X", 0, 0, { name = "NDB" }))
    assert_eq(l.secondary, nil, "name that is only the type is dropped")
end

function M.testTransliteration()
    assert_eq(layout.toCyrillic("KOGALYM"), "КОГАЛЫМ", "Y after consonant is Ы")
    assert_eq(layout.toCyrillic("Petropavlovsk"), "ПЕТРОПАВЛОВСК", "plain letters")
    assert_eq(layout.toCyrillic("Baratayevka"), "БАРАТАЕВКА", "YE")
    assert_eq(layout.toCyrillic("Khanty-Mansiysk"), "ХАНТЫ-МАНСИЙСК", "KH and IY")
    assert_eq(layout.toCyrillic("Zhukovsky"), "ЖУКОВСКИЙ", "ZH and word-final -SKY")
    assert_eq(layout.toCyrillic("Novyy"), "НОВЫЙ", "-YY")
end

function M.testTransliterationSoftSignsAndEndings()
    local cases = {
        { "Nikolskoye", "НИКОЛЬСКОЕ", "L before S is soft" },
        { "Volgograd", "ВОЛГОГРАД", "L before other consonants stays hard" },
        { "Belgorod", "БЕЛГОРОД", "L before G stays hard" },
        { "Ul'yanovsk", "УЛЬЯНОВСК", "apostrophe is a soft sign" },
        { "ULYANOVSK-BARATAYEVKA", "УЛЬЯНОВСК-БАРАТАЕВКА", "known stem regains its soft sign" },
        { "Chelyabinsk", "ЧЕЛЯБИНСК", "no soft sign guessed for L-YA" },
        { "Sheremetyevo", "ШЕРЕМЕТЬЕВО", "YE after a consonant is ЬЕ" },
        { "Yemelyanovo", "ЕМЕЛЬЯНОВО", "initial YE is Е" },
        { "Mirny", "МИРНЫЙ", "-NY ending" },
        { "Nizhny Novgorod", "НИЖНИЙ НОВГОРОД", "-ZHNY ending" },
        { "Yakutsk", "ЯКУТСК", "TSK after U" },
        { "Donetsk", "ДОНЕЦК", "TSK after E stays ЦК" },
        { "Elista", "ЭЛИСТА", "initial E is Э" },
        { "Aeroport", "АЭРОПОРТ", "E after A is Э" },
        { "Kiev", "КИЕВ", "E after I stays Е" },
        { "Roschino", "РОЩИНО", "SCH" },
        { "Sochi Intl", "СОЧИ", "facility words dropped" },
        { "Donskoe", "ДОНСКОЕ", "word-final -oe is -ое" },
        { "Oktyabrsky", "ОКТЯБРЬСКИЙ", "-BRSK is -БРЬСК" },
        { "Stary Oskol", "СТАРЫЙ ОСКОЛ", "Stary" },
        { "Cheboksary", "ЧЕБОКСАРЫ", "other -RY are plurals" },
        { "Arkalyk North", "АРКАЛЫК СЕВЕРНЫЙ", "English qualifier translated" },
    }
    for _, c in ipairs(cases) do
        assert_eq(layout.toCyrillic(c[1]), c[2], c[3])
    end
end

-- Upper-cases Cyrillic (UTF-8) and folds Ё into Е, for comparing against the name table
local function normaliseRu(s)
    s = s:gsub("\208([\176-\191])", function(b) return "\208" .. string.char(b:byte() - 32) end)
    s = s:gsub("\209([\128-\143])", function(b) return "\208" .. string.char(b:byte() + 32) end)
    s = s:gsub("\209\145", "\208\149"):gsub("\208\129", "\208\149") -- ё, Ё -> Е
    return s:upper()
end

function M.testTransliterationAgainstNameTable()
    local saved = translateAirportName
    local names = dofile((debug.getinfo(1, "S").source:gsub("^@", ""):gsub("test_pa3_scroll_layout%.lua$",
        "airport_names_ru.lua"))).names
    translateAirportName = saved
    local total, exact = 0, 0
    for en, ru in pairs(names) do
        if en:match("^[%a%s'%-]+$") then
            total = total + 1
            if normaliseRu(layout.toCyrillic(en)) == normaliseRu(ru) then exact = exact + 1 end
        end
    end
    assert_true(total > 250, "name table loaded")
    -- 203 when the rules were tuned; the rest are translations (Kyiv -> Киев, Rostov-on-Don)
    assert_true(exact >= 203, string.format("transliteration regressed: %d/%d exact", exact, total))
end

function M.testRussianNamesAndMorse()
    local saved = layout.translateName
    layout.translateName = function(n) return n == "Surgut" and "Сургут" or n end
    local sorted = layout.selectNavaids({
        nav(T.VOR, "GV", 10, 1, { freq = 10920, name = "SURGUT VOR/DME" }),
        nav(T.AIRPORT, "USRR", 10, 2, { name = "Surgut" }),
    }, baseOpts)
    local lines = layout.groupLabelLines(layout.groupColocated(sorted)[1])
    layout.translateName = saved
    assert_eq(lines[1].text, "GV 109.20", "VOR anchor")
    assert_eq(lines[2].font, "morse", "Morse under the anchor callsign")
    assert_eq(lines[2].text, "G V", "callsign spaced for the Morse font")
    assert_eq(lines[#lines].text, "Сургут", "airport name preferred, from the Russian name table")

    layout.translateName = function(n) return n == "Bugulma" and "Бугульма" or n end
    assert_eq(layout.russianName("BUGULMA"), "Бугульма", "upper-case navaid name finds the title-case entry")
    layout.translateName = saved
end

function M.testPlacerAvoidsAndDrops()
    local p = layout.newPlacer(8)
    p:reserve(0, 0, 100, 100) -- obstacle
    local r = p:place(150, 50, 40, 20, 10)
    assert_true(r ~= nil, "label placed")
    assert_true(r.x >= 150 + 10 + 8, "right of the anchor clearance and gap")

    local bounds = { x = 0, y = 0, w = 200, h = 100 }
    local blocked = layout.newPlacer(8)
    blocked:reserve(0, 0, 200, 100)
    assert_true(blocked:place(100, 50, 40, 20, 5, bounds) == nil, "no room: label dropped")
end

function M.testPlacerOwnAnchorDoesNotBlock()
    local p = layout.newPlacer(8)
    p:reserve(100 - 20, 100 - 20, 40, 40) -- the symbol itself
    assert_true(p:place(100, 100, 60, 20, 20) ~= nil, "label next to its own symbol fits")
end

function M.testPlacementReplayAcrossTiles()
    local cache = {}
    local function place(p)
        p:reserve(0, 0, 100, 100)
        local r = p:place(150, 50, 40, 20, 10)
        assert_true(r ~= nil, "label fits")
        assert_true(p:place(50, 50, 40, 20, 5, { x = 0, y = 0, w = 100, h = 100 }) == nil,
            "blocked label stays dropped")
        assert_eq(#p.rects, 2, "replayed label is reserved with the obstacle")
        return r
    end
    local first = place(layout.newPlacer(8, cache))
    local nextTile = layout.newPlacer(8, cache)
    nextTile.fits = function() error("tile replay must not repeat collision searches") end
    assert_eq(place(nextTile), first, "tile passes reuse the same placement")
    local redraw = place(layout.newPlacer(8, {}))
    assert_true(redraw ~= first, "new redraw computes fresh placements")
end

function M.testAirwayCrossings()
    local crossings = layout.airwayTrackCrossings({
        { from_S = 100, from_Z = -50, to_S = 120, to_Z = 50, airway_id = "B234", airway_class = 2 },
        { from_S = 108, from_Z = 40, to_S = 112, to_Z = -40, airway_id = "R814", airway_class = 2 },
        { from_S = 300, from_Z = 10, to_S = 400, to_Z = 20, airway_id = "N992", airway_class = 2 }, -- no crossing
        { from_S = 200, from_Z = -5, to_S = 210, to_Z = 5, airway_id = "L1", airway_class = 1 },    -- hidden
    }, 0, 500, 5, function(class) return class == 2 end)
    assert_eq(#crossings, 1, "nearby crossings merge, hidden and parallel skipped")
    assert_eq(table.concat(crossings[1].ids, " "), "B234 R814", "merged idents")
    assert_true(math.abs(crossings[1].S - 110) < 0.01, "crossing at Z = 0")
end

function M.runAllTests()
    local names = {}
    for name, fn in pairs(M) do
        if name:match("^test") and type(fn) == "function" then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        M[name]()
    end
    return #names
end

if not ... or debug.getinfo(3) == nil then
    local count = M.runAllTests()
    print(string.format("pa3_scroll_layout: %d tests passed", count))
end

return M
