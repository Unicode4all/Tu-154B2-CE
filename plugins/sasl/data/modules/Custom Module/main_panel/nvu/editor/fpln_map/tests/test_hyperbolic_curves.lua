-- Offline regression checks for projection-space hyperbolic contour stitching.

HYPERBOLIC_USE_BEZIER = true
hyperbolic_layers = {}
hyperbolic_grid_state = {}

function registerMapLayer() end
function bumpLayerGen() end
function t(key) return key end

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/hyperbolics.lua")

local segments = {
    { 20, 0, 30, 0, {} },
    { 0, 0, 10, 0, {} },
    { 10.2, 0.1, 20, 0, {} }, -- within endpoint join tolerance
    { 100, 100, 110, 100, {} },
}
local paths = buildHyperbolicContourPaths(segments)
assert(#paths == 2, "connected and disconnected contours must remain separate")

local long, short = paths[1], paths[2]
if #long.segment_indices < #short.segment_indices then long, short = short, long end
assert(#long.segment_indices == 3 and #long.points == 4, "unordered connected fragments must form one path")
assert(#short.segment_indices == 1 and #short.points == 2, "isolated segment must remain available for fallback")

local seen = {}
for _, path in ipairs(paths) do
    for _, index in ipairs(path.segment_indices) do
        assert(not seen[index], "a marching-squares segment was consumed twice")
        seen[index] = true
    end
end
for i = 1, #segments do assert(seen[i], "a marching-squares segment was lost") end

local closed = buildHyperbolicContourPaths({
    { 0, 0, 10, 0, {} },
    { 10, 10, 0, 10, {} },
    { 10, 0, 10, 10, {} },
    { 0, 10, 0, 0, {} },
})
assert(#closed == 1 and #closed[1].segment_indices == 4 and #closed[1].points == 5,
    "closed contour must stitch without losing its closing segment")

local pair = {
    station1 = { id = "A" },
    station2 = { id = "H" },
    lane_count = -185,
    raw_value = 90,
    observable_km = -184.75 * 10,
}
assert(formatOmegaLOPLabel(pair, 10) == "AH-715.25",
    "measured VLF LOP must be labelled lane.centicycle (real Omega convention)")
pair.raw_value = nil
assert(formatOmegaLOPLabel(pair, 10) == "AH-715.25",
    "VLF LOP centicycle fallback must derive from the observed path difference")

-- LF conventional chart TD: the field must equal coding_sec + (d_sec-d_master)/v
-- (+ secondary-factor + ecd), i.e. the positive published-chart TD, NOT its GRI
-- complement. Drive buildPairFieldTdUs with a stub ellipsoidal distance keyed by
-- station id so d_master and d_secondary are known.
local C_KM_S = 299792.458
local dM, dW = 185.2, 463.0            -- km from the (single) node to master / secondary
-- The field builder calls geodesic.haversineDistance(node.lat, node.lon, st.lat, st.lon);
-- key the stub on the station latitude (M.lat=0, W.lat=1).
geodesic = { haversineDistance = function(_, _, slat) return slat == 0 and dM or dW end }

local lf_chain = { phase_velocity_ratio = 0.997, gri_us = 55430 }
local lf_pair = {
    station1 = { id = "M", lat = 0, lon = 0, is_master = true, coding_delay_us = 0,     ecd_us = 0 },
    station2 = { id = "W", lat = 1, lon = 0, is_master = false, coding_delay_us = 10000, ecd_us = 2.5 },
}
local lf_nodes = { { lat = 5, lon = 5 } }
local lf_values, lf_min, lf_max = buildPairFieldTdUs(lf_nodes, lf_pair, lf_chain, {})
local v = C_KM_S * lf_chain.phase_velocity_ratio
local sf = 0.025
local delayM = dM / v * 1e6 + sf * math.sqrt(dM)
local delayW = dW / v * 1e6 + sf * math.sqrt(dW)
-- conventional TD = -td_true, td_true = (delayM-delayW) + (0-10000) + (0-2.5)
local expected = -((delayM - delayW) + (0 - 10000) + (0 - 2.5))
assert(math.abs(lf_values[1] - expected) < 1e-6, "LF field must be the conventional chart TD")
assert(lf_values[1] > 0, "conventional Loran TD near/inside coverage must be positive")
-- Sanity: it is the GRI complement of the receiver's master-first td_true.
local td_true = (delayM - delayW) + (0 - 10000) + (0 - 2.5)
assert(math.abs((lf_values[1] % lf_chain.gri_us) + (td_true % lf_chain.gri_us) - lf_chain.gri_us) < 1e-6,
    "conventional TD and td_true must be GRI complements")

-- Single-pass marching squares must match a brute-force per-level scan (same
-- segments), just computed in one cell pass instead of one pass per level.
map_rt_state = { margin_x = 0, margin_y = 0 }
local ms_cols, ms_rows = 6, 6
local ms_stride = ms_cols + 1
local ms_nodes, ms_values = {}, {}
for r = 0, ms_rows do
    for c = 0, ms_cols do
        local i = r * ms_stride + c + 1
        ms_nodes[i] = { x = c * 10, y = r * 10 }
        ms_values[i] = r * 7 + c * 4 + math.sin(r * c) * 3   -- smooth, non-degenerate
    end
end
local ms_levels = {}
for lv = 4, 60, 4 do ms_levels[#ms_levels + 1] = { level = lv, style = 1, label = false } end

local function bruteCounts(levels)
    local per = {}
    for li, linfo in ipairs(levels) do
        per[li] = 0
        local L = linfo.level
        for r = 0, ms_rows - 1 do
            for c = 0, ms_cols - 1 do
                local i0 = r * ms_stride + c + 1
                local i1, i3 = i0 + 1, i0 + ms_stride
                local i2 = i3 + 1
                local v0, v1, v2, v3 = ms_values[i0], ms_values[i1], ms_values[i2], ms_values[i3]
                local mn, mx = math.min(v0, v1, v2, v3), math.max(v0, v1, v2, v3)
                if L >= mn and L <= mx then
                    local function cr(a, b) return (a < L) ~= (b < L) and math.abs(b - a) >= 1e-12 end
                    local n = 0
                    if cr(v0, v1) then n = n + 1 end
                    if cr(v1, v2) then n = n + 1 end
                    if cr(v2, v3) then n = n + 1 end
                    if cr(v3, v0) then n = n + 1 end
                    if n == 2 then per[li] = per[li] + 1 elseif n == 4 then per[li] = per[li] + 2 end
                end
            end
        end
    end
    return per
end

local ms_ctx = { x = 0, y = 0, w = 100, h = 100 }
local out_by_index, ms_labels = {}, {}
appendAllContourSegments(ms_nodes, ms_values, ms_cols, ms_rows, ms_levels, { 1, 1, 1, 1 },
    out_by_index, ms_labels, ms_ctx)
local expected = bruteCounts(ms_levels)
for li = 1, #ms_levels do
    local got = out_by_index[li] and #out_by_index[li] or 0
    assert(got == expected[li],
        string.format("single-pass level %d: got %d segs, brute expected %d", li, got, expected[li]))
end

print("test_hyperbolic_curves.lua: OK")
