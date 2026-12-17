-- Offline checks for the DIN -> Verdana Greek glyph fallback (gui/text_fallback.lua).
-- Run from the aircraft root: luajit "plugins/sasl/.../gui/tests/test_text_fallback.lua"

TEXT_ALIGN_LEFT, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER = 0, 1, 2

local drawn = {}
local fonts = {}
sasl = {
    gl = {
        loadFont = function(path)
            local f = { path = path }
            fonts[#fonts + 1] = f
            return f
        end,
        -- 10 px per byte at size 10, so run widths are easy to predict.
        measureText = function(font, text, size) return #text * size, size end,
        drawText = function(font, x, y, text, size, b, i, align, color)
            drawn[#drawn + 1] = { font = font, x = x, y = y, text = text, size = size, align = align }
        end,
    },
}

dofile("plugins/sasl/data/modules/Custom Module/gui/text_fallback.lua")
local orig_load = sasl.gl.loadFont
dofile("plugins/sasl/data/modules/Custom Module/gui/text_fallback.lua") -- second include is a no-op
assert(sasl.gl.loadFont == orig_load, "wrapper must install only once")

local din = sasl.gl.loadFont("DIN2014.otf")
local iso = sasl.gl.loadFont("ISOCPEUR.ttf")
local verdana = fonts[2]
assert(verdana.path == "Verdana.ttf", "DIN load must pull in Verdana as fallback")

-- Runs: Greek DIN lacks goes to fallback; Δ (which DIN has) stays in DIN.
local runs = textFallbackSplitRuns("Σσв")
assert(#runs == 2 and runs[1][1] == "Σσ" and runs[1][2] and runs[2][1] == "в" and not runs[2][2])
assert(textFallbackSplitRuns("ΔМв") == nil, "Δ is in DIN, no fallback needed")
assert(textFallbackSplitRuns("ЗПУ 76.5") == nil, "Cyrillic/ASCII never falls back")

-- Plain text and non-DIN fonts take the original call untouched.
drawn = {}
sasl.gl.drawText(din, 50, 5, "ЗПУ", 10, false, false, TEXT_ALIGN_CENTER, {})
assert(#drawn == 1 and drawn[1].align == TEXT_ALIGN_CENTER and drawn[1].x == 50)
drawn = {}
sasl.gl.drawText(iso, 50, 5, "φ", 10, false, false, TEXT_ALIGN_CENTER, {})
assert(#drawn == 1 and drawn[1].font == iso, "ISOCPEUR has Greek; no fallback")

-- Mixed run, centred: total width resolved over both runs, drawn left-aligned in sequence.
drawn = {}
sasl.gl.drawText(din, 100, 5, "Σσв", 10, false, false, TEXT_ALIGN_CENTER, {})
local w_fb = #"Σσ" * 10 * 0.93
local w_din = #"в" * 10
assert(#drawn == 2)
assert(drawn[1].font == verdana and math.abs(drawn[1].size - 9.3) < 1e-9)
assert(math.abs(drawn[1].x - (100 - (w_fb + w_din) / 2)) < 1e-9, "centring must use the mixed width")
assert(math.abs(drawn[2].x - (drawn[1].x + w_fb)) < 1e-9 and drawn[2].font == din)
assert(drawn[1].align == TEXT_ALIGN_LEFT and drawn[2].align == TEXT_ALIGN_LEFT)

-- measureText agrees with what drawText lays out.
local w = sasl.gl.measureText(din, "Σσв", 10)
assert(math.abs(w - (w_fb + w_din)) < 1e-9)

-- Multi-line Greek text is split per line.
drawn = {}
sasl.gl.drawText(din, 0, 100, "φ\nλ", 10, false, false, TEXT_ALIGN_LEFT, {})
assert(#drawn == 2 and drawn[1].y == 100 and drawn[2].y == 88)

print("test_text_fallback: OK")
