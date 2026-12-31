-- Pure helpers for the Virtual Navigator departure/arrival reference change.
-- Kept free of SASL globals so the angle and descent policy can be unit-tested.

local M = {}

function M.normalize(value)
    local numeric = tonumber(value) or 0
    numeric = numeric % 360
    if numeric < 0 then numeric = numeric + 360 end
    return numeric
end

function M.delta(target, current)
    local value = M.normalize(target) - M.normalize(current)
    if value > 180 then value = value - 360 end
    if value < -180 then value = value + 360 end
    return value
end

function M.validFork(value)
    local numeric = tonumber(value)
    if not numeric or numeric ~= numeric or numeric == math.huge or numeric == -math.huge then
        return nil
    end
    if math.abs(numeric) < 0.01 then return nil end
    return numeric
end

function M.arrivalCourse(leg, fork)
    if not leg then return nil end
    local planned = tonumber(leg.OZMPU_p)
    if planned then return M.normalize(planned) end
    local departure = tonumber(leg.OZMPU_v) or tonumber(leg.DTK)
    local numeric_fork = M.validFork(fork)
    if not departure or not numeric_fork then return nil end
    return M.normalize(departure + numeric_fork)
end

-- FPLN and the PA-3 strip suggest the same near-straight waypoint, allowing
-- 20-30 km for preparation (РЛЭ 4.203-4.204). Mid-route is a chart heuristic.
-- This does not determine the return point or trigger a live gyro change.
function M.chartTransition(legs, value)
    local fork = M.validFork(value)
    if not fork or not legs then return nil end
    local total = 0
    for _, leg in ipairs(legs) do total = total + math.max(tonumber(leg.S) or 0, 0) end
    if total <= 0 then return nil end
    local along, best, bestDistance = 0, nil, math.huge
    for i = 1, #legs - 1 do
        local leg, nextLeg = legs[i], legs[i + 1]
        local length, nextLength = tonumber(leg.S) or 0, tonumber(nextLeg.S) or 0
        along = along + math.max(length, 0)
        -- Both courses use the same departure reference, so their difference is the turn at the fix.
        local inbound = tonumber(leg.DTK) or tonumber(leg.OZMPU_v)
        local outbound = tonumber(nextLeg.DTK) or tonumber(nextLeg.OZMPU_v)
        local turn = inbound and outbound and math.abs((outbound - inbound + 540) % 360 - 180)
        local distance = math.abs(along - total / 2)
        if length >= 30 and nextLength >= 30 and turn and turn <= 10 and
                along >= total * 0.25 and along <= total * 0.75 and distance < bestDistance then
            best, bestDistance = { leg = i, fork = fork }, distance
        end
    end
    return best
end

-- The inbound leg ends on the old reference. Only the outbound setting changes.
function M.chartCourse(leg, index, transition)
    if not leg then return nil end
    if transition and index > transition.leg then
        return M.arrivalCourse(leg, transition.fork)
    end
    return tonumber(leg.DTK) or tonumber(leg.OZMPU_v)
end

function M.courseForMode(leg, fork, reference_mode)
    if leg and leg.reference_resolved then
        local resolved = tonumber(leg.DTK)
        return resolved and M.normalize(resolved) or nil
    end
    if reference_mode == 2 then
        return M.arrivalCourse(leg, fork)
    end
    if not leg then return nil end
    local departure = tonumber(leg.OZMPU_v) or tonumber(leg.DTK)
    return departure and M.normalize(departure) or nil
end

function M.firstDescentLeg(legs)
    for index, leg in ipairs(legs or {}) do
        if (tonumber(leg.fpa) or 0) < -0.1 then return index end
    end
    return nil
end

function M.remainingDistance(legs, active_index, current_s)
    if not legs or not active_index or active_index < 1 then return math.huge end
    local remaining = math.max(-(tonumber(current_s) or 0), 0)
    for index = active_index + 1, #legs do
        remaining = remaining + math.max(tonumber(legs[index].S) or 0, 0)
    end
    return remaining
end

function M.descentEligible(legs, active_index, current_s)
    local first_descent = M.firstDescentLeg(legs)
    if first_descent then return active_index >= first_descent end
    return M.remainingDistance(legs, active_index, current_s) <= 300
end

function M.updateDescentTimer(timer, vertical_speed_fpm, eligible, passed)
    timer = math.max(tonumber(timer) or 0, 0)
    vertical_speed_fpm = tonumber(vertical_speed_fpm) or 0
    passed = math.max(tonumber(passed) or 0, 0)
    if not eligible or vertical_speed_fpm > -100 then
        return 0, false
    end
    if vertical_speed_fpm <= -300 then
        timer = timer + passed
    end
    return timer, timer >= 10
end

return M
