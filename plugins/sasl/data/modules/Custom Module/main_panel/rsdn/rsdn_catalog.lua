rsdn_catalog = {}
-- RSDN Unified Navigation Catalog
-- Loads network/chain/station datasets for VLF phase and LF TDoA families.

-- The map component already includes nav_funcs.lua.

local path = sasl.getAircraftPath()
local DATA_ROOT = path .. "/plugins/sasl/data/modules/Custom Module/main_panel/rsdn/rsdn_data"

-- New network IDs (public core API)
local NETWORK_OMEGA = 0
local NETWORK_ALPHA = 1
local NETWORK_LORAN_C = 2
local NETWORK_CHAYKA = 3

-- Family IDs
local FAMILY_VLF_PHASE = 0
local FAMILY_LF_TDOA = 1

local meta = nil
local networks = {}
local networks_by_id = {}
local networks_by_key = {}
local validation_report = {}

local function addIssue(msg)
    table.insert(validation_report, msg)
    print("RSDN Catalog: VALIDATION: " .. msg)
end

local function shallowCopy(tbl)
    local out = {}
    for k, v in pairs(tbl or {}) do
        out[k] = v
    end
    return out
end

local function loadLuaTable(full_path)
    local chunk, err = loadfile(full_path)
    if not chunk then
        print("RSDN Catalog: loadfile failed: " .. tostring(full_path) .. " (" .. tostring(err) .. ")")
        return nil
    end

    local ok, data = pcall(chunk)
    if not ok then
        print("RSDN Catalog: chunk execution failed: " .. tostring(full_path) .. " (" .. tostring(data) .. ")")
        return nil
    end

    if type(data) ~= "table" then
        print("RSDN Catalog: dataset is not a table: " .. tostring(full_path))
        return nil
    end

    return data
end

local function distanceKm(lat1, lon1, lat2, lon2)
    local dist_nm = calcGeodesicDistance(lat1, lon1, lat2, lon2)
    return dist_nm * 1.852
end

local function lonInRange(lon, lon_min, lon_max)
    if lon_min <= lon_max then
        return lon >= lon_min and lon <= lon_max
    end

    -- Dateline-wrapping bbox
    return lon >= lon_min or lon <= lon_max
end

local function pointInBBox(lat, lon, bbox)
    if not bbox then return true end
    if lat < (bbox.lat_min or -90) or lat > (bbox.lat_max or 90) then
        return false
    end
    return lonInRange(lon, bbox.lon_min or -180, bbox.lon_max or 180)
end

local function normalizeStation(station, chain)
    local st = shallowCopy(station)
    st.active = st.active ~= false
    st.tx_power_kw = st.tx_power_kw or st.power_kw or 10
    st.power_kw = st.tx_power_kw
    st.is_master = st.is_master or st.role == "master" or st.role == "M"
    if chain and chain.family_id == FAMILY_LF_TDOA then
        st.coding_delay_us = st.coding_delay_us or 0
        if st.ecd_us == nil then st.ecd_us = 0 end
        st.rf_group_delay_us = st.rf_group_delay_us or 0
        st.rf_pattern_bias_db = st.rf_pattern_bias_db or 0
        -- Transmitted pulse format is a published per-station constant: joint
        -- Chayka/Loran-C chains mix formats. Station > chain > network default.
        st.pulse_shape = st.pulse_shape or chain.pulse_shape
        st.group_format = st.group_format or chain.group_format
    end

    if not st.freq_khz and chain and chain.frequencies and chain.frequencies[1] then
        st.freq_khz = chain.frequencies[1].freq_khz
    end

    return st
end

local function normalizeChain(chain, network_def, chain_index)
    local out = shallowCopy(chain)
    out.id = out.id or ("CHAIN_" .. tostring(chain_index))
    out.name = out.name or out.id
    out.network_id = network_def.id
    out.network_key = network_def.key
    out.network_name = network_def.name
    out.family_id = network_def.family
    out.family = out.family or (network_def.family == FAMILY_VLF_PHASE and "vlf_phase" or "lf_tdoa")
    out.measurement_model = out.measurement_model or (network_def.family == FAMILY_VLF_PHASE and "phase" or "tdoa")
    out.max_range_km = out.max_range_km or 15000
    out.base_sigma_km = out.base_sigma_km or (network_def.family == FAMILY_VLF_PHASE and 4.0 or 0.4)
    out.phase_velocity_ratio = out.phase_velocity_ratio or 0.997
    if network_def.family == FAMILY_LF_TDOA then
        out.carrier_freq_hz = out.carrier_freq_hz or 100000
        -- Gates for the carrier-cycle receiver model (all in microseconds):
        -- acq_gate: envelope std-dev required to leave search
        -- track_gate: cycle-locked TD vs envelope divergence that flags a slip
        -- cycle_id_gate: envelope residual to accept a cycle candidate
        out.acq_gate_us = out.acq_gate_us or 6.0
        out.track_gate_us = out.track_gate_us or 7.0
        out.cycle_id_gate_us = out.cycle_id_gate_us or 4.0
        out.rf_rx_threshold_db = out.rf_rx_threshold_db or 8
        out.rf_multipath_base_us = out.rf_multipath_base_us or 16
        out.rf_multipath_decay_km = out.rf_multipath_decay_km or 1600
        out.rf_detector_floor_us = out.rf_detector_floor_us or 0.45
        local chayka = network_def.key == "chayka"
        out.pulse_shape = out.pulse_shape or (chayka and "chayka_std" or "loran_c")
        out.group_format = out.group_format or (chayka and "chayka" or "loran_c")
    end
    -- Chains whose essential timing is unknown stay in the catalog (selector
    -- indices are stable) but are never auto-selected, tracked or charted.
    out.supported = out.supported ~= false
    out.frequencies = out.frequencies or {}
    out.stations = out.stations or {}
    out.station_by_id = {}
    out.chain_index = chain_index

    for i = 1, #out.stations do
        out.stations[i] = normalizeStation(out.stations[i], out)
        out.station_by_id[out.stations[i].id] = out.stations[i]
    end

    return out
end

local LF_PULSE_SHAPES = { loran_c = true, chayka_std = true }
local LF_GROUP_FORMATS = { loran_c = true, chayka = true }

local function validateChain(network, nchain)
    local seen_ids = {}
    for _, st in ipairs(nchain.stations or {}) do
        if seen_ids[st.id] then
            addIssue(string.format("%s/%s: duplicate station id '%s'",
                tostring(network.key), tostring(nchain.id), tostring(st.id)))
        end
        seen_ids[st.id] = true
    end

    if nchain.family_id == FAMILY_LF_TDOA then
        local has_master = false
        for _, st in ipairs(nchain.stations or {}) do
            if st.is_master then
                has_master = true
                break
            end
        end
        if not has_master then
            addIssue(string.format("%s/%s: TDoA chain has no master station",
                tostring(network.key), tostring(nchain.id)))
        end

        for _, st in ipairs(nchain.stations or {}) do
            if not LF_PULSE_SHAPES[st.pulse_shape] or not LF_GROUP_FORMATS[st.group_format] then
                addIssue(string.format("%s/%s: station '%s' has unknown pulse format %s/%s",
                    tostring(network.key), tostring(nchain.id), tostring(st.id),
                    tostring(st.pulse_shape), tostring(st.group_format)))
            end
        end

        -- A secondary without a positive emission delay would transmit on top
        -- of the master; such a chain cannot be a working configuration.
        if nchain.supported then
            for _, st in ipairs(nchain.stations or {}) do
                if not st.is_master and st.active and (st.coding_delay_us or 0) <= 0 then
                    addIssue(string.format("%s/%s: secondary '%s' has no emission delay; chain marked unsupported",
                        tostring(network.key), tostring(nchain.id), tostring(st.id)))
                    nchain.supported = false
                    nchain.unsupported_reason = nchain.unsupported_reason or "missing emission delays"
                end
            end
        end
    end
end

local function loadAll()
    meta = loadLuaTable(DATA_ROOT .. "/catalog.lua")
    if not meta then
        meta = { version = 0, networks = {} }
    end

    networks = {}
    networks_by_id = {}
    networks_by_key = {}
    validation_report = {}

    for _, net in ipairs(meta.networks or {}) do
        local dataset = loadLuaTable(DATA_ROOT .. "/networks/" .. tostring(net.dataset) .. ".lua")
        if dataset and dataset.chains then
            local network = {
                id = net.id,
                key = net.key,
                name = net.name,
                family = net.family,
                dataset = net.dataset,
                default_chain = net.default_chain,
                chains = {},
                chain_by_id = {}
            }

            for i, chain in ipairs(dataset.chains) do
                local nchain = normalizeChain(chain, net, i)

                -- Resolve optional ASF dataset for TDoA chains.
                if nchain.asf_ref then
                    local asf_file = DATA_ROOT .. "/asf/" .. tostring(nchain.asf_ref) .. ".lua"
                    nchain.asf = loadLuaTable(asf_file)
                    if not nchain.asf then
                        addIssue(string.format("%s/%s: asf_ref '%s' does not resolve to a loadable file",
                            tostring(network.key), tostring(nchain.id), tostring(nchain.asf_ref)))
                    end
                end

                validateChain(network, nchain)
                table.insert(network.chains, nchain)
                network.chain_by_id[nchain.id] = nchain
            end

            if network.default_chain and not network.chain_by_id[network.default_chain] then
                addIssue(string.format("%s: default_chain '%s' does not exist (falling back to '%s')",
                    tostring(network.key), tostring(network.default_chain),
                    tostring(network.chains[1] and network.chains[1].id)))
                network.default_chain = network.chains[1] and network.chains[1].id or nil
            end
            if not network.default_chain and network.chains[1] then
                network.default_chain = network.chains[1].id
            end
            local default = network.chain_by_id[network.default_chain]
            if default and not default.supported then
                addIssue(string.format("%s: default_chain '%s' is unsupported",
                    tostring(network.key), tostring(network.default_chain)))
                for _, candidate in ipairs(network.chains) do
                    if candidate.supported then
                        network.default_chain = candidate.id
                        break
                    end
                end
            end

            table.insert(networks, network)
            networks_by_id[network.id] = network
            networks_by_key[network.key] = network
        else
            addIssue("missing or invalid dataset for network " .. tostring(net.key))
        end
    end

    if #validation_report == 0 then
        print("RSDN Catalog: validation clean (" .. tostring(#networks) .. " networks)")
    end
end

local function resolveNetwork(network_id_or_key)
    if type(network_id_or_key) == "table" then
        if network_id_or_key.id ~= nil then
            return networks_by_id[network_id_or_key.id] or networks_by_key[network_id_or_key.key]
        end
        return nil
    end

    if network_id_or_key == nil then
        return networks_by_id[NETWORK_OMEGA]
    end

    if type(network_id_or_key) == "string" then
        return networks_by_key[network_id_or_key]
    end

    if type(network_id_or_key) == "number" then
        return networks_by_id[network_id_or_key]
    end

    return nil
end

local function resolveChain(network, chain_id_or_index)
    if not network then return nil end
    if not chain_id_or_index then
        return network.chain_by_id[network.default_chain] or network.chains[1]
    end
    if type(chain_id_or_index) == "table" then
        return chain_id_or_index
    end
    if type(chain_id_or_index) == "string" then
        return network.chain_by_id[chain_id_or_index]
    end
    if type(chain_id_or_index) == "number" then
        -- Numeric selectors are always zero-based (external dataref convention,
        -- mirrors input/chain_sel). Trying the raw value as a 1-based index
        -- first made selectors 0 and 1 both resolve to the first chain.
        return network.chains[chain_id_or_index + 1]
    end
    return nil
end

local function buildVisibleStations(network, chain, ac_lat, ac_lon, constraints)
    constraints = constraints or {}
    if chain.supported == false then return {} end
    local max_range_km = constraints.max_range_km or chain.max_range_km or 15000
    local in_coverage = pointInBBox(ac_lat, ac_lon, chain.coverage_bbox)
    local allow_outside_coverage = constraints.allow_outside_coverage ~= false
    local outside_range_scale = constraints.outside_range_scale or 1.35
    local visible = {}

    -- Treat coverage bbox as a soft hint, not a hard blocker.
    local effective_max_range_km = max_range_km
    if not in_coverage then
        if not allow_outside_coverage then
            return {}
        end
        effective_max_range_km = max_range_km * outside_range_scale
    end

    for _, st in ipairs(chain.stations or {}) do
        if st.active then
            local dist_km = distanceKm(ac_lat, ac_lon, st.lat, st.lon)
            if dist_km <= effective_max_range_km then
                table.insert(visible, {
                    station = st,
                    distance_km = dist_km,
                    in_coverage = in_coverage
                })
            end
        end
    end

    table.sort(visible, function(a, b) return a.distance_km < b.distance_km end)
    return visible
end

local function calcBaselineBearing(s1, s2)
    local baseline = calcBearingWGS84(s1.lat, s1.lon, s2.lat, s2.lon)
    return (baseline + 90) % 360
end

local function buildPairs(chain, visible)
    local pairs = {}
    if #visible < 2 then return pairs end

    for i = 1, #visible - 1 do
        for j = i + 1, #visible do
            local s1 = visible[i].station
            local s2 = visible[j].station

            -- For TDoA chains prefer master-secondary relations by default.
            if chain.measurement_model ~= "tdoa" or s1.is_master or s2.is_master then
                local baseline_km = distanceKm(s1.lat, s1.lon, s2.lat, s2.lon)
                local avg_dist = (visible[i].distance_km + visible[j].distance_km) / 2
                local baseline_factor = math.min(1.0, baseline_km / 1800)
                local dist_factor = math.min(1.0, avg_dist / 500) * math.min(1.0, 18000 / math.max(avg_dist, 1))

                local geometry_factor = baseline_factor * dist_factor
                if s1.is_master or s2.is_master then
                    geometry_factor = geometry_factor + 0.2
                end

                table.insert(pairs, {
                    station1 = s1,
                    station2 = s2,
                    dist1_km = visible[i].distance_km,
                    dist2_km = visible[j].distance_km,
                    baseline_km = baseline_km,
                    lop_bearing = calcBaselineBearing(s1, s2),
                    geometry_factor = geometry_factor
                })
            end
        end
    end

    table.sort(pairs, function(a, b) return a.geometry_factor > b.geometry_factor end)
    return pairs
end

-- Receiver acquisition candidates deliberately have a different boundary from
-- chart visibility.  They are the published active set, filtered only by
-- receiver configuration.  An estimate may rank them by geometry; simulator
-- coordinates must never remove a candidate from this set.
local function buildReceiverStations(chain, receiver_lat, receiver_lon, constraints)
    constraints = constraints or {}
    if chain.supported == false then return {} end
    local excluded = constraints.excluded or {}
    local has_estimate = type(receiver_lat) == "number" and
        type(receiver_lon) == "number"
    local candidates = {}

    for index, station in ipairs(chain.stations or {}) do
        if station.active and not excluded[station.id] then
            local distance_km
            if has_estimate then
                distance_km = distanceKm(receiver_lat, receiver_lon,
                    station.lat, station.lon)
            end
            candidates[#candidates + 1] = {
                station = station,
                distance_km = distance_km,
                in_coverage = nil,
                catalog_index = index,
            }
        end
    end

    if has_estimate then
        table.sort(candidates, function(a, b)
            if a.distance_km == b.distance_km then
                return a.catalog_index < b.catalog_index
            end
            return a.distance_km < b.distance_km
        end)
    end
    return candidates
end

local function buildReceiverPairs(chain, candidates, receiver_position_known)
    local pairs = {}
    if #candidates < 2 then return pairs end

    for i = 1, #candidates - 1 do
        for j = i + 1, #candidates do
            local left = candidates[i]
            local right = candidates[j]
            local s1, s2 = left.station, right.station
            if chain.measurement_model ~= "tdoa" or s1.is_master or s2.is_master then
                local geometry_factor = 0
                local baseline_km
                local lop_bearing
                if receiver_position_known then
                    baseline_km = distanceKm(s1.lat, s1.lon, s2.lat, s2.lon)
                    local avg_dist = (left.distance_km + right.distance_km) / 2
                    local baseline_factor = math.min(1.0, baseline_km / 1800)
                    local dist_factor = math.min(1.0, avg_dist / 500) *
                        math.min(1.0, 18000 / math.max(avg_dist, 1))
                    geometry_factor = baseline_factor * dist_factor
                    if s1.is_master or s2.is_master then
                        geometry_factor = geometry_factor + 0.2
                    end
                    lop_bearing = calcBaselineBearing(s1, s2)
                end
                pairs[#pairs + 1] = {
                    station1 = s1,
                    station2 = s2,
                    dist1_km = left.distance_km,
                    dist2_km = right.distance_km,
                    baseline_km = baseline_km,
                    lop_bearing = lop_bearing,
                    geometry_factor = geometry_factor,
                }
            end
        end
    end

    if receiver_position_known then
        table.sort(pairs, function(a, b)
            return a.geometry_factor > b.geometry_factor
        end)
    end
    return pairs
end

local function getNetworks()
    return networks
end

local function getNetwork(network_id_or_key)
    return resolveNetwork(network_id_or_key)
end

local function getChains(network_id_or_key)
    local network = resolveNetwork(network_id_or_key)
    return network and network.chains or {}
end

local function getChain(network_id_or_key, chain_id_or_index)
    local network = resolveNetwork(network_id_or_key)
    return resolveChain(network, chain_id_or_index)
end

local function getStations(network_id_or_key, chain_id_or_index)
    local chain = getChain(network_id_or_key, chain_id_or_index)
    return chain and chain.stations or {}
end

local function getStationById(network_id_or_key, chain_or_id, maybe_id)
    -- Convenience shape: getStationById(network_id, station_id) using default chain.
    if maybe_id == nil then
        local network = resolveNetwork(network_id_or_key)
        local chain = resolveChain(network, nil)
        return chain and chain.station_by_id[chain_or_id] or nil
    end

    local network = resolveNetwork(network_id_or_key)
    local chain = resolveChain(network, chain_or_id)
    if chain and maybe_id then
        return chain.station_by_id[maybe_id]
    end
    return nil
end

local function getActiveStations(network_id_or_key, maybe_chain)
    local chain = getChain(network_id_or_key, maybe_chain)
    if not chain then return {} end

    local active = {}
    for _, st in ipairs(chain.stations) do
        if st.active then table.insert(active, st) end
    end
    return active
end

local function getVisibleStations(network_id_or_key, chain_id_or_index, ac_lat, ac_lon, constraints)
    local network = resolveNetwork(network_id_or_key)
    local chain = resolveChain(network, chain_id_or_index)
    if not chain then return {} end

    return buildVisibleStations(network, chain, ac_lat, ac_lon, constraints)
end

local function getStationPairs(network_id_or_key, chain_id_or_index, ac_lat, ac_lon, constraints)
    local network = resolveNetwork(network_id_or_key)
    local chain = resolveChain(network, chain_id_or_index)
    if not chain then return {} end
    local visible = buildVisibleStations(network, chain, ac_lat, ac_lon, constraints)
    return buildPairs(chain, visible)
end

local function getReceiverStations(network_id_or_key, chain_id_or_index,
        receiver_lat, receiver_lon, constraints)
    local network = resolveNetwork(network_id_or_key)
    local chain = resolveChain(network, chain_id_or_index)
    if not chain then return {} end
    return buildReceiverStations(chain, receiver_lat, receiver_lon, constraints)
end

local function getReceiverStationPairs(network_id_or_key, chain_id_or_index,
        receiver_lat, receiver_lon, constraints)
    local network = resolveNetwork(network_id_or_key)
    local chain = resolveChain(network, chain_id_or_index)
    if not chain then return {} end
    local has_estimate = type(receiver_lat) == "number" and
        type(receiver_lon) == "number"
    local candidates = buildReceiverStations(chain, receiver_lat, receiver_lon,
        constraints)
    return buildReceiverPairs(chain, candidates, has_estimate)
end

local function selectBestChain(network_id_or_key, ac_lat, ac_lon, max_range_km)
    local network = resolveNetwork(network_id_or_key)
    if not network then return nil, nil end

    local best = nil
    local best_score = -1
    local best_visible = 0

    for _, chain in ipairs(network.chains) do
        if chain.supported then
            local visible = buildVisibleStations(network, chain, ac_lat, ac_lon, { max_range_km = max_range_km })
            local count = #visible
            local avg_dist = 0

            if count > 0 then
                for _, v in ipairs(visible) do avg_dist = avg_dist + v.distance_km end
                avg_dist = avg_dist / count
            end

            local score = count * 100 - avg_dist / 50
            if score > best_score then
                best = chain
                best_score = score
                best_visible = count
            end
        end
    end

    return best, best_visible
end

-- Automatic receiver chain choice.  Before an estimate exists the published
-- default is stable and independent of simulator position.  Once an estimate
-- exists, geometry ranks active configured chains; measured reception remains
-- the engine's authority for station/pair acquisition.
local function selectBestReceiverChain(network_id_or_key, receiver_lat,
        receiver_lon, constraints)
    local network = resolveNetwork(network_id_or_key)
    if not network then return nil, 0 end

    constraints = constraints or {}
    local has_estimate = type(receiver_lat) == "number" and
        type(receiver_lon) == "number"
    if not has_estimate then
        local chain = resolveChain(network, nil)
        local candidates = chain and buildReceiverStations(chain, nil, nil,
            constraints) or {}
        return chain, #candidates
    end

    local best, best_score, best_count = nil, -math.huge, 0
    for _, chain in ipairs(network.chains) do
        if chain.supported then
            local candidates = buildReceiverStations(chain, receiver_lat,
                receiver_lon, constraints)
            local count = #candidates
            local avg_dist = 0
            for _, candidate in ipairs(candidates) do
                avg_dist = avg_dist + (candidate.distance_km or 0)
            end
            if count > 0 then avg_dist = avg_dist / count end
            local score = count * 100 - avg_dist / 50
            if score > best_score then
                best, best_score, best_count = chain, score, count
            end
        end
    end
    return best, best_count
end

-- Geographically nearest chain (by closest active station), ignoring receiver range.
-- Used for the plotting chart: a hyperbolic lattice spans the whole map, so beyond a
-- chain's receiver range we still want the nearest chain's grid rather than nothing.
local function selectNearestChain(network_id_or_key, ac_lat, ac_lon)
    local network = resolveNetwork(network_id_or_key)
    if not network then return nil end
    local best, best_dist = nil, math.huge
    for _, chain in ipairs(network.chains) do
        for _, st in ipairs(chain.supported and chain.stations or {}) do
            if st.active then
                local d = distanceKm(ac_lat, ac_lon, st.lat, st.lon)
                if d < best_dist then best_dist = d; best = chain end
            end
        end
    end
    return best
end

loadAll()

-- Populate the shared table initialized in rsdn.lua (not replace it), so all
-- SASL scopes — including contextWindow children like rsdn_debug_panel —
-- see the populated version via __index chaining.

-- Network/family constants
rsdn_catalog.NETWORK_OMEGA = NETWORK_OMEGA
rsdn_catalog.NETWORK_ALPHA = NETWORK_ALPHA
rsdn_catalog.NETWORK_LORAN_C = NETWORK_LORAN_C
rsdn_catalog.NETWORK_CHAYKA = NETWORK_CHAYKA
rsdn_catalog.FAMILY_VLF_PHASE = FAMILY_VLF_PHASE
rsdn_catalog.FAMILY_LF_TDOA = FAMILY_LF_TDOA

-- Catalog APIs
rsdn_catalog.getNetworks = getNetworks
rsdn_catalog.getNetwork = getNetwork
rsdn_catalog.getChains = getChains
rsdn_catalog.getChain = getChain
rsdn_catalog.getStations = getStations
rsdn_catalog.getStationById = getStationById
rsdn_catalog.selectBestChain = selectBestChain
rsdn_catalog.selectNearestChain = selectNearestChain
rsdn_catalog.selectBestReceiverChain = selectBestReceiverChain
rsdn_catalog.isChainSupported = function(chain) return chain ~= nil and chain.supported ~= false end

-- Visibility / pairing APIs
rsdn_catalog.getActiveStations = getActiveStations
rsdn_catalog.getVisibleStations = getVisibleStations
rsdn_catalog.getStationPairs = getStationPairs
rsdn_catalog.getReceiverStations = getReceiverStations
rsdn_catalog.getReceiverStationPairs = getReceiverStationPairs
rsdn_catalog.calcDistanceToStation = function(ac_lat, ac_lon, station)
    return distanceKm(ac_lat, ac_lon, station.lat, station.lon)
end

rsdn_catalog.reload = loadAll
rsdn_catalog.getValidationReport = function() return validation_report end

