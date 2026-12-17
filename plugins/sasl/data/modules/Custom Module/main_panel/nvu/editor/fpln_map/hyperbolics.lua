--------------------------------------------------------------------------------
-- Flight Planner Map - Omega / Alpha / Loran-C / Chayka grids and receiver LOPs
--------------------------------------------------------------------------------
-- The RSDN component publishes catalogue-derived chart topology plus optional
-- receiver observations in the selected indexed RSDN context. This layer reverse-projects a coarse
-- screen mesh, evaluates the scalar navigation field at each node, and extracts
-- the iso-value curves with marching squares. Fixed grids therefore remain usable
-- for manual navigation even when the receiver is off; observed LOPs are an
-- independently toggleable overlay.
--
-- Geodesy / physics (grid and LOP share one field, so a live LOP always lands on
-- its labelled grid line):
--   * Distances are spherical great-circle (geodesic.haversineDistance). Ellipsoidal
--     Vincenty was tried but is far too slow across a thousands-of-node mesh and
--     never converges near antipodal points (unavoidable for the global Omega net in
--     wide views), stalling the bake; the <0.5% gap is invisible at chart scale.
--   * VLF (Omega/Alpha) grid = geometric path-difference lanes on the free-space
--     wavelength. Skywave/PPC is deliberately NOT applied: RSDN removes it from
--     the published observable, and Omega lanes are officially defined free-space.
--   * LF (Loran-C/Chayka) grid = the conventional published-chart time difference
--     (TD, microseconds) = coding delay + secondary-factor + differential
--     propagation, i.e. the negative of the receiver model's master-first td_true.
--     The analytic secondary factor (SF = 0.025*sqrt(dist_km)) is included; the
--     tabulated per-path ASF of the two asf_ref chains is not reachable from this
--     component, so those fall back to the SF approximation (the study panel keeps
--     the tabulated refinement).
--------------------------------------------------------------------------------

local HYP_C_KM_S = 299792.458
local HYP_LF_SF_COEFF = 0.025           -- LF ground-wave secondary factor: SF_us = coeff*sqrt(dist_km)
local HYP_FAMILY_VLF = 0
local HYP_FAMILY_LF = 1
local HYP_NETWORK_OMEGA = 0
local HYP_NETWORK_ALPHA = 1
local HYP_NETWORK_LORAN_C = 2
local HYP_NETWORK_CHAYKA = 3

local function selectedRsdnShared()
    local unit = 1
    return _G.RSDN_UNITS and _G.RSDN_UNITS[unit] and _G.RSDN_UNITS[unit].shared or false
end
local HYP_MAX_MANUAL_VLF_PAIRS = 5
local HYP_OMEGA_LANE_OFFSET = 900
local HYP_LORAN_MINOR_DIV = 5
local HYP_LORAN_TARGET_MAJOR_PER_SIDE = 7
local HYP_LORAN_MAX_VISIBLE_LEVELS = 181
local HYP_CONTOUR_JOIN_TOLERANCE_PX = 0.75
local HYP_BEZIER_MAX_POINT_STEP_PX = 120
local HYP_LORAN_MAJOR_STEPS_US = { 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000 }
local HYP_PAIR_COLORS_OMEGA = {
    { 1.00, 0.82, 0.16, 0.78 },
    { 0.40, 0.90, 1.00, 0.76 },
    { 0.98, 0.48, 0.80, 0.74 },
    { 0.52, 1.00, 0.48, 0.72 },
    { 1.00, 0.58, 0.25, 0.72 },
}
local HYP_PAIR_COLORS_LORAN = {
    { 0.20, 0.95, 0.78, 0.78 },
    { 0.35, 0.72, 1.00, 0.76 },
    { 0.95, 0.62, 0.25, 0.74 },
    { 0.82, 0.48, 1.00, 0.72 },
}

local function hyperbolicLayerEnabled(id)
    for _, layer in ipairs(hyperbolic_layers) do
        if layer.id == id then return layer.enabled end
    end
    return false
end

local function hyperbolicEnabledSignature()
    local bits = {}
    for _, layer in ipairs(hyperbolic_layers) do
        bits[#bits + 1] = layer.enabled and "1" or "0"
    end
    return table.concat(bits)
end

function toggleHyperbolicLayer(layer_id)
    for _, layer in ipairs(hyperbolic_layers) do
        if layer.id == layer_id then
            layer.enabled = not layer.enabled
            hyperbolic_grid_state.enabled_signature = hyperbolicEnabledSignature()
            bumpLayerGen("hyperbolics")
            return layer.enabled
        end
    end
    return false
end

local function chartSelectorOptionLabel(key, option)
    if not option then return "?" end
    if key == "loran" or key == "chayka" then
        if type(option.gri_us) == "number" then
            return tostring(math.floor(option.gri_us / 10 + 0.5))
        end
        return tostring(option.id or "?")
    end
    return tostring(option.label or option.id or "?")
end

function hyperbolicChartSelectorLabel(key)
    local shared = selectedRsdnShared() or {}
    local requests = shared.chart_requests or {}
    local options = (shared.chart_options and shared.chart_options[key]) or {}
    local request = requests[key]
    local prefix = (key == "loran" or key == "chayka") and "GRI: " or "VLF: "

    if type(request) == "table" and (key == "omega" or key == "alpha") then
        if #request == 1 then
            for _, option in ipairs(options) do
                if option.id == request[1] then return prefix .. chartSelectorOptionLabel(key, option) end
            end
        elseif #request > 1 then
            return prefix .. tostring(#request) .. " " .. t("map.chart.selected")
        end
    elseif request then
        for _, option in ipairs(options) do
            if option.id == request then return prefix .. chartSelectorOptionLabel(key, option) end
        end
        return prefix .. tostring(request)
    end

    local label = prefix .. t("map.chart.auto")
    if key == "loran" or key == "chayka" then
        local layer = shared.chart_layers and shared.chart_layers[key]
        local chain = layer and layer.chain
        if chain and type(chain.gri_us) == "number" then
            label = label .. " (" .. tostring(math.floor(chain.gri_us / 10 + 0.5)) .. ")"
        end
    end
    return label
end

local function commitHyperbolicChartRequest(shared, key, request)
    shared.chart_requests[key] = request
    shared.chart_request_generation = (shared.chart_request_generation or 0) + 1
end

local function currentVLFSelection(shared, key)
    local selected = {}
    local request = shared.chart_requests and shared.chart_requests[key]
    if type(request) == "string" then
        selected[request] = true
    elseif type(request) == "table" then
        for _, pair_id in ipairs(request) do selected[pair_id] = true end
    end
    return selected
end

function getHyperbolicChartDropdownModel(key)
    local shared = selectedRsdnShared() or {}
    local options = (shared.chart_options and shared.chart_options[key]) or {}
    local is_vlf = key == "omega" or key == "alpha"
    local rows = {}
    local selected = is_vlf and currentVLFSelection(shared, key) or {}
    local selected_count = 0
    for _ in pairs(selected) do selected_count = selected_count + 1 end
    local request = shared.chart_requests and shared.chart_requests[key]
    rows[#rows + 1] = {
        id = false,
        label = t("map.chart.auto"),
        checked = is_vlf and selected_count == 0 or not request,
        disabled = false,
    }
    for _, option in ipairs(options) do
        local checked = is_vlf and selected[option.id] == true or request == option.id
        rows[#rows + 1] = {
            id = option.id,
            label = chartSelectorOptionLabel(key, option) ..
                ((not is_vlf and option.name) and ("  " .. tostring(option.name)) or ""),
            checked = checked,
            disabled = is_vlf and selected_count >= HYP_MAX_MANUAL_VLF_PAIRS and not checked,
        }
    end
    return {
        key = key,
        is_vlf = is_vlf,
        selected_count = selected_count,
        max_selected = HYP_MAX_MANUAL_VLF_PAIRS,
        rows = rows,
    }
end

function setHyperbolicChartAuto(key)
    local shared = selectedRsdnShared()
    if not shared then return false end
    shared.chart_requests = shared.chart_requests or {}
    if not shared.chart_requests[key] then return true end
    commitHyperbolicChartRequest(shared, key, false)
    return true
end

function toggleHyperbolicVLFPair(key, pair_id)
    local shared = selectedRsdnShared()
    if not shared or (key ~= "omega" and key ~= "alpha") then return false end
    shared.chart_requests = shared.chart_requests or {}
    local options = (shared.chart_options and shared.chart_options[key]) or {}
    local selected = currentVLFSelection(shared, key)
    if selected[pair_id] then
        selected[pair_id] = nil
    else
        local count = 0
        for _ in pairs(selected) do count = count + 1 end
        if count >= HYP_MAX_MANUAL_VLF_PAIRS then return false end
        selected[pair_id] = true
    end

    local request = {}
    for _, option in ipairs(options) do
        if selected[option.id] then request[#request + 1] = option.id end
    end
    commitHyperbolicChartRequest(shared, key, #request > 0 and request or false)
    return true
end

function selectHyperbolicGRIChain(key, chain_id)
    local shared = selectedRsdnShared()
    if not shared or (key ~= "loran" and key ~= "chayka") then return false end
    shared.chart_requests = shared.chart_requests or {}
    commitHyperbolicChartRequest(shared, key, chain_id or false)
    return true
end

local function snapshotLayerIsEnabled(snapshot)
    if not snapshot then return false end
    if snapshot.family == HYP_FAMILY_VLF and snapshot.network == HYP_NETWORK_OMEGA then
        return hyperbolicLayerEnabled("omega_grid")
    end
    if snapshot.family == HYP_FAMILY_VLF and snapshot.network == HYP_NETWORK_ALPHA then
        return hyperbolicLayerEnabled("alpha_grid")
    end
    if snapshot.family == HYP_FAMILY_LF and snapshot.network == HYP_NETWORK_LORAN_C then
        return hyperbolicLayerEnabled("loran_grid")
    end
    if snapshot.family == HYP_FAMILY_LF and snapshot.network == HYP_NETWORK_CHAYKA then
        return hyperbolicLayerEnabled("chayka_grid")
    end
    return false
end

local function lopsEnabled()
    return hyperbolicLayerEnabled("lops")
end

local function enabledChartSnapshots(shared)
    local out = {}
    local layers = shared and shared.chart_layers
    if layers then
        if hyperbolicLayerEnabled("omega_grid") and layers.omega then out[#out + 1] = layers.omega end
        if hyperbolicLayerEnabled("alpha_grid") and layers.alpha then out[#out + 1] = layers.alpha end
        if hyperbolicLayerEnabled("loran_grid") and layers.loran then out[#out + 1] = layers.loran end
        if hyperbolicLayerEnabled("chayka_grid") and layers.chayka then out[#out + 1] = layers.chayka end
    elseif snapshotLayerIsEnabled(shared) then
        out[1] = shared
    end
    return out
end

function updateHyperbolicLayerState()
    local snapshot = selectedRsdnShared()
    local generation = snapshot and (lopsEnabled() and (snapshot.lop_generation or snapshot.generation or 0) or 0) or 0
    local topology = snapshot and (snapshot.chart_topology or snapshot.topology or false) or false
    local signature = hyperbolicEnabledSignature()
    local needs_rebake = false
    if signature ~= hyperbolic_grid_state.enabled_signature then
        hyperbolic_grid_state.enabled_signature = signature
        needs_rebake = true
    end
    -- A family/network/pair transition must clear the previous render even when the
    -- newly selected receiver family has its map layer disabled.
    if topology ~= hyperbolic_grid_state.shared_topology then
        hyperbolic_grid_state.shared_topology = topology
        needs_rebake = true
    end
    if generation ~= hyperbolic_grid_state.shared_generation then
        hyperbolic_grid_state.shared_generation = generation
        if #enabledChartSnapshots(snapshot) > 0 then
            needs_rebake = true
        end
    end
    if needs_rebake then bumpLayerGen("hyperbolics") end
end

local function niceCeiling(value)
    if not value or value <= 0 then return 1 end
    local exponent = math.floor(math.log(value) / math.log(10))
    local base = 10 ^ exponent
    local fraction = value / base
    local nice
    if fraction <= 1 then nice = 1
    elseif fraction <= 2 then nice = 2
    elseif fraction <= 5 then nice = 5
    else nice = 10 end
    return nice * base
end

local function stationToken(station)
    local id = tostring(station and station.id or "?")
    if #id > 7 then id = id:sub(1, 7) end
    return id
end

local function pairToken(pair)
    return stationToken(pair.station1) .. "-" .. stationToken(pair.station2)
end

local function omegaChainToken(pair)
    local id1 = tostring(pair and pair.station1 and pair.station1.id or "?")
    local id2 = tostring(pair and pair.station2 and pair.station2.id or "?")
    return id1:sub(1, 1) .. id2:sub(1, 1)
end

local function formatOmegaLane(lane)
    local display = lane % 1000
    if display < 0 then display = display + 1000 end
    return string.format("%03d", display)
end

function formatOmegaLOPLabel(pair, wavelength_km)
    local lane_count = type(pair.lane_count) == "number" and pair.lane_count or
        math.floor((pair.observable_km or 0) / wavelength_km)
    local phase_deg = pair.raw_value
    if type(phase_deg) ~= "number" then
        phase_deg = ((pair.observable_km or 0) / wavelength_km - lane_count) * 360
    end
    phase_deg = ((phase_deg % 360) + 360) % 360
    -- Lane.centicycle (cec = hundredths of a lane), the real Omega chart/receiver
    -- convention; a cec that rounds up to 100 carries into the next lane.
    local cec = math.floor(phase_deg / 360 * 100 + 0.5)
    local lane_total = HYP_OMEGA_LANE_OFFSET + lane_count + math.floor(cec / 100)
    cec = cec % 100
    return omegaChainToken(pair) .. "-" .. formatOmegaLane(lane_total) ..
        string.format(".%02d", cec)
end

local function buildScreenGeoMesh(ctx)
    local cols = math.max(28, math.min(72, math.floor(ctx.w / 22)))
    local rows = math.max(20, math.min(54, math.floor(ctx.h / 22)))
    local dx = ctx.w / cols
    local dy = ctx.h / rows
    local reverse = getReverseProjectionFunc(map_view.projection)
    local nodes = {}
    for row = 0, rows do
        local py = ctx.y + row * dy
        for col = 0, cols do
            local px = ctx.x + col * dx
            local lat, lon = reverse(ctx.center_lat, ctx.center_lon, px, py,
                ctx.eff_center_x, ctx.eff_center_y, ctx.scale)
            local valid = type(lat) == "number" and type(lon) == "number" and
                lat == lat and lon == lon and lat >= -90 and lat <= 90
            nodes[#nodes + 1] = {
                x = px,
                y = py,
                lat = valid and lat or false,
                lon = valid and lon or false,
            }
        end
    end
    return nodes, cols, rows
end

-- Great-circle (spherical) distance in km from every mesh node to a station,
-- memoised per rebake so it is evaluated at most nodes x unique-stations times
-- regardless of how many pairs share a station. Spherical is deliberate: the mesh
-- has thousands of nodes and WGS-84 Vincenty (an iterative solve) is ~10x slower
-- and, worse, fails to converge near antipodal points -- which are unavoidable for
-- the global Omega net in wide/equator-centred views -- burning its full iteration
-- budget per node and stalling the bake. The ellipsoid/sphere gap is <0.5% here,
-- invisible at chart scale, and grid+LOP stay coincident because both use this
-- same field. haversineDistance returns km.
local function nodeDistancesToStation(nodes, station, cache)
    local key = tostring(station and station.id or "?") .. "@" ..
        tostring(station and station.lat) .. "," .. tostring(station and station.lon)
    local arr = cache[key]
    if arr then return arr end
    arr = {}
    for i, node in ipairs(nodes) do
        local d = node.lat and geodesic.haversineDistance(node.lat, node.lon, station.lat, station.lon)
        -- NaN is truthy in Lua; reject non-finite distances so one bad node cannot
        -- poison field_min/field_max and blank the whole contour set.
        if d and d == d and d < math.huge then
            arr[i] = d
        else
            arr[i] = false
        end
    end
    cache[key] = arr
    return arr
end

-- Master (VLF: whichever role) ECD does not contribute; mirror rsdn_corrections
-- getStationECDUs so the map TD matches the receiver model exactly.
local function gridStationEcdUs(station)
    if not station then return 0 end
    if station.is_master or station.role == "master" or station.role == "M" then return 0 end
    return station.ecd_us or 0
end

-- VLF field: geometric ellipsoidal path difference (km). Matches RSDN's PPC-removed
-- phase observable; iso-value curves are the free-space Omega/Alpha lanes.
local function buildPairFieldGeoKm(nodes, pair, cache)
    local s1, s2 = pair.station1, pair.station2
    if not s1 or not s2 then return {}, false, false end
    local d1 = nodeDistancesToStation(nodes, s1, cache)
    local d2 = nodeDistancesToStation(nodes, s2, cache)
    local values = {}
    local field_min, field_max = false, false
    for i, node in ipairs(nodes) do
        if node.lat and d1[i] and d2[i] then
            local value = d1[i] - d2[i]
            values[i] = value
            field_min = field_min and math.min(field_min, value) or value
            field_max = field_max and math.max(field_max, value) or value
        else
            values[i] = false
        end
    end
    return values, field_min, field_max
end

-- LF field: the conventional published-chart time difference (microseconds), i.e.
-- the negative of the receiver's master-first td_true. Mirrors
-- rsdn_corrections.calcTdoaModelUs (ellipsoidal distance + analytic secondary
-- factor + coding/ECD deltas) minus the tabulated per-path ASF that only the
-- receiver component holds. Grid and LOP both contour this field, so they coincide.
-- Module-global (not local) so the offline regression test can drive it directly.
function buildPairFieldTdUs(nodes, pair, chain, cache)
    local s1, s2 = pair.station1, pair.station2
    if not s1 or not s2 then return {}, false, false end
    local ratio = (chain and chain.phase_velocity_ratio) or 0.997
    local v = HYP_C_KM_S * ratio                          -- km/s
    local d1 = nodeDistancesToStation(nodes, s1, cache)
    local d2 = nodeDistancesToStation(nodes, s2, cache)
    local coding_delta = (s1.coding_delay_us or 0) - (s2.coding_delay_us or 0)
    local ecd_delta = gridStationEcdUs(s1) - gridStationEcdUs(s2)
    local bias_delta_us = coding_delta + ecd_delta
    local values = {}
    local field_min, field_max = false, false
    for i, node in ipairs(nodes) do
        if node.lat and d1[i] and d2[i] then
            local delay1 = d1[i] / v * 1e6 + HYP_LF_SF_COEFF * math.sqrt(d1[i])
            local delay2 = d2[i] / v * 1e6 + HYP_LF_SF_COEFF * math.sqrt(d2[i])
            local td_true = (delay1 - delay2) + bias_delta_us
            local value = -td_true                        -- conventional chart TD (us)
            values[i] = value
            field_min = field_min and math.min(field_min, value) or value
            field_max = field_max and math.max(field_max, value) or value
        else
            values[i] = false
        end
    end
    return values, field_min, field_max
end

local function appendOmegaLevels(pair, field_min, field_max)
    local levels = {}
    local freq_khz = type(pair.freq_khz) == "number" and pair.freq_khz or
        (pair.station1 and pair.station1.freq_khz) or 10.2
    freq_khz = math.max(1, freq_khz)
    -- Omega lanes are defined on the free-space wavelength (c/f); the chain's
    -- phase_velocity_ratio is a propagation correction, not a lane-width factor,
    -- and is intentionally not applied here.
    local wavelength_km = HYP_C_KM_S / (freq_khz * 1000)
    local target_multiple = math.max(1, niceCeiling((field_max - field_min) / 16 / wavelength_km))
    local first_lane = math.ceil(field_min / wavelength_km - 1e-9)
    local last_lane = math.floor(field_max / wavelength_km + 1e-9)
    first_lane = math.ceil(first_lane / target_multiple) * target_multiple
    local chain_token = omegaChainToken(pair)
    local count = 0
    for lane_count = first_lane, last_lane, target_multiple do
        if count >= 36 then break end
        local lane = HYP_OMEGA_LANE_OFFSET + lane_count
        local major = lane % 5 == 0
        levels[#levels + 1] = {
            level = lane_count * wavelength_km,
            style = major and 2 or 1,
            label = chain_token .. "-" .. formatOmegaLane(lane),
        }
        count = count + 1
    end
    return levels
end

local function appendOmegaLOP(pair, field_min, field_max)
    if type(pair.observable_km) ~= "number" or pair.observable_km < field_min or pair.observable_km > field_max then
        return false
    end
    local freq_khz = type(pair.freq_khz) == "number" and pair.freq_khz or
        (pair.station1 and pair.station1.freq_khz) or 10.2
    local wavelength_km = HYP_C_KM_S / (math.max(1, freq_khz) * 1000)
    return {
        level = pair.observable_km,
        style = 3,
        label = formatOmegaLOPLabel(pair, wavelength_km),
    }
end

local function normalizeTD(value, gri_us)
    if type(gri_us) ~= "number" or gri_us <= 0 then return value end
    return ((value % gri_us) + gri_us) % gri_us
end

local function formatLoranGRI(gri_us)
    if type(gri_us) ~= "number" or gri_us <= 0 then return "----" end
    return tostring(math.floor(gri_us / 10 + 0.5))
end

local function formatLoranTD(raw_us, gri_us)
    if type(raw_us) ~= "number" then return "-----" end
    local value = normalizeTD(raw_us, gri_us)
    local rounded = math.floor(value + 0.5)
    local width = rounded >= 100000 and 6 or 5
    return string.format("%0" .. tostring(width) .. "d", rounded)
end

local function loranStationToken(pair)
    local s1 = pair and pair.station1
    local s2 = pair and pair.station2
    if s1 and s1.is_master and s2 and s2.id then return tostring(s2.id) end
    if s2 and s2.is_master and s1 and s1.id then return tostring(s1.id) end
    if s2 and s2.id then return tostring(s2.id) end
    return tostring((s1 and s1.id) or "?")
end

local function buildLoranLabel(pair, td_us, gri_us)
    -- Published Loran/Chayka chart convention (also used by the RSDN study panel):
    -- GRI in tens of microseconds, secondary designator, modulo TD in microseconds.
    -- td_us is the conventional (positive) chart TD, i.e. -td_true of the model.
    return string.format("%s-%s-%s", formatLoranGRI(gri_us),
        loranStationToken(pair), formatLoranTD(td_us, gri_us))
end

-- Snap a raw microsecond step up to the nearest chart-friendly value.
local function snapLoranStepUs(raw_step_us)
    for _, step_us in ipairs(HYP_LORAN_MAJOR_STEPS_US) do
        if step_us >= raw_step_us then return step_us end
    end
    local max_step = HYP_LORAN_MAJOR_STEPS_US[#HYP_LORAN_MAJOR_STEPS_US]
    return math.max(max_step, math.ceil(raw_step_us / max_step) * max_step)
end

-- The LF field is already the conventional chart TD in microseconds, so levels are
-- stepped directly in us. The step is sized from the ACTUAL field span (not the km
-- viewport): off the baseline the TD gradient is far smaller than 1 us per phase-km,
-- so a viewport-derived step overshoots the field's whole span at wide zoom and
-- starves the lattice of contour levels (the map then renders nothing). map_range_km
-- is retained for signature compatibility but no longer drives the step.
local function appendLoranLevels(pair, chain, field_min, field_max, range_km)
    local levels = {}
    local span_us = math.max(0, field_max - field_min)
    if span_us <= 0 then return levels end
    -- Aim for ~2*TARGET_MAJOR_PER_SIDE major lines across whatever TD range is visible.
    local target_major = math.max(2, HYP_LORAN_TARGET_MAJOR_PER_SIDE * 2)
    local major_us = snapLoranStepUs(span_us / target_major)
    local base_minor_us = major_us / HYP_LORAN_MINOR_DIV
    local requested_levels = span_us / math.max(base_minor_us, 1e-9) + 1
    local minor_multiple = math.max(1, niceCeiling(requested_levels / HYP_LORAN_MAX_VISIBLE_LEVELS))
    local minor_us = base_minor_us * minor_multiple
    local first_index = math.ceil(field_min / minor_us - 1e-9)
    local last_index = math.floor(field_max / minor_us + 1e-9)
    local visible_level_count = math.max(1, last_index - first_index + 1)
    local major_period = minor_multiple % HYP_LORAN_MINOR_DIV == 0 and 1 or HYP_LORAN_MINOR_DIV
    local visible_major_count = math.max(1, visible_level_count / major_period)
    local label_stride = math.max(1, math.ceil(visible_major_count / 8))
    local visible_major_index = 0

    for raw_index = first_index, last_index do
        local td_us = raw_index * minor_us
        local major_index = td_us / major_us
        local major = math.abs(major_index - math.floor(major_index + 0.5)) < 1e-6
        if major then visible_major_index = visible_major_index + 1 end
        local label_neighbor = major and visible_major_index % label_stride == 0
        levels[#levels + 1] = {
            level = td_us,
            style = major and 2 or 1,
            label = label_neighbor and buildLoranLabel(pair, td_us, chain and chain.gri_us or false) or false,
        }
    end
    return levels
end

local function appendLoranLOP(pair, chain, field_min, field_max)
    local raw = type(pair.raw_value) == "number" and pair.raw_value or pair.raw_td_mod_us
    if type(raw) ~= "number" then return false end
    -- The receiver reports td_true; the chart TD is its negative. Fold by whole GRIs
    -- to the representable hyperbola inside the field's extent (nearest-lane
    -- disambiguation, exactly as a real receiver resolves the GRI ambiguity).
    local td_us = -raw
    local gri_us = chain and chain.gri_us
    if type(gri_us) == "number" and gri_us > 0 then
        while td_us < field_min do td_us = td_us + gri_us end
        while td_us > field_max do td_us = td_us - gri_us end
    end
    if td_us < field_min or td_us > field_max then return false end
    return {
        level = td_us,
        style = 3,
        label = buildLoranLabel(pair, td_us, gri_us or false),
    }
end

local function clipLineToRect(x1, y1, x2, y2, x, y, w, h)
    local dx, dy = x2 - x1, y2 - y1
    local t0, t1 = 0, 1
    local p = { -dx, dx, -dy, dy }
    local q = { x1 - x, x + w - x1, y1 - y, y + h - y1 }
    for i = 1, 4 do
        if math.abs(p[i]) < 1e-12 then
            if q[i] < 0 then return false end
        else
            local r = q[i] / p[i]
            if p[i] < 0 then
                if r > t1 then return false end
                if r > t0 then t0 = r end
            else
                if r < t0 then return false end
                if r < t1 then t1 = r end
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

local function projectGridStation(ctx, station)
    if not (station and type(station.lat) == "number" and type(station.lon) == "number") then return false end
    local project = getProjectionFunc(map_view.projection)
    local px, py = project(ctx.center_lat, ctx.center_lon, station.lat, station.lon,
        ctx.eff_center_x, ctx.eff_center_y, ctx.scale)
    if type(px) ~= "number" or type(py) ~= "number" or px ~= px or py ~= py then return false end
    return px, py
end

local function drawPairGeometry(ctx, pairs, palette)
    local stations = {}
    local seen = {}

    sasl.gl.saveInternalLineState()
    sasl.gl.setInternalLineWidth(2.0)
    for pair_index, pair in ipairs(pairs) do
        local color = palette[(pair_index - 1) % #palette + 1]
        local x1, y1 = projectGridStation(ctx, pair.station1)
        local x2, y2 = projectGridStation(ctx, pair.station2)
        if x1 and x2 then
            local cx1, cy1, cx2, cy2 = clipLineToRect(x1, y1, x2, y2, ctx.x, ctx.y, ctx.w, ctx.h)
            if cx1 then
                sasl.gl.drawLine(cx1, cy1, cx2, cy2, { color[1], color[2], color[3], 0.72 })
            end
        end

        for _, station in ipairs({ pair.station1, pair.station2 }) do
            local key = tostring(station and station.id or "?")
            if station and not seen[key] then
                seen[key] = true
                stations[#stations + 1] = station
            end
        end
    end
    sasl.gl.restoreInternalLineState()

    for _, station in ipairs(stations) do
        local sx, sy = projectGridStation(ctx, station)
        if sx then
            local draw_x = math.max(ctx.x + 5, math.min(ctx.x + ctx.w - 5, sx))
            local draw_y = math.max(ctx.y + 5, math.min(ctx.y + ctx.h - 5, sy))
            local is_master = station.is_master or station.role == "master"
            local marker = is_master and { 0.38, 1.00, 0.48, 1.0 } or { 1.00, 0.82, 0.20, 1.0 }
            local radius = is_master and 5 or 4
            sasl.gl.drawCircle(draw_x, draw_y, radius + 1, true, { 0.01, 0.02, 0.03, 0.95 })
            sasl.gl.drawCircle(draw_x, draw_y, radius, true, marker)

            local align_right = draw_x > ctx.x + ctx.w - 75
            local text_x = align_right and draw_x - 7 or draw_x + 7
            drawMapText(font, text_x, draw_y - 3, stationToken(station), 9, false, false,
                align_right and TEXT_ALIGN_RIGHT or TEXT_ALIGN_LEFT, marker)
        end
    end
end

local function edgeIntersection(level, a, b, na, nb)
    if (a < level) == (b < level) then return false end
    local denom = b - a
    if math.abs(denom) < 1e-12 then return false end
    local t = (level - a) / denom
    return {
        x = na.x + (nb.x - na.x) * t,
        y = na.y + (nb.y - na.y) * t,
    }
end

local function segmentLengthSquared(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx * dx + dy * dy
end

-- Single-pass marching squares. `levels` must be sorted ascending by `.level`.
-- Each mesh cell is visited once; a binary search restricts work to the levels that
-- actually cross the cell, cutting cost from O(levels x cells) to O(cells + crossings)
-- (the old per-level rescan was the dominant rebake cost for dense grids). Segments
-- are accumulated per level index into `out_by_index`; one label per level (nearest
-- the viewport centre) is appended to `labels`. Module-global for the offline test.
function appendAllContourSegments(nodes, values, cols, rows, levels, color, out_by_index, labels, ctx)
    local nlevels = #levels
    if nlevels == 0 then return end
    local stride = cols + 1
    local center_x = ctx.x + ctx.w * 0.5
    local center_y = ctx.y + ctx.h * 0.5
    local margin_x = math.max(30, map_rt_state.margin_x or 0)
    local margin_y = math.max(25, map_rt_state.margin_y or 0)
    local min_x, max_x = ctx.x + margin_x, ctx.x + ctx.w - margin_x
    local min_y, max_y = ctx.y + margin_y, ctx.y + ctx.h - margin_y
    local label_best = {}

    -- first index whose level >= value (levels ascending)
    local function lowerBound(value)
        local lo, hi = 1, nlevels + 1
        while lo < hi do
            local mid = math.floor((lo + hi) * 0.5)
            if levels[mid].level < value then lo = mid + 1 else hi = mid end
        end
        return lo
    end

    local function addSeg(segs, idx, level_info, a, b)
        segs[#segs + 1] = { a.x, a.y, b.x, b.y, color }
        if level_info.label then
            local mx, my = (a.x + b.x) * 0.5, (a.y + b.y) * 0.5
            if mx > min_x and mx < max_x and my > min_y and my < max_y then
                local dx, dy = mx - center_x, my - center_y
                local dist = dx * dx + dy * dy
                local lb = label_best[idx]
                if not lb or dist < lb.dist then label_best[idx] = { x = mx, y = my, dist = dist } end
            end
        end
    end

    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            local i0 = row * stride + col + 1
            local i1 = i0 + 1
            local i3 = i0 + stride
            local i2 = i3 + 1
            local v0, v1, v2, v3 = values[i0], values[i1], values[i2], values[i3]
            if v0 and v1 and v2 and v3 then
                local cell_min = math.min(v0, v1, v2, v3)
                local cell_max = math.max(v0, v1, v2, v3)
                local n0, n1, n2, n3 = nodes[i0], nodes[i1], nodes[i2], nodes[i3]
                local idx = lowerBound(cell_min)
                while idx <= nlevels do
                    local level_info = levels[idx]
                    local level = level_info.level
                    if level > cell_max then break end
                    local points = {}
                    local p = edgeIntersection(level, v0, v1, n0, n1); if p then points[#points + 1] = p end
                    p = edgeIntersection(level, v1, v2, n1, n2); if p then points[#points + 1] = p end
                    p = edgeIntersection(level, v2, v3, n2, n3); if p then points[#points + 1] = p end
                    p = edgeIntersection(level, v3, v0, n3, n0); if p then points[#points + 1] = p end

                    local segs = out_by_index[idx]
                    if not segs then segs = {}; out_by_index[idx] = segs end
                    if #points == 2 then
                        addSeg(segs, idx, level_info, points[1], points[2])
                    elseif #points == 4 then
                        local pa = segmentLengthSquared(points[1], points[2]) + segmentLengthSquared(points[3], points[4])
                        local pb = segmentLengthSquared(points[1], points[4]) + segmentLengthSquared(points[2], points[3])
                        if pa <= pb then
                            addSeg(segs, idx, level_info, points[1], points[2]); addSeg(segs, idx, level_info, points[3], points[4])
                        else
                            addSeg(segs, idx, level_info, points[1], points[4]); addSeg(segs, idx, level_info, points[2], points[3])
                        end
                    end
                    idx = idx + 1
                end
            end
        end
    end

    for idx = 1, nlevels do
        local lb = label_best[idx]
        if lb then
            labels[#labels + 1] = { x = lb.x, y = lb.y, text = levels[idx].label, color = color }
        end
    end
end

-- Reassemble unordered marching-squares fragments into projection-space paths.
-- Returned segment indices let the renderer fall back path-by-path without
-- recomputing or losing any part of the original contour.
function buildHyperbolicContourPaths(segments)
    local tolerance = HYP_CONTOUR_JOIN_TOLERANCE_PX
    local tolerance_sq = tolerance * tolerance
    local buckets = {}
    local used = {}

    local function bucketCoords(x, y)
        return math.floor(x / tolerance), math.floor(y / tolerance)
    end
    local function bucketKey(bx, by)
        return tostring(bx) .. ":" .. tostring(by)
    end
    local function addEndpoint(segment_index, endpoint, x, y)
        local bx, by = bucketCoords(x, y)
        local key = bucketKey(bx, by)
        local bucket = buckets[key]
        if not bucket then bucket = {}; buckets[key] = bucket end
        bucket[#bucket + 1] = { segment_index = segment_index, endpoint = endpoint, x = x, y = y }
    end
    for i, segment in ipairs(segments or {}) do
        addEndpoint(i, 1, segment[1], segment[2])
        addEndpoint(i, 2, segment[3], segment[4])
    end

    local function findNext(x, y)
        local base_x, base_y = bucketCoords(x, y)
        local best, best_dist = false, tolerance_sq
        for by = base_y - 1, base_y + 1 do
            for bx = base_x - 1, base_x + 1 do
                for _, endpoint in ipairs(buckets[bucketKey(bx, by)] or {}) do
                    if not used[endpoint.segment_index] then
                        local dx, dy = endpoint.x - x, endpoint.y - y
                        local dist = dx * dx + dy * dy
                        if dist <= best_dist then
                            best, best_dist = endpoint, dist
                        end
                    end
                end
            end
        end
        return best
    end

    local paths = {}
    for start_index, segment in ipairs(segments or {}) do
        if not used[start_index] then
            used[start_index] = true
            local path = {
                points = { { x = segment[1], y = segment[2] }, { x = segment[3], y = segment[4] } },
                segment_indices = { start_index },
            }

            local function extend(at_head)
                while true do
                    local point = at_head and path.points[1] or path.points[#path.points]
                    local endpoint = findNext(point.x, point.y)
                    if not endpoint then break end
                    local next_segment = segments[endpoint.segment_index]
                    used[endpoint.segment_index] = true
                    local other
                    if endpoint.endpoint == 1 then
                        other = { x = next_segment[3], y = next_segment[4] }
                    else
                        other = { x = next_segment[1], y = next_segment[2] }
                    end
                    if at_head then
                        table.insert(path.points, 1, other)
                        table.insert(path.segment_indices, 1, endpoint.segment_index)
                    else
                        path.points[#path.points + 1] = other
                        path.segment_indices[#path.segment_indices + 1] = endpoint.segment_index
                    end
                end
            end

            extend(false)
            extend(true)
            paths[#paths + 1] = path
        end
    end
    return paths
end

local function hyperbolicBezierPathIsValid(path)
    if not path or #path.points < 3 or #path.segment_indices + 1 ~= #path.points then return false end
    for i, point in ipairs(path.points) do
        if type(point.x) ~= "number" or type(point.y) ~= "number" or point.x ~= point.x or point.y ~= point.y then
            return false
        end
        if i > 1 then
            local previous = path.points[i - 1]
            local dx, dy = point.x - previous.x, point.y - previous.y
            if dx * dx + dy * dy > HYP_BEZIER_MAX_POINT_STEP_PX * HYP_BEZIER_MAX_POINT_STEP_PX then
                return false
            end
        end
    end
    return true
end

local function drawRawHyperbolicSegments(segments, color, indices)
    if indices then
        for _, index in ipairs(indices) do
            local segment = segments[index]
            sasl.gl.drawLine(segment[1], segment[2], segment[3], segment[4], color)
        end
    else
        for _, segment in ipairs(segments) do
            sasl.gl.drawLine(segment[1], segment[2], segment[3], segment[4], color)
        end
    end
end

local function drawHyperbolicContour(segments, color, line_width)
    if not HYPERBOLIC_USE_BEZIER then
        drawRawHyperbolicSegments(segments, color)
        return
    end
    local paths = buildHyperbolicContourPaths(segments)
    if #paths == 0 then
        drawRawHyperbolicSegments(segments, color)
        return
    end
    for _, path in ipairs(paths) do
        if hyperbolicBezierPathIsValid(path) then
            drawBezierCurve(path.points, color, false, line_width)
        else
            drawRawHyperbolicSegments(segments, color, path.segment_indices)
        end
    end
end

local function labelsOverlap(a, b)
    return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

local function drawHyperbolicLabels(labels)
    local occupied = {}
    for _, label in ipairs(labels) do
        local label_w = #label.text * 5.8 + 7
        local rect = { x = label.x - label_w * 0.5, y = label.y - 7, w = label_w, h = 13 }
        local clear = true
        for _, other in ipairs(occupied) do
            if labelsOverlap(rect, other) then clear = false; break end
        end
        if clear then
            sasl.gl.drawRectangle(rect.x, rect.y, rect.w, rect.h, { 0.015, 0.025, 0.035, 0.92 })
            drawMapText(font, label.x, label.y - 3, label.text, 9, false, false, TEXT_ALIGN_CENTER,
                { label.color[1], label.color[2], label.color[3], 1.0 })
            occupied[#occupied + 1] = rect
        end
    end
end

-- Set HYPERBOLIC_DEBUG = true (e.g. from the SASL console) to log one line per bake
-- with projection, node validity and segment count -- used to localise render issues
-- that only appear in-sim (e.g. a projection where the grid does not show).
HYPERBOLIC_DEBUG = false

-- Baked layer body (registered below); the registry wraps it in the clip + mask.
local function renderLayerHyperbolics(ctx)
    local dbg_t0 = HYPERBOLIC_DEBUG and os.clock() or 0
    local dbg_valid_nodes, dbg_total_nodes, dbg_segments = 0, 0, 0
    local snapshots = enabledChartSnapshots(selectedRsdnShared())
    if #snapshots > 0 then
        local nodes, cols, rows = buildScreenGeoMesh(ctx)
        local labels = {}
        local visible_range_km = (ctx.approx_deg_range or 0) * 111
        -- One node->station distance cache shared across every pair and LOP of this
        -- rebake (spherical great-circle; see nodeDistancesToStation).
        local dist_cache = {}
        if HYPERBOLIC_DEBUG then
            dbg_total_nodes = #nodes
            for _, n in ipairs(nodes) do if n.lat then dbg_valid_nodes = dbg_valid_nodes + 1 end end
        end

        for _, snapshot in ipairs(snapshots) do
            local contours = { {}, {}, {} }
            local is_phase = snapshot.family == HYP_FAMILY_VLF
            local palette = is_phase and HYP_PAIR_COLORS_OMEGA or HYP_PAIR_COLORS_LORAN
            local function buildField(pair)
                if is_phase then return buildPairFieldGeoKm(nodes, pair, dist_cache) end
                return buildPairFieldTdUs(nodes, pair, snapshot.chain, dist_cache)
            end

            -- The chart grid is derived only from the station catalogue. Its
            -- absolute lanes/TDs remain available with the receiver switched off.
            for pair_index, pair in ipairs(snapshot.pairs or {}) do
                local values, field_min, field_max = buildField(pair)
                if field_min and field_max and field_max - field_min > 0.01 then
                    local levels = is_phase and appendOmegaLevels(pair, field_min, field_max) or
                        appendLoranLevels(pair, snapshot.chain, field_min, field_max, visible_range_km)
                    local color = palette[(pair_index - 1) % #palette + 1]
                    local out_by_index = {}
                    appendAllContourSegments(nodes, values, cols, rows, levels, color, out_by_index, labels, ctx)
                    for idx, level_info in ipairs(levels) do
                        local segs = out_by_index[idx]
                        if segs and #segs > 0 then
                            contours[level_info.style][#contours[level_info.style] + 1] = {
                                segments = segs,
                                color = color,
                            }
                        end
                    end
                end
            end

            -- Receiver observations are separate, exact LOP overlays. They do
            -- not anchor or otherwise alter the fixed navigation grid.
            if lopsEnabled() then
                for lop_index, pair in ipairs(snapshot.lops or {}) do
                    local values, field_min, field_max = buildField(pair)
                    if field_min and field_max and field_max - field_min > 0.01 then
                        local level = is_phase and appendOmegaLOP(pair, field_min, field_max) or
                            appendLoranLOP(pair, snapshot.chain, field_min, field_max)
                        if level then
                            local color = palette[(lop_index - 1) % #palette + 1]
                            local out_by_index = {}
                            appendAllContourSegments(nodes, values, cols, rows, { level }, color,
                                out_by_index, labels, ctx)
                            local segs = out_by_index[1]
                            if segs and #segs > 0 then
                                contours[level.style][#contours[level.style] + 1] = {
                                    segments = segs,
                                    color = color,
                                }
                            end
                        end
                    end
                end
            end

            sasl.gl.saveInternalLineState()
            for style = 1, 3 do
                local line_width
                local alpha
                if is_phase then
                    line_width = style == 1 and 1.25 or (style == 2 and 2.15 or 3.25)
                    alpha = style == 1 and 0.58 or (style == 2 and 0.92 or 1.0)
                else
                    line_width = style == 1 and 1.0 or (style == 2 and 1.35 or 2.5)
                    alpha = style == 1 and 0.30 or (style == 2 and 0.55 or 0.98)
                end
                sasl.gl.setInternalLineWidth(line_width)
                for _, contour in ipairs(contours[style]) do
                    local c = contour.color
                    if HYPERBOLIC_DEBUG then dbg_segments = dbg_segments + #contour.segments end
                    drawHyperbolicContour(contour.segments,
                        { c[1], c[2], c[3], alpha }, line_width)
                end
            end
            sasl.gl.restoreInternalLineState()
            drawPairGeometry(ctx, snapshot.pairs or {}, palette)
        end

        drawHyperbolicLabels(labels)
    end
    if HYPERBOLIC_DEBUG then
        sasl.logInfo(string.format(
            "[hyperbolics] proj=%s snapshots=%d nodes=%d/%d segs=%d %.1fms",
            tostring(map_view.projection), #snapshots, dbg_valid_nodes, dbg_total_nodes,
            dbg_segments, (os.clock() - dbg_t0) * 1000))
    end
    return true
end

registerMapLayer({
    id = "hyperbolics",
    z = 30,
    bake_priority = 2,
    draw = renderLayerHyperbolics,
})
