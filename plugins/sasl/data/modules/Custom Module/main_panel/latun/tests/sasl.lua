-- Run from the aircraft root with Lua 5.4.
local base = "tu154b2/custom/latun/"
local dc = "tu154b2/custom/elec/bus27_volt_left"
local ac = "tu154b2/custom/elec/bus115_1_volt"
local frame = "tu154b2/custom/time/frame_time"
local values, commands = {[dc]=27, [ac]=115, [frame]=0}, {}
local function globalPropertyf(k) assert(values[k] ~= nil, k) return k end
local function createGlobalPropertyi(k, v)
    assert(values[k] == nil and k:sub(1, #base) == base, k)
    values[k] = v
    return k
end
local function get(k) return values[globalPropertyf(k)] end
local function set(k, v) values[globalPropertyf(k)] = v end
local sasl = {
    createCommand = function(k) return k end,
    registerCommandHandler = function(k, _, fn) commands[k] = fn end
}
local root = "plugins/sasl/data/modules/Custom Module/main_panel/latun/"
local api = {sasl=sasl, get=get, set=set, math=math, ipairs=ipairs,
    globalPropertyi=globalPropertyf, globalPropertyf=globalPropertyf,
    createGlobalPropertyi=createGlobalPropertyi, createGlobalPropertyf=createGlobalPropertyi}
local system = setmetatable({}, {__index = function(_, name)
    return function()
        local env = setmetatable({}, {__index = api})
        assert(loadfile(root .. name .. ".lua", "t", env))()
        assert(env.update, name)
        return env
    end
end})
assert(loadfile(root .. "latun.lua", "t", system))()
local function update(dt)
    if dt then values[frame] = dt end
    for _, child in ipairs(system.components) do child.update() end
end
local function press(name)
    for phase = 0, 2 do commands[base .. name](phase) end
end
return {values=values, base=base, dc=dc, ac=ac, frame=frame, get=get, set=set, press=press, update=update}
