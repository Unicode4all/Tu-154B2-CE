-- RTE 113.00.00 p.1. Aircraft protection followed by the two filter paths.
local base = "tu154b2/custom/latun/"
local dc = globalPropertyf("tu154b2/custom/elec/bus27_volt_left")
local ac = globalPropertyf(base .. "supply/ac_volts")
local breaker = createGlobalPropertyi(base .. "protection/azs_sro", 1)
local fuse = createGlobalPropertyi(base .. "failures/pm5", 0)
local dcOpen = createGlobalPropertyi(base .. "failures/filter_dc", 0)
local acOpen = createGlobalPropertyi(base .. "failures/filter_ac", 0)
local dcOut = createGlobalPropertyf(base .. "block25/dc_volts", 0)
local acOut = createGlobalPropertyf(base .. "block25/ac_volts", 0)

function update()
    set(dcOut, get(breaker) == 1 and get(dcOpen) == 0 and get(dc) or 0)
    set(acOut, get(fuse) == 0 and get(acOpen) == 0 and get(ac) or 0)
end
