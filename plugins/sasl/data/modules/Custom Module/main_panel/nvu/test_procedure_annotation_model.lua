-- Plain-Lua tests for chart-style procedure annotations.

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local model_path = source:gsub("test_procedure_annotation_model%.lua$", "procedure_annotation_model.lua")
local model = dofile(model_path)

local M = {}

local function assert_true(value, message)
    if not value then
        error(message or "assertion failed", 2)
    end
end

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        error(string.format("%s expected=%s got=%s", message or "assert_eq", tostring(expected), tostring(actual)), 2)
    end
end

function M.testFormatting()
    assert_eq(model.detailLevel(150), "detail", "150 km uses detailed annotations")
    assert_eq(model.detailLevel(151), "standard", "medium range uses standard annotations")
    assert_eq(model.detailLevel(401), "overview", "wide range uses overview annotations")

    assert_eq(model.formatAltitudeConstraint({
        altitudeDescriptor = "+",
        altitude1Raw = "FL070",
        altitude1 = 7000,
    }), "≥ 2134 m (FL070)", "flight level token is preserved, metres first")
    assert_eq(model.formatAltitudeConstraint({
        altitudeDescriptor = "-",
        altitude1Raw = "03000",
        altitude1 = 3000,
    }), "≤ 914 m (3000')", "metres first, feet in parentheses")
    assert_eq(model.formatAltitudeConstraint({
        altitudeDescriptor = "B",
        altitude1 = 5000,
        altitude2 = 3000,
    }), "914–1524 m (3000'–5000')", "altitude window is ordered")
    assert_eq(model.formatAltitudeConstraint({
        altitudeDescriptor = "B",
        altitude1Raw = "FL150",
        altitude1 = 15000,
        altitude2Raw = "FL130",
        altitude2 = 13000,
    }), "3962–4572 m (FL130–FL150)", "flight-level window keeps its tokens")
    assert_eq(model.formatSpeedConstraint({ speedLimit = 225 }), "417 km/h (225 kt)",
        "speed is shown in kilometres per hour first")
    assert_eq(model.formatDistance(12.4), "23.0 km (12.4 NM)", "distance is metric first")
    assert_eq(model.formatDme(20, 12.4, "RG"), "R020  23.0 km (12.4 NM)  RG", "DME label is metric first")
end

function M.testAdaptiveAnnotations()
    local points = {
        { lat = 55.0, lon = 37.0 },
        { lat = 55.1, lon = 37.1 },
        { lat = 55.2, lon = 37.2 },
    }
    local route = {
        legs = {
            {
                pathTerminator = "CF",
                fix = "FAFIX",
                role = "FAF",
                constraints = {
                    altitudeDescriptor = "+",
                    altitude1Raw = "03000",
                    altitude1 = 3000,
                    speedLimit = 210,
                },
                raw = { course = 135, distance = 5.0 },
                geometry = { points = points },
                endPoint = points[#points],
            },
            {
                pathTerminator = "TF",
                fix = "PLAIN",
                constraints = {},
                raw = {},
                geometry = { points = points },
                endPoint = points[#points],
            },
        },
        contextLegs = {
            {
                pathTerminator = "IF",
                fix = "ALTIAF",
                role = "IAF",
                constraints = {},
                raw = {},
                contextLabel = "R020  23.0 km (12.4 NM)  REF",
                geometry = { points = { points[1] } },
                endPoint = points[1],
            },
        },
        missedApproach = {
            {
                pathTerminator = "HM",
                fix = "HOLD",
                role = "HOLD",
                constraints = {},
                raw = {},
                geometry = { points = points },
                endPoint = points[#points],
            },
        },
    }

    local detailed = model.buildForRoute(route, { rangeKm = 100 })
    assert_eq(detailed.annotations[1].kind, "callout", "highest-priority item is a callout")
    assert_eq(detailed.annotations[1].role, "FAF", "active FAF wins collision priority")
    local has_leg_text = false
    local hold_arrows = 0
    for _, annotation in ipairs(detailed.annotations) do
        if annotation.kind == "leg_text" then
            has_leg_text = true
        end
        if annotation.kind == "arrow" and annotation.leg.role == "HOLD" then
            hold_arrows = hold_arrows + 1
        end
    end
    assert_true(has_leg_text, "detailed range includes published course and distance")
    assert_eq(hold_arrows, 2, "hold pattern receives two direction arrows")

    local standard = model.buildForRoute(route, { rangeKm = 250 })
    for _, annotation in ipairs(standard.annotations) do
        assert_true(annotation.kind ~= "leg_text", "standard range hides secondary leg text")
    end

    local overview = model.buildForRoute(route, { rangeKm = 500 })
    for _, annotation in ipairs(overview.annotations) do
        if annotation.kind == "callout" then
            assert_true(annotation.role == "FAF" or annotation.role == "IAF" or annotation.role == "HOLD",
                "overview callouts contain only critical roles")
        end
        assert_true(not (annotation.kind == "arrow" and annotation.context),
            "overview hides context direction arrows")
    end
end

function M.testSyntheticDistanceSuppression()
    local route = {
        legs = {
            {
                pathTerminator = "CA",
                fix = "",
                constraints = { altitude1 = 1700 },
                distance = 6,
                raw = { course = 138, distance = nil },
                geometry = {
                    points = {
                        { lat = 54.5, lon = 55.8 },
                        { lat = 54.4, lon = 55.9 },
                    },
                },
                endPoint = { lat = 54.4, lon = 55.9 },
            },
        },
    }
    local built = model.buildForRoute(route, { rangeKm = 100 })
    for _, annotation in ipairs(built.annotations) do
        if annotation.kind == "leg_text" then
            assert_true(not string.find(annotation.lines[1], "6.0 NM", 1, true),
                "preview distance is not presented as published")
        end
    end
end

function M.testDuplicateFixCalloutsPreferActiveRoute()
    local point = { lat = 54.5, lon = 55.8 }
    local duplicate = {
        pathTerminator = "IF",
        fix = "D058L",
        role = "IAF",
        constraints = {},
        raw = {},
        geometry = { points = { point } },
        endPoint = point,
    }
    local active = {
        pathTerminator = "IF",
        fix = "D058L",
        role = "IF",
        constraints = { altitude1 = 3000 },
        raw = {},
        geometry = { points = { point } },
        endPoint = point,
    }
    local built = model.buildForRoute({
        contextLegs = { duplicate },
        legs = { active },
    }, { rangeKm = 100 })

    local matching = {}
    for _, annotation in ipairs(built.annotations) do
        if annotation.kind == "callout" and annotation.leg.fix == "D058L" then
            matching[#matching + 1] = annotation
        end
    end
    assert_eq(#matching, 1, "same fix and anchor emits one callout")
    assert_eq(matching[1].class, "active", "active-route callout wins over context duplicate")
end

-- UUEE SOTO3F: the 06C runway transition's CF ends ~110 m off EE810, where the
-- common route's IF sits on the published fix. Same fix, one callout; the same
-- ident far away (a different fix) still gets its own.
function M.testNearbyDuplicateFixCalloutsMerge()
    local function leg(path, point)
        return {
            pathTerminator = path,
            fix = "EE810",
            constraints = { altitudeDescriptor = "-", altitude1 = 4000, speedLimit = 250 },
            raw = {},
            geometry = { points = { point } },
            endPoint = point,
        }
    end
    local function count(route)
        local n = 0
        for _, annotation in ipairs(model.buildForRoute(route, { rangeKm = 23 }).annotations) do
            if annotation.kind == "callout" then n = n + 1 end
        end
        return n
    end
    local fix = { lat = 55.9786111, lon = 37.6900000 }
    assert_eq(count({ legs = { leg("CF", { lat = 55.9777570, lon = 37.6911647 }), leg("IF", fix) } }), 1,
        "constructed endpoint next to the published fix merges")
    assert_eq(count({ legs = { leg("CF", { lat = 56.0618500, lon = 37.6599740 }), leg("IF", fix) } }), 2,
        "same ident 9 km away stays separate")
end

function M.runAllTests()
    M.testFormatting()
    M.testAdaptiveAnnotations()
    M.testSyntheticDistanceSuppression()
    M.testDuplicateFixCalloutsPreferActiveRoute()
    M.testNearbyDuplicateFixCalloutsMerge()
    print("test_procedure_annotation_model: PASS")
    return true
end

return M
