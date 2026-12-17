-- Final operational Omega format (1984 signal specification).
-- Sources: USCG DOT-TSC-CG-83-04 and NBS Time and Frequency Users' Manual.
return {
    version = 2,
    network_key = "omega",
    chains = {
        {
            id = "GLOBAL",
            name = "Omega Global Late Service",
            family = "vlf_phase",
            measurement_model = "phase",
            coverage_bbox = { lat_min = -90, lat_max = 90, lon_min = -180, lon_max = 180 },
            max_range_km = 15000,
            -- Legacy parametric path only. The RF chain builds its covariance
            -- from the detector's phase sigma plus ppc_residual_km below.
            base_sigma_km = 5.5,
            -- Fallback line-of-position residual, used only before the
            -- receiver has any position estimate and can therefore run no
            -- PPC at all. Once it can, the residual is derived per pair from
            -- the two path lengths and the illumination along them --
            -- rsdn_vlf_propagation.propagationResidualKm, the same constant
            -- the world model injects.
            ppc_residual_km = 1.1,
            frequencies = {
                { id = "f1", freq_khz = 10.2, wavelength_km = 29.391 },
                -- Exactly 11 1/3 kHz. A truncated decimal is 0.00033 Hz low,
                -- which breaks coherence on the 30 s phase epoch.
                { id = "f2", freq_khz = 34 / 3, wavelength_km = 26.452 },
                { id = "f3", freq_khz = 13.6, wavelength_km = 22.044 },
                { id = "f4", freq_khz = 11.05, wavelength_km = 27.131 },
            },
            vlf_format = {
                system = "omega",
                cycle_sec = 10.0,
                phase_epoch_sec = 30.0,
                tones = {
                    f1 = 10.2,
                    f2 = 34 / 3,
                    f3 = 13.6,
                    f4 = 11.05,
                },
                segments = {
                    { start = 0.0, duration = 0.9 },
                    { start = 1.1, duration = 1.0 },
                    { start = 2.3, duration = 1.1 },
                    { start = 3.6, duration = 1.2 },
                    { start = 5.0, duration = 1.1 },
                    { start = 6.3, duration = 0.9 },
                    { start = 7.4, duration = 1.2 },
                    { start = 8.8, duration = 1.0 },
                },
                -- u means the station-unique identification frequency.
                station_sequences = {
                    A = { "f1", "f3", "f2", "u", "u", "f4", "u", "u" },
                    B = { "u", "f1", "f3", "f2", "u", "u", "f4", "u" },
                    C = { "u", "u", "f1", "f3", "f2", "u", "u", "f4" },
                    D = { "f4", "u", "u", "f1", "f3", "f2", "u", "u" },
                    E = { "u", "f4", "u", "u", "f1", "f3", "f2", "u" },
                    F = { "u", "u", "f4", "u", "u", "f1", "f3", "f2" },
                    G = { "f2", "u", "u", "f4", "u", "u", "f1", "f3" },
                    H = { "f3", "f2", "u", "u", "f4", "u", "u", "f1" },
                },
            },
            schedule = {
                cycle_sec = 10.0,
                segments = {
                    { start = 0.0, duration = 0.9 },
                    { start = 1.1, duration = 1.0 },
                    { start = 2.3, duration = 1.1 },
                    { start = 3.6, duration = 1.2 },
                    { start = 5.0, duration = 1.1 },
                    { start = 6.3, duration = 0.9 },
                    { start = 7.4, duration = 1.2 },
                    { start = 8.8, duration = 1.0 },
                },
            },
            stations = {
                { id = "A", name = "Bratland", role = "tx", lat = 66.42, lon = 13.15,
                  tx_power_kw = 10, unique_freq_khz = 12.1, active = true,
                  rise_ms = { f1 = 9, f4 = 7.5, f2 = 7, f3 = 5, u = 5.7 } },
                { id = "B", name = "Paynesville", role = "tx", lat = 6.30, lon = -10.66,
                  tx_power_kw = 10, unique_freq_khz = 12.0, active = true,
                  rise_ms = { f1 = 13, f4 = 10.5, f2 = 10, f3 = 6, u = 8.6 } },
                { id = "C", name = "Kaneohe", role = "tx", lat = 21.40, lon = -157.83,
                  tx_power_kw = 10, unique_freq_khz = 11.8, active = true,
                  rise_ms = { f1 = 12, f4 = 10, f2 = 9.5, f3 = 6, u = 8.6 } },
                { id = "D", name = "LaMoure", role = "tx", lat = 46.37, lon = -98.33,
                  tx_power_kw = 10, unique_freq_khz = 13.1, active = true,
                  rise_ms = { f1 = 23, f4 = 22, f2 = 19.5, f3 = 12.5, u = 15.1 } },
                { id = "E", name = "Chabrier", role = "tx", lat = -20.97, lon = 55.28,
                  tx_power_kw = 10, unique_freq_khz = 12.3, active = true,
                  rise_ms = { f1 = 13, f4 = 11, f2 = 9.5, f3 = 6, u = 7.7 } },
                { id = "F", name = "Trelew", role = "tx", lat = -43.05, lon = -65.18,
                  tx_power_kw = 10, unique_freq_khz = 12.9, active = true,
                  rise_ms = { f1 = 19.9, f4 = 16.5, f2 = 16, f3 = 10.5, u = 12.9 } },
                { id = "G", name = "Woodside", role = "tx", lat = -38.48, lon = 146.93,
                  tx_power_kw = 10, unique_freq_khz = 13.0, active = true,
                  rise_ms = { f1 = 15, f4 = 13, f2 = 12.5, f3 = 8, u = 10 } },
                { id = "H", name = "Tsushima", role = "tx", lat = 34.62, lon = 129.45,
                  tx_power_kw = 10, unique_freq_khz = 12.8, active = true,
                  rise_ms = { f1 = 12, f4 = 10, f2 = 9.5, f3 = 6, u = 8.5 } },
            }
        }
    }
}
