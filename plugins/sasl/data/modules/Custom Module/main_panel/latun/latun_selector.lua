-- Fig. 37, pp. 51-52. 5-R3 advances 5-V3 until the selected contact
-- energizes 5-R4. The detent remains in place when DC is removed.
local base = "tu154b2/custom/latun/"
local target = globalPropertyi(base .. "block8ak/code")
local frame = globalPropertyf("tu154b2/custom/time/frame_time")
local jam = createGlobalPropertyi(base .. "failures/5r3", 0)
local relay = createGlobalPropertyi(base .. "failures/5r4", 0)
local shaft = createGlobalPropertyi(base .. "block5om/selector", 1)
local stepping = createGlobalPropertyi(base .. "block5om/stepping", 0)
local locked = createGlobalPropertyi(base .. "block5om/locked_code", 0)
local position, elapsed = 1, 0
local interval = 0.08 -- illustrative seconds per detent

function update()
    local requested = get(target)
    local contact = get(relay) == 0
    local drive = requested > 0 and get(jam) == 0
    if drive and (not contact or requested ~= position) then
        elapsed = elapsed + math.max(0, get(frame))
        local count = math.floor(elapsed / interval + 1e-8)
        local travel = contact and math.min(count, (requested - position) % 12) or count
        position = (position - 1 + travel) % 12 + 1
        elapsed = math.max(0, elapsed - count * interval)
    end
    local matched = contact and requested == position
    if matched or not drive then elapsed = 0 end
    set(shaft, position)
    set(stepping, drive and not matched and 1 or 0)
    set(locked, matched and position or 0)
end
