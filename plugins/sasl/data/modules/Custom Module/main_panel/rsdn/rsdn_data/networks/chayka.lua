-- Pulse formats (GOST R 53168-2008). Chains default to the standard Chayka
-- front, formula (3.2), and the Chayka group layout of §3.2.1 (catalog).
-- Chayka stations in joint Chayka/Loran-C chains radiate a Loran-C-compatible
-- pulse: §3.1.1.6 names Petropavlovsk-Kamchatsky and Alexandrovsk-Sakhalinsky
-- in the Russian-American chain, and its note 1 extends the requirement to the
-- Far East joint chain (FERNS). Partner Loran-C stations transmit the Loran-C
-- group. The standard states no group-layout exception for joint operation,
-- so Chayka stations keep the §3.2.1 layout there.
return {
    version = 1,
    network_key = "chayka",
    chains = {
        {
            id = "RU_8000",
            name = "Chayka Northwestern Russia (GRI 8000)",
            family = "lf_tdoa",
            measurement_model = "tdoa",
            gri_us = 80000,
            carrier_freq_hz = 100000,
            acq_gate_us = 6.0,
            track_gate_us = 7.0,
            cycle_id_gate_us = 4.0,
            coverage_bbox = { lat_min = 40, lat_max = 67, lon_min = 20, lon_max = 55 },
            max_range_km = 3200,
            base_sigma_km = 0.45,
            asf_ref = "chayka/NW_8000",
            stations = {
                { id = "M", name = "Karachev",     role = "master",    lat = 53.1307220, lon = 34.9124440, tx_power_kw = 450, coding_delay_us = 0.0, ecd_us = 0, active = true },
                { id = "W", name = "Petrozavodsk", role = "secondary", lat = 61.7590000, lon = 33.6945560, tx_power_kw = 700, coding_delay_us = 13217.21, ecd_us = 2.5, active = true },
                { id = "X", name = "Slonim",       role = "secondary", lat = 53.1320000, lon = 25.3961100, tx_power_kw = 450, coding_delay_us = 27125.00, ecd_us = -1.5, active = true },
                { id = "Y", name = "Simferopol",   role = "secondary", lat = 44.8889389, lon = 33.8732750, tx_power_kw = 550, coding_delay_us = 53070.25, ecd_us = 1.0, active = true },
                { id = "Z", name = "Syzran",       role = "secondary", lat = 53.2882220, lon = 48.1148330, tx_power_kw = 700, coding_delay_us = 67941.60, ecd_us = -2.0, active = true },
            }
        },
        {
            id = "RU_7950",
            name = "Chayka Eastern Russia (GRI 7950)",
            family = "lf_tdoa",
            measurement_model = "tdoa",
            gri_us = 79500,
            carrier_freq_hz = 100000,
            acq_gate_us = 6.0,
            track_gate_us = 7.0,
            cycle_id_gate_us = 4.0,
            coverage_bbox = { lat_min = 40, lat_max = 62, lon_min = 125, lon_max = 161 },
            max_range_km = 2600,
            base_sigma_km = 0.45,
            asf_ref = "chayka/SE_7950",
            pulse_shape = "loran_c", -- FERNS joint chain, GOST §3.1.1.6 note 1
            stations = {
                { id = "M", name = "Alexandrovsk-Sakhalinsky", role = "master",    lat = 51.0785583, lon = 142.7013750, tx_power_kw = 700, coding_delay_us = 0.0, ecd_us = 0, active = true },
                { id = "W", name = "Petropavlovsk-Kamchatsky", role = "secondary", lat = 53.1300722, lon = 157.6969720, tx_power_kw = 700, coding_delay_us = 14506.50, ecd_us = 2.5, active = true },
                { id = "X", name = "Ussuriysk",                role = "secondary", lat = 44.5328444, lon = 131.6412780, tx_power_kw = 700, coding_delay_us = 33678.00, ecd_us = -1.5, active = true },
                { id = "Y", name = "Tokachibuto",              role = "secondary", lat = 42.7436670, lon = 143.7195830, tx_power_kw = 600, coding_delay_us = 49104.15, ecd_us = 1.0, active = true, group_format = "loran_c" },
                { id = "Z", name = "Okhotsk",                  role = "secondary", lat = 59.4171583, lon = 143.0885222, tx_power_kw = 10,  coding_delay_us = 64102.05, ecd_us = -2.0, active = true },
            }
        },
        {
            id = "RU_5980",
            name = "Chayka Russian-American (GRI 5980)",
            family = "lf_tdoa",
            measurement_model = "tdoa",
            gri_us = 59800,
            carrier_freq_hz = 100000,
            acq_gate_us = 6.0,
            track_gate_us = 7.0,
            cycle_id_gate_us = 4.0,
            coverage_bbox = { lat_min = 46, lat_max = 58, lon_min = 138, lon_max = 180 },
            max_range_km = 2200,
            base_sigma_km = 0.40,
            pulse_shape = "loran_c", -- Russian-American joint chain, GOST §3.1.1.6
            stations = {
                { id = "M", name = "Petropavlovsk-Kamchatsky", role = "master",    lat = 53.1300722, lon = 157.6969720, tx_power_kw = 700, coding_delay_us = 0.0, ecd_us = 0, active = true },
                { id = "W", name = "Attu Island",              role = "secondary", lat = 52.8288900, lon = 173.1804720, tx_power_kw = 400, coding_delay_us = 14506.50, ecd_us = 2.5, active = true, group_format = "loran_c" },
                { id = "X", name = "Alexandrovsk-Sakhalinsky", role = "secondary", lat = 51.0785556, lon = 142.7013750, tx_power_kw = 700, coding_delay_us = 31506.50, ecd_us = -1.5, active = true },
            }
        },
        {
            id = "RU_5960",
            name = "Chayka Northern (GRI 5960, inactive)",
            -- No source for the secondary emission delays (all 0 would put every
            -- station on top of the master, GOST §3.2.4): not a working chain.
            supported = false,
            unsupported_reason = "secondary emission delays unknown",
            family = "lf_tdoa",
            measurement_model = "tdoa",
            gri_us = 59600,
            carrier_freq_hz = 100000,
            acq_gate_us = 6.0,
            track_gate_us = 7.0,
            cycle_id_gate_us = 4.0,
            coverage_bbox = { lat_min = 60, lat_max = 80, lon_min = 50, lon_max = 130 },
            max_range_km = 2600,
            base_sigma_km = 0.50,
            stations = {
                { id = "M", name = "Dudinka",           role = "master",    lat = 69.3625556, lon = 86.6973778,  tx_power_kw = 1200, coding_delay_us = 0.0, ecd_us = 0, active = true },
                { id = "W", name = "Taymylyr",          role = "secondary", lat = 72.5802556, lon = 122.1111917, tx_power_kw = 1200, coding_delay_us = 0.0, ecd_us = 2.5, active = true },
                { id = "X", name = "Pankratiev Island", role = "secondary", lat = 76.1261100, lon = 60.2152800,  tx_power_kw = 250,  coding_delay_us = 0.0, ecd_us = -1.5, active = true },
                { id = "Y", name = "Inta",              role = "secondary", lat = 65.9665472, lon = 60.3093060,  tx_power_kw = 1200, coding_delay_us = 0.0, ecd_us = 1.0, active = true },
            }
        },
        {
            id = "RU_4970",
            name = "Chayka Northwestern (GRI 4970)",
            -- No source for the secondary emission delays (all 0 would put every
            -- station on top of the master, GOST §3.2.4): not a working chain.
            supported = false,
            unsupported_reason = "secondary emission delays unknown",
            family = "lf_tdoa",
            measurement_model = "tdoa",
            gri_us = 49700,
            carrier_freq_hz = 100000,
            acq_gate_us = 6.0,
            track_gate_us = 7.0,
            cycle_id_gate_us = 4.0,
            coverage_bbox = { lat_min = 60, lat_max = 80, lon_min = 30, lon_max = 65 },
            max_range_km = 1800,
            base_sigma_km = 0.45,
            stations = {
                { id = "M", name = "Inta",              role = "master",    lat = 65.9665472, lon = 60.3093060, tx_power_kw = 1200, coding_delay_us = 0.0, ecd_us = 0, active = true },
                { id = "W", name = "Tumanny",           role = "secondary", lat = 69.0523330, lon = 35.6706390, tx_power_kw = 250,  coding_delay_us = 0.0, ecd_us = 2.5, active = true },
                { id = "X", name = "Pankratiev Island", role = "secondary", lat = 76.1261100, lon = 60.2152800, tx_power_kw = 250,  coding_delay_us = 0.0, ecd_us = -1.5, active = true },
            }
        },
        {
            id = "RU_5970",
            name = "Chayka South-Ural (GRI 5970)",
            family = "lf_tdoa",
            measurement_model = "tdoa",
            gri_us = 59700,
            carrier_freq_hz = 100000,
            acq_gate_us = 6.0,
            track_gate_us = 7.0,
            cycle_id_gate_us = 4.0,
            coverage_bbox = { lat_min = 50, lat_max = 60, lon_min = 55, lon_max = 70 },
            max_range_km = 1300,
            base_sigma_km = 0.40,
            stations = {
                { id = "M", name = "Yuzhno-Uralsk", role = "master",    lat = 54.3850000, lon = 61.3433000, tx_power_kw = 250, coding_delay_us = 0.0, ecd_us = 0, active = true },
                { id = "W", name = "Yekaterinburg", role = "secondary", lat = 56.7467000, lon = 60.5267000, tx_power_kw = 250, coding_delay_us = 15895.10, ecd_us = 2.5, active = true },
                { id = "X", name = "Kurgan",        role = "secondary", lat = 55.3700000, lon = 65.3767000, tx_power_kw = 250, coding_delay_us = 30939.50, ecd_us = -1.5, active = true },
            }
        },
    }
}
