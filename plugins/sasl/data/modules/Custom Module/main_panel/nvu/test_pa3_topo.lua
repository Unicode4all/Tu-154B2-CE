-- PA-3 topographic layer tests. Run with:
--   luajit main_panel/nvu/test_pa3_topo.lua            (from Custom Module)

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

local topo = request("main_panel/nvu/pa3_topo.lua")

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

-- Flat-earth stand-in for geoToLegCoords: 1° = 100 km, track along +lat from (0, 0)
local function toLeg(lat, lon) return lat * 100, lon * 100 end
local rect = { minS = -100, maxS = 300, minZ = -160, maxZ = 160 }
local geo = { minLat = -1.5, maxLat = 3.5, minLon = -2, maxLon = 2 }

function M.testClipPolylineSplits()
    -- Leaves the rect on the right and comes back: two pieces
    local pieces = topo.clipPolyline({ 0, 0, 200, 0, 200, 50, 0, 50 }, rect)
    assert_eq(#pieces, 2, "polyline re-entering the rect splits")
    assert_eq(pieces[1][3], 160, "first piece clipped at maxZ")
    assert_eq(pieces[2][1], 160, "second piece starts at maxZ")
end

function M.testGraticuleLinesAndLabels()
    local g = topo.graticule(geo, toLeg, rect)
    -- Parallels -1..3 (within S -100..300) and meridians -1..1 (within Z ±160)
    assert_eq(#g.labels, 8, "one label per line crossing the section")
    local texts = {}
    for _, l in ipairs(g.labels) do texts[l.text] = true end
    assert_true(texts["2°"] and texts["-1°"], "parallel and meridian labels")
end

function M.testIsogonesFollowField()
    -- Variation grows 1° per 0.5° of longitude: isogones are meridians, every 2°
    local iso = topo.isogones(geo, toLeg, rect, function(_, lon) return lon * 2 + 10 end)
    assert_true(#iso.lines > 0, "contours found")
    for _, pl in ipairs(iso.lines) do
        for i = 1, #pl - 1, 2 do
            local z = pl[i]
            local level = z / 100 * 2 + 10 -- variation at this point
            assert_true(math.abs(level - math.floor(level / 2 + 0.5) * 2) < 1e-6, "contour sits on an even level")
        end
    end
    local texts = {}
    for _, l in ipairs(iso.labels) do texts[l.text] = true end
    assert_true(texts["+10°"] and texts["+12°"] and texts["+8°"], "signed level labels")
end

function M.testHydrographyClipsAndNames()
    local hydro = {
        { pts = { -0.5, -1, -0.5, 4 }, kind = "river", name = "Ob", minLat = -1, maxLat = 4, minLon = -0.5, maxLon = -0.5 },
        { pts = { 1, 0, 1.2, 0.1 }, kind = "coast", minLat = 0, maxLat = 0.1, minLon = 1, maxLon = 1.2 },
        { pts = { 50, 50, 51, 51 }, kind = "river", name = "Far", minLat = 50, maxLat = 51, minLon = 50, maxLon = 51 },
    }
    local h = topo.hydrography(hydro, geo, toLeg, rect)
    assert_eq(#h.rivers, 1, "river inside the bbox")
    assert_eq(#h.coast, 1, "coastline kept separately")
    assert_eq(h.labels[1].text, "Обь", "Russian river name")
    assert_eq(topo.riverNameRu("Tom’"), "Томь", "apostrophe names map")
    assert_eq(topo.riverNameRu("Unknown’"), "Unknown", "fallback drops the apostrophe")
end

local function triArea(tris)
    local a = 0
    for i = 1, #tris - 5, 6 do
        a = a + math.abs((tris[i + 2] - tris[i]) * (tris[i + 5] - tris[i + 1])
            - (tris[i + 4] - tris[i]) * (tris[i + 3] - tris[i + 1])) / 2
    end
    return a
end

function M.testTriangulateConcaveCoversArea()
    -- L shape, clockwise: area 3
    local poly = { 0, 0, 0, 2, 1, 2, 1, 1, 2, 1, 2, 0 }
    local tris = topo.triangulate(poly)
    assert_eq(#tris, 4 * 6, "n-2 triangles")
    assert_true(math.abs(triArea(tris) - 3) < 1e-9, "triangles cover the polygon")
end

function M.testTriangulateSkipsDegenerateVertices()
    -- Square with a collinear midpoint and a duplicate corner
    local tris = topo.triangulate({ 0, 0, 1, 0, 2, 0, 2, 2, 2, 2, 0, 2 })
    assert_true(math.abs(triArea(tris) - 4) < 1e-9, "area survives degenerate vertices")
end

function M.testClipPolygonToRect()
    local clipped = topo.clipPolygon({ -200, 0, 200, 0, 200, 100, -200, 100 }, rect)
    assert_true(math.abs(math.abs(topo.polygonArea(clipped)) - 320 * 100) < 1e-6, "clipped to Z ±160")
    assert_eq(#topo.clipPolygon({ 500, 0, 600, 0, 600, 100 }, rect), 0, "outside polygon vanishes")
end

function M.testHydrographyLakes()
    local hydro = {
        {
            kind = "lake", name = "Ладожское озеро",
            outer = { -1, 0, 1, 0, 1, 1, -1, 1 },
            islands = { { -0.2, 0.4, 0.2, 0.4, 0.2, 0.6, -0.2, 0.6 } },
            minLat = 0, maxLat = 1, minLon = -1, maxLon = 1,
        },
        {
            kind = "lake", name = "Tiny", outer = { 0, 2, 0.05, 2, 0.05, 2.05 },
            islands = {}, minLat = 2, maxLat = 2.05, minLon = 0, maxLon = 0.05,
        },
    }
    local h = topo.hydrography(hydro, geo, toLeg, rect)
    assert_eq(#h.lakes, 2, "both lakes filled")
    assert_eq(#h.islands, 1, "island filled separately")
    -- Lake spans Z -100..100 but the rect is ±160, S 0..100: 200 x 100 km
    assert_true(math.abs(triArea(h.lakes[1]) - 20000) < 1e-6, "lake fill area")
    assert_true(#h.lakeOutlines >= 2, "lake and island outlines")
    assert_eq(#h.labels, 1, "only the large lake is named")
    assert_eq(h.labels[1].text, "Ладожское оз.", "lake label abbreviated")
    assert_true(#h.labels[1].alts >= 1, "lake label offers anchor candidates")
    assert_eq(topo.lakeNameShort("Рыбинское водохранилище"), "Рыбинское вдхр.", "reservoir abbreviation")
end

function M.testQueryHydrographyBuildsLayers()
    local asked = {}
    local function query(path, g, fields)
        asked[#asked + 1] = path
        assert_true(g == geo, "leg bbox passed through")
        if path:match("rivers") then
            return {
                { kind = "line", parts = { { 0, 0, 1, 1 } }, props = { name = "Kama", name_ru = "Кама" } },
                -- Through the lake: dropped; through the island or with no lake: kept
                { kind = "line", parts = { { 0.2, 0.1, 0.8, 0.1 } }, props = { featurecla = "Lake Centerline" } },
                { kind = "line", parts = { { 0.55, 0.25, 0.56, 0.26 } }, props = { featurecla = "Lake Centerline" } },
                { kind = "line", parts = { { 5, 5, 6, 6 } }, props = { featurecla = "Lake Centerline" } },
            }
        elseif path:match("lakes") then
            return { {
                kind = "polygon",
                parts = { { 0, 0, 1, 0, 1, 1, 0, 0 }, { 0.5, 0.2, 0.6, 0.2, 0.6, 0.3, 0.5, 0.2 } },
                props = { name = "Lake" },
            } }
        end
        return nil
    end
    local hydro = topo.queryHydrography(query, geo)
    assert_eq(#asked, #topo.HYDRO_SOURCES, "one query per source")
    assert_eq(#hydro, 4, "river, two kept centerlines and the lake; missing coast source skipped")
    assert_eq(hydro[1].name, "Кама", "Russian name preferred")
    assert_eq(hydro[2].pts[1], 0.55, "centerline on the island kept")
    assert_eq(hydro[3].pts[1], 5, "centerline without a lake polygon kept")
    local lake = hydro[4]
    assert_eq(lake.kind, "lake", "polygon becomes a lake")
    assert_eq(#lake.outer, 6, "closing point dropped")
    assert_eq(#lake.islands, 1, "hole becomes an island")
    assert_eq(lake.name, "Lake", "falls back to the source name")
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
    print(string.format("pa3_topo: %d tests passed", count))
end

return M
