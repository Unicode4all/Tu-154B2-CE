-- Standalone drawing regression: luajit main_panel/nvu/test_pa3_chart_draw.lua
local dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*[/\\])") or ""
TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, TEXT_ALIGN_RIGHT = 0, 1, 2
local strokes = {}
local drawnTexts, drawnLines, lineWidth = {}, {}, 1
local function noop() end
sasl = { gl = {
    saveInternalLineState = noop, restoreInternalLineState = noop,
    setInternalLineWidth = function(w) lineWidth = w end,
    setClipArea = noop, resetClipArea = noop, drawRectangle = noop, drawFrame = noop, drawTriangle = noop,
    drawText = function(font, x, y, text, size)
        drawnTexts[text] = { x = x, y = y, size = size }
    end,
    drawLine = function(x1, y1, x2, y2, color)
        drawnLines[#drawnLines + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, color = color, width = lineWidth }
        if y1 == 100 and y2 == 100 then strokes[#strokes + 1] = { x1, x2 } end
    end,
} }
local draw = dofile(dir .. "pa3_chart_draw.lua")
draw.init({ font = 1 })
local function check(points)
    strokes = {}
    draw.draw({
        layout = { chartWidth = 2048, chartHeight = 1000,
            sections = { plan = { y0 = 0, y1 = 1000 }, header = { y0 = 0, y1 = 0 } } },
        plan = { paths = { { style = "missed", points = points } } },
        header = { titleHeight = 140, titleLines = {}, notesHeight = 0, notes = {}, left = {}, right = {} },
    })
    local ink = 0
    for _, s in ipairs(strokes) do
        ink = ink + s[2] - s[1]
        -- Dash 40, gap 22; no stroke may run through a gap, even across a vertex.
        local start = (s[1] - 100) % 62
        assert(start < 40 + 1e-6 and start + s[2] - s[1] <= 40 + 1e-6, "stroke crosses a gap")
    end
    assert(math.abs(ink - 134) < 1e-6, "200px path must contain 134px of ink, got " .. ink)
end
check({ { x = 100, y = 100 }, { x = 300, y = 100 } })
for _, step in ipairs({ 10, 0.5 }) do
    local points = { { x = 100, y = 100 } }
    for x = 100, 300, step do points[#points + 1] = { x = x, y = 100 } end
    check(points)
end

drawnLines, drawnTexts = {}, {}
draw.draw({
    layout = { chartWidth = 2048, chartHeight = 1000,
        sections = { plan = { y0 = 200, y1 = 1000 }, header = { y0 = 0, y1 = 200 },
            references = { y0 = 200, y1 = 284 } } },
    plan = { paths = {
        { style = "transition", points = { { x = 100, y = 300 }, { x = 200, y = 300 } } },
        { style = "selected", points = { { x = 100, y = 400 }, { x = 200, y = 400 } } },
    }, north = { x = 500, y = 500, w = 400, h = 400, trueAngle = 215, magneticAngle = 228,
        trueLabel = "TN", magneticLabel = "MN", varText = "+13°" } },
    header = { titleHeight = 140, titleLines = {}, notesHeight = 60, notes = { "DIST KM" }, left = {}, right = {} },
    references = { { label = "FAF FF14R", coordinates = "54 39 00N  055 46 39E" } },
})
local selected, alternative
for _, l in ipairs(drawnLines) do
    if l.y1 == 300 and l.y2 == 300 then alternative = l end
    if l.y1 == 400 and l.y2 == 400 then selected = l end
end
assert(selected.width > alternative.width and selected.color[1] < alternative.color[1], "selected route must dominate")
assert(drawnTexts["DIST KM"] and drawnTexts["54 39 00N  055 46 39E"], "legend and reference coordinates are drawn")
local tn, mn = drawnTexts.TN, drawnTexts.MN
assert(tn and mn, "both north arrows are labelled")
assert(math.abs(tn.x - mn.x) > 52 or math.abs(tn.y - mn.y) > 52, "north labels must not overlap")
print("test_pa3_chart_draw: PASS (4 cases)")
