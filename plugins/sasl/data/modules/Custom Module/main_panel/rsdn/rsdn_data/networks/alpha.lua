-- Late-service (post-1991) RSDN-20/Alpha format.
-- Timing/power/bandwidth: ITU-R RS.2186.
-- Exact frequency relationships, extended sequence and surveyed locations:
-- Trond Jacobsen, "The Russian VLF Navaid System, Alpha, RSDN-20".
--
-- Every tone is an exact rational; the 8-digit decimals these replace were up
-- to 5 uHz low, which is harmless per burst but accumulates into visible
-- carrier-phase error once timestamps are reduced modulo the phase epoch.
local F1_KHZ = 250 / 21                 -- 11.904761904... kHz, closes on 25.2 s
local F2_KHZ = F1_KHZ * 17 / 16         -- 12.648809523...
local F3_KHZ = F1_KHZ * 5 / 4           -- 14.880952380...
local F3P_KHZ = 3750035 / 252000        -- f3 + 1/7.2 Hz, closes on 50.4 s
local F4_KHZ = 1015625 / 84000          -- 12.090773809..., closes on 50.4 s
local F5_KHZ = 12140625 / 1008000       -- 12.044270833..., closes on 201.6 s

return {
    version = 2,
    network_key = "alpha",
    chains = {
        {
            id = "RSDN20",
            name = "RSDN-20 Alpha Late Service",
            family = "vlf_phase",
            measurement_model = "phase",
            coverage_bbox = { lat_min = 20, lat_max = 80, lon_min = 20, lon_max = 170 },
            max_range_km = 10000,
            -- Legacy parametric path only; see ppc_residual_km.
            base_sigma_km = 4.5,
            -- Fallback only, for the pre-initialization case where no PPC can
            -- run; see the note in omega.lua. Alpha's published 1,2-1,5 km is
            -- a POSITION accuracy over 70% of the earth, which at this
            -- network's geometry works back to a per-LOP residual slightly
            -- under a kilometre by day.
            ppc_residual_km = 0.8,
            frequencies = {
                { id = "f1", freq_khz = F1_KHZ, wavelength_km = 25.183 },
                { id = "f2", freq_khz = F2_KHZ, wavelength_km = 23.701 },
                { id = "f3", freq_khz = F3_KHZ, wavelength_km = 20.146 },
            },
            vlf_format = {
                system = "alpha",
                cycle_sec = 3.6,
                phase_epoch_sec = 25.2,
                default_envelope_tau_ms = 1.1, -- inferred from registered 100-200 Hz AXX bandwidth
                tones = {
                    f1 = F1_KHZ,
                    f2 = F2_KHZ,
                    f3 = F3_KHZ,
                    f3p = F3P_KHZ,
                    f4 = F4_KHZ,
                    f5 = F5_KHZ,
                },
                segments = {
                    { start = 0.0, duration = 0.4 },
                    { start = 0.6, duration = 0.4 },
                    { start = 1.2, duration = 0.4 },
                    { start = 1.8, duration = 0.4 },
                    { start = 2.4, duration = 0.4 },
                    { start = 3.0, duration = 0.4 },
                },
                station_sequences = {
                    NSK = { "f1", "f2", "f3", "f3p", false, false },
                    KRD = { "f3", false, "f1", "f2", false, false },
                    KHB = { false, "f3", "f2", "f1", false, false },
                    RVD = { "f2", "f4", false, "f3p", "f1", "f3" },
                    SYD = { false, "f1", "f5", "f3p", "f3", "f2" },
                },
            },
            -- Compatibility alias consumed by older/debug scheduling code.
            schedule = {
                cycle_sec = 3.6,
                segments = {
                    { start = 0.0, duration = 0.4 },
                    { start = 0.6, duration = 0.4 },
                    { start = 1.2, duration = 0.4 },
                    { start = 1.8, duration = 0.4 },
                    { start = 2.4, duration = 0.4 },
                    { start = 3.0, duration = 0.4 },
                },
            },
            stations = {
                { id = "NSK", name = "Novosibirsk", role = "master",
                  lat = 55.756111, lon = 84.447889, tx_power_kw = 500, active = true },
                { id = "KRD", name = "Krasnodar", role = "secondary",
                  lat = 45.404972, lon = 38.158056, tx_power_kw = 500, active = true },
                { id = "KHB", name = "Khabarovsk/Elban", role = "secondary",
                  lat = 50.073306, lon = 136.606694, tx_power_kw = 500, active = true },
                { id = "RVD", name = "Revda", role = "secondary",
                  lat = 68.035500, lon = 34.683333, tx_power_kw = 500, active = true },
                { id = "SYD", name = "Seyda", role = "secondary",
                  lat = 39.471111, lon = 62.718694, tx_power_kw = 500, active = false },
            }
        }
    }
}
