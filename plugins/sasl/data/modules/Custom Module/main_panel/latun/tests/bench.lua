-- Standalone 020M / 81 bench. Run with Lua 5.4 from the aircraft root.
local sim = dofile("plugins/sasl/data/modules/Custom Module/main_panel/latun/tests/sasl.lua")
local function input(path, index, default, min, max)
    local n = tonumber(arg[index] or default)
    assert(n and n % 1 == 0 and n >= min and n <= max, "Invalid " .. path)
    sim.set(sim.base .. path, n)
end
input("controls/unit81", 1, 1, 0, 2)
input("kremniy/control", 2, 1, 1, 2)
input("controls/code", 3, 10, 1, 12)
input("kremniy/expected_code", 4, 10, 1, 12)
if arg[5] then sim.set(sim.base .. "failures/" .. arg[5], 1) end
local function read(path) return sim.get(sim.base .. path) end
sim.press("toggle_power")
for _ = 1, 200 do sim.update(0.01) end
sim.press("kremniy/pair")
for i = 0, 100 do
    sim.update(0.01)
    local request = read("kremniy/query")
    if request > 0 then
        local name = ({"General","K1","K2"})[request]
        print(("%-8s  5-OM RX %d   81 inhibit %d   5-OM TX %d   answer lamp %d"):format(
            name, read("block5om/decoded"), read("unit81/inhibit"),
            read("iff/reply_code"), read("indication/answer")))
    end
end
local results = {[-3]="Unexpected control reply", [-2]="General code mismatch",
    [-1]="No general reply", [2]="General match followed by silence"}
print(assert(results[read("kremniy/result")]))
