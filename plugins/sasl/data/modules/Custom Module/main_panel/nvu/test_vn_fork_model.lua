-- Plain-Lua tests for the Virtual Navigator Fork helper.

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local model_path = source:gsub("test_vn_fork_model.lua$", "vn/vn_fork_model.lua")
local model = dofile(model_path)

local function near(actual, expected, epsilon, message)
    if math.abs(actual - expected) > (epsilon or 0.0001) then
        error(string.format("%s expected=%s actual=%s", message or "near", expected, actual), 2)
    end
end

local function equal(actual, expected, message)
    if actual ~= expected then error((message or "equal") .. " expected=" .. tostring(expected) .. " actual=" .. tostring(actual), 2) end
end

near(model.arrivalCourse({ DTK = 350 }, 20), 10, 0.001, "positive wrap")
near(model.arrivalCourse({ DTK = 5 }, -20), 345, 0.001, "negative wrap")
near(model.arrivalCourse({ DTK = 10, OZMPU_p = 42 }, 20), 42, 0.001, "planned arrival course wins")
equal(model.validFork(0), nil, "zero fork")
equal(model.validFork("bad"), nil, "invalid fork")
near(model.courseForMode({ DTK = 100, OZMPU_p = 125 }, 25, 0), 100, 0.001, "departure mode")
near(model.courseForMode({ DTK = 100, OZMPU_p = 125 }, 25, 2), 125, 0.001, "arrival mode")
near(model.courseForMode({ DTK = 125, reference_resolved = true }, 25, 2), 125, 0.001,
    "resolved direct-to course is not shifted twice")

local legs = { { S = 100, fpa = 0 }, { S = 150, fpa = -1 }, { S = 100, fpa = -2 } }
equal(model.firstDescentLeg(legs), 2, "first descent leg")
equal(model.descentEligible(legs, 1, -20), false, "before planned descent")
equal(model.descentEligible(legs, 2, -100), true, "planned descent")

local legacy = { { S = 250 }, { S = 100 } }
equal(model.descentEligible(legacy, 1, -250), false, "legacy outside 300 km")
equal(model.descentEligible(legacy, 1, -150), true, "legacy inside 300 km")

local timer, triggered = model.updateDescentTimer(0, -400, true, 9)
equal(triggered, false, "debounce before ten seconds")
timer, triggered = model.updateDescentTimer(timer, -400, true, 1)
equal(triggered, true, "debounce at ten seconds")
timer, triggered = model.updateDescentTimer(timer, -50, true, 1)
near(timer, 0, 0.001, "timer resets above minus 100")
equal(triggered, false, "reset clears trigger")

print("test_vn_fork_model: PASS")
