return {
    version = 1,
    families = {
        { id = 0, key = "vlf_phase", name = "VLF Phase" },
        { id = 1, key = "lf_tdoa", name = "LF TDoA" },
    },
    networks = {
        {
            id = 0,
            key = "omega",
            name = "Omega",
            family = 0,
            dataset = "omega",
            default_chain = "GLOBAL"
        },
        {
            id = 1,
            key = "alpha",
            name = "RSDN-20 Alpha",
            family = 0,
            dataset = "alpha",
            default_chain = "RSDN20"
        },
        {
            id = 2,
            key = "loran_c",
            name = "Loran-C",
            family = 1,
            dataset = "loran_c",
            default_chain = "Lessay_6731"
        },
        {
            id = 3,
            key = "chayka",
            name = "Chayka",
            family = 1,
            dataset = "chayka",
            default_chain = "RU_5980"
        },
    }
}
