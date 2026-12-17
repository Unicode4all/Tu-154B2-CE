-- gis/map_symbols.lua: Map symbol drawing functions
-- Navaid symbols after the Russian AIP chart legend (GEN 2.3 "Условные знаки на картах"):
--   VOR       graduated azimuth ring with a magnetic-north arrow          (GEN 2.3-10)
--   VOR/DME   the same ring with a rectangle inside                       (GEN 2.3-2, 2.3-10)
--   NDB/ОПРС  small ring inside two rings of dots                         (GEN 2.3-2)
--   aerodrome circle with four tabs on the cardinal points (civil)        (GEN 2.3-2)
--   fix       hollow triangle, the on-request reporting point (ПДЗ)       (GEN 2.3-3)
--   VLF       the broadcasting-station mast                               (GEN 2.3-10)
-- RSBN has no symbol in the current AIP; Soviet charts drew it as the bare azimuth ring,
-- so it is the VOR ring with nothing inside (the colour tells them apart). Its arrow
-- points to true north, the RSBN azimuth reference (the VOR arrow is magnetic).
--
-- Every function takes (px, py, radius, color, opts). radius is the symbol's outer extent
-- in pixels (labels are placed clear of it). opts is optional:
--   north_deg  screen angle of the station's reference north (magnetic for VOR, true
--              for RSBN), degrees CCW from +x
--              (default 90, straight up); only the azimuth rings use it
--   has_dme    VOR only: draw the VOR/DME variant
--   halo       fill colour drawn under the symbol so lines beneath break at it (not
--              under the azimuth rings, which stay open)
--   draw_label azimuth rings only: function(x, y, text, color) drawing a compass number
--              centred on (x, y); label_half is that number's half height in pixels

local M = {}

local SQRT3_2 = math.sqrt(3) / 2

local function drawHaloDisc(px, py, r, opts)
    if opts and opts.halo then
        sasl.gl.drawCircle(px, py, r, true, opts.halo)
    end
end

-- Closed polygon through pts rotated by angle (radians) about (px, py).
local function drawRotatedOutline(px, py, pts, angle, color)
    local c, s = math.cos(angle), math.sin(angle)
    local out = {}
    for i = 1, #pts, 2 do
        local x, y = pts[i], pts[i + 1]
        out[#out + 1] = px + x * c - y * s
        out[#out + 1] = py + x * s + y * c
    end
    out[#out + 1] = out[1]
    out[#out + 1] = out[2]
    sasl.gl.drawPolyLine(out, color)
end

-- Graduated azimuth ring: inward ticks every 30 degrees (longer on the cardinals), a
-- centre dot and an arrow along magnetic north. A ring of at least AZIMUTH_LABEL_MIN_RADIUS
-- with opts.draw_label also gets the cardinal compass numbers (0, 9, 18, 27, tens of
-- degrees) inside it. No halo: the ring is open so the map shows through it. Returns the
-- north angle in radians and the radius the caller scales its inner mark by (clear of
-- the numbers).
local AZIMUTH_LABEL_MIN_RADIUS = 18
local function drawAzimuthRing(px, py, radius, color, opts)
    local ring_r = radius * 0.78
    local north = math.rad(opts and opts.north_deg or 90)
    local labelled = opts and opts.draw_label and radius >= AZIMUTH_LABEL_MIN_RADIUS
    -- Large rings get a heavier stroke so they don't read as hairlines.
    local width = radius >= 12 and 2 or (radius >= 8 and 1.5 or 1)
    sasl.gl.saveInternalLineState()
    sasl.gl.setInternalLineWidth(width)
    sasl.gl.drawCircle(px, py, ring_r, false, color)
    -- Labelled rings keep their ticks short to leave the inside to the numbers.
    local major, minor = 0.32, 0.2
    if labelled then major, minor = 0.16, 0.1 end
    for deg = 30, 330, 30 do
        local a = north + math.rad(deg)
        local inner = ring_r - ((deg % 90 == 0) and ring_r * major or ring_r * minor)
        sasl.gl.drawLine(px + inner * math.cos(a), py + inner * math.sin(a),
            px + ring_r * math.cos(a), py + ring_r * math.sin(a), color)
    end
    local mark_r = radius
    if labelled then
        local label_r = ring_r * (1 - major) - (opts.label_half or 6)
        for deg = 0, 270, 90 do
            local a = north - math.rad(deg) -- bearings run clockwise
            opts.draw_label(px + label_r * math.cos(a), py + label_r * math.sin(a), tostring(deg / 10), color)
        end
        -- The VOR/DME rectangle's half height (0.5 mark_r) runs toward the "0" and "18".
        mark_r = (label_r - (opts.label_half or 6) - 1) / 0.5
    end
    local cn, sn = math.cos(north), math.sin(north)
    local tip_r = radius * 1.3 -- short of the AIP's long arrow, so labels can sit close
    local head = math.max(2.5, math.min(8, radius * 0.3))
    local tail_r = labelled and ring_r or ring_r * 0.68 -- a labelled arrow stays clear of the "0"
    sasl.gl.drawLine(px + tail_r * cn, py + tail_r * sn, px + tip_r * cn, py + tip_r * sn, color)
    -- arrowhead: back from the tip along north, spread sideways
    local bx, by = px + (tip_r - head * 1.4) * cn, py + (tip_r - head * 1.4) * sn
    sasl.gl.drawTriangle(px + tip_r * cn, py + tip_r * sn,
        bx - head * 0.6 * sn, by + head * 0.6 * cn,
        bx + head * 0.6 * sn, by - head * 0.6 * cn, color)
    sasl.gl.drawCircle(px, py, math.max(1, math.min(2.5, radius * 0.08)), true, color)
    return north, mark_r
end
-- The caller draws its inner mark with the ring's stroke, then calls this.
local function endAzimuthRing()
    sasl.gl.restoreInternalLineState()
end

--------------------------------------------------------------------------------
-- Navaid Symbols
--------------------------------------------------------------------------------

-- VOR (azimuth ring); VOR/DME adds a rectangle squared to the north arrow.
function M.drawVORSymbol(px, py, radius, color, opts)
    local north, mark_r = drawAzimuthRing(px, py, radius, color, opts)
    if opts and opts.has_dme then
        local hw, hh = mark_r * 0.32, mark_r * 0.5
        drawRotatedOutline(px, py, { -hw, -hh, hw, -hh, hw, hh, -hw, hh }, north, color)
    end
    endAzimuthRing()
end

-- NDB / ОПРС: small ring inside an inner ring of 8 dots and an outer ring of 16.
function M.drawNDBSymbol(px, py, radius, color, opts)
    drawHaloDisc(px, py, radius + 1, opts)
    sasl.gl.drawCircle(px, py, math.max(1.5, radius * 0.26), false, color)
    local dot = math.max(1, radius * 0.13)
    for ring = 1, 2 do
        local rr = radius * (ring == 1 and 0.56 or 0.95)
        local n = ring == 1 and 8 or 16
        for i = 0, n - 1 do
            local a = (i + (ring == 1 and 0.5 or 0)) * 2 * math.pi / n
            sasl.gl.drawRectangle(px + rr * math.cos(a) - dot / 2, py + rr * math.sin(a) - dot / 2, dot, dot, color)
        end
    end
end

-- Fix: hollow equilateral triangle centred on the point.
function M.drawFIXSymbol(px, py, radius, color)
    local r = radius * 0.85
    sasl.gl.drawPolyLine({
        px, py + r,
        px - r * SQRT3_2, py - r * 0.5,
        px + r * SQRT3_2, py - r * 0.5,
        px, py + r,
    }, color)
end

-- RSBN: the bare azimuth ring, as on Soviet charts (see header).
function M.drawRSBNSymbol(px, py, radius, color, opts)
    drawAzimuthRing(px, py, radius, color, opts)
    endAzimuthRing()
end

-- VLF transmitter: the broadcasting-station symbol, a ring at the station with a mast
-- and a lightning flash on top.
function M.drawVLFSymbol(px, py, radius, color, opts)
    local ring_r = math.max(2, radius * 0.32)
    drawHaloDisc(px, py, ring_r + 1, opts)
    sasl.gl.drawCircle(px, py, ring_r, false, color)
    local top = py + radius * 1.3
    sasl.gl.drawLine(px, py + ring_r, px, top, color)
    local w = radius * 0.35
    sasl.gl.drawPolyLine({
        px - w, top + w * 0.2,
        px + w * 0.3, top - w * 0.6,
        px - w * 0.3, top - w * 1.2,
        px + w, top - w * 2.0,
    }, color)
end

-- Civil aerodrome: circle with four square tabs on the cardinal points.
function M.drawAirportSymbol(px, py, radius, color, opts)
    local r = radius * 0.6
    local w = math.max(3, radius * 0.42)         -- tab width along the ring
    local d = math.max(2, radius * 0.3)          -- tab depth, from just inside the ring outward
    local o = r - 0.5
    drawHaloDisc(px, py, r + d, opts)
    sasl.gl.drawCircle(px, py, r, false, color)
    sasl.gl.drawRectangle(px - w / 2, py + o, w, d, color)
    sasl.gl.drawRectangle(px - w / 2, py - o - d, w, d, color)
    sasl.gl.drawRectangle(px + o, py - w / 2, d, w, color)
    sasl.gl.drawRectangle(px - o - d, py - w / 2, d, w, color)
end

return M
