-- text_fallback.lua: per-glyph font fallback for the EFB's DIN face.
--
-- DIN2014.otf has no Greek apart from Δ Ω μ π, so φ λ σ Σ (NVU/FPLN column labels)
-- and the whole Greek locale rendered as boxes. SASL fonts have no fallback chain,
-- so this wraps sasl.gl.loadFont / drawText / measureText once, before any component
-- loads (included from main.lua):
--
--   * loadFont: a font loaded from DIN2014.otf gets Verdana.ttf as its fallback face.
--   * drawText / measureText: for such a font, text containing Greek that DIN lacks is
--     split into runs; DIN runs draw with DIN, the rest with Verdana scaled to DIN's
--     cap height. Alignment is resolved over the whole string, so centred/right-aligned
--     labels stay put.
--
-- Everything else (other fonts, text without Greek) takes the original call directly;
-- the fast path is one string.find on the UTF-8 lead bytes of the Greek block.

if sasl.gl.__text_fallback_installed then
    return
end
sasl.gl.__text_fallback_installed = true

local orig_loadFont = sasl.gl.loadFont
local orig_drawText = sasl.gl.drawText
local orig_measureText = sasl.gl.measureText

local FALLBACK_SCALE = 0.93           -- Verdana cap height 0.727 em vs DIN 0.69 em
local MULTILINE_ADVANCE = 1.2         -- line advance (x size) when splitting "\n" text
local GREEK_LEAD_BYTES = "[\205\206\207]" -- UTF-8 lead bytes of U+0340..U+03FF

-- Greek codepoints DIN2014 does have (keep them in DIN for consistent weight).
local DIN_GREEK = { [0x394] = true, [0x3A9] = true, [0x3BC] = true, [0x3C0] = true }

local fallback_of = {} -- [font handle] = fallback font handle
local verdana = nil

sasl.gl.loadFont = function(path, ...)
    local font = orig_loadFont(path, ...)
    if font and type(path) == "string" and path:find("DIN2014", 1, true) then
        if verdana == nil then
            verdana = orig_loadFont("Verdana.ttf") or false
        end
        if verdana then
            fallback_of[font] = verdana
        end
    end
    return font
end

local function needsFallback(cp)
    return cp >= 0x370 and cp <= 0x3FF and not DIN_GREEK[cp]
end

--- Split text into { text, fallback } runs, or nil when no fallback glyph is present.
local function splitRuns(text)
    local runs, buf, buf_fb = nil, {}, false
    local i, n = 1, #text
    while i <= n do
        local b = text:byte(i)
        local len = b < 0x80 and 1 or (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1
        local fb = false
        if len == 2 then
            local cp = (b % 0x20) * 0x40 + ((text:byte(i + 1) or 0x80) % 0x40)
            fb = needsFallback(cp)
        end
        if fb ~= buf_fb and #buf > 0 then
            runs = runs or {}
            runs[#runs + 1] = { table.concat(buf), buf_fb }
            buf = {}
        end
        if fb then
            runs = runs or {}
        end
        buf_fb = fb
        buf[#buf + 1] = text:sub(i, i + len - 1)
        i = i + len
    end
    if not runs then
        return nil
    end
    if #buf > 0 then
        runs[#runs + 1] = { table.concat(buf), buf_fb }
    end
    return runs
end

local function runsWidth(font, fb_font, runs, size, bold, italic)
    local w = 0
    for _, run in ipairs(runs) do
        if run[2] then
            w = w + (orig_measureText(fb_font, run[1], size * FALLBACK_SCALE, bold, italic) or 0)
        else
            w = w + (orig_measureText(font, run[1], size, bold, italic) or 0)
        end
    end
    return w
end

local function fallbackFor(font, text)
    local fb_font = fallback_of[font]
    if fb_font and type(text) == "string" and text:find(GREEK_LEAD_BYTES) then
        return fb_font
    end
    return nil
end

sasl.gl.measureText = function(font, text, size, bold, italic, ...)
    local fb_font = fallbackFor(font, text)
    if not fb_font or text:find("\n", 1, true) then
        return orig_measureText(font, text, size, bold, italic, ...)
    end
    local runs = splitRuns(text)
    if not runs then
        return orig_measureText(font, text, size, bold, italic, ...)
    end
    local _, h = orig_measureText(font, "Ag", size, bold, italic)
    return runsWidth(font, fb_font, runs, size, bold, italic), h
end

local function drawLine(font, fb_font, x, y, text, size, bold, italic, align, color)
    local runs = splitRuns(text)
    if not runs then
        return orig_drawText(font, x, y, text, size, bold, italic, align, color)
    end
    local total = runsWidth(font, fb_font, runs, size, bold, italic)
    local left = x
    if align == TEXT_ALIGN_CENTER then
        left = x - total / 2
    elseif align == TEXT_ALIGN_RIGHT then
        left = x - total
    end
    for _, run in ipairs(runs) do
        local f, s = font, size
        if run[2] then
            f, s = fb_font, size * FALLBACK_SCALE
        end
        orig_drawText(f, left, y, run[1], s, bold, italic, TEXT_ALIGN_LEFT, color)
        left = left + (orig_measureText(f, run[1], s, bold, italic) or 0)
    end
end

sasl.gl.drawText = function(font, x, y, text, size, bold, italic, align, color, ...)
    local fb_font = fallbackFor(font, text)
    if not fb_font then
        return orig_drawText(font, x, y, text, size, bold, italic, align, color, ...)
    end
    if not text:find("\n", 1, true) then
        return drawLine(font, fb_font, x, y, text, size, bold, italic, align, color)
    end
    local line_y = y
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        if line ~= "" then
            drawLine(font, fb_font, x, line_y, line, size, bold, italic, align, color)
        end
        line_y = line_y - size * MULTILINE_ADVANCE
    end
end

-- Exposed for offline tests.
textFallbackSplitRuns = splitRuns
