-- Unit test for TopoJSON parser
-- Run this from SASL console after loading the module

local topojson = request("gis/topojson.lua")

-- Mock SASL logging functions if not available
if not sasl then
    sasl = {
        logInfo = function(msg) print("[INFO] " .. msg) end,
        logWarning = function(msg) print("[WARN] " .. msg) end,
        logError = function(msg) print("[ERROR] " .. msg) end,
    }
end

local function assertEquals(actual, expected, message)
    if actual ~= expected then
        sasl.logError("FAIL: " .. message)
        sasl.logError("  Expected: " .. tostring(expected))
        sasl.logError("  Actual:   " .. tostring(actual))
        return false
    end
    sasl.logInfo("PASS: " .. message)
    return true
end

local function assertNear(actual, expected, tolerance, message)
    if math.abs(actual - expected) > tolerance then
        sasl.logError("FAIL: " .. message)
        sasl.logError("  Expected: " .. tostring(expected) .. " ± " .. tostring(tolerance))
        sasl.logError("  Actual:   " .. tostring(actual))
        return false
    end
    sasl.logInfo("PASS: " .. message)
    return true
end

-------------------------------------------------------------------------------
-- Test 1: Arc Decoding
-------------------------------------------------------------------------------
local function testArcDecoding()
    sasl.logInfo("\n=== Test 1: Arc Decoding ===")

    -- Test data: delta-encoded arc
    local arc = {{0, 0}, {100, 50}, {-50, 100}}
    local transform = {
        scale = {0.01, 0.01},
        translate = {-180, -90}
    }

    local coords = topojson.decodeArc(arc, transform)

    -- Expected values:
    -- Point 1: x=0, y=0 → lon = 0*0.01 + (-180) = -180, lat = 0*0.01 + (-90) = -90
    -- Point 2: x=100, y=50 → lon = 100*0.01 + (-180) = -179, lat = 50*0.01 + (-90) = -89.5
    -- Point 3: x=50, y=150 → lon = 50*0.01 + (-180) = -179.5, lat = 150*0.01 + (-90) = -88.5

    assertEquals(#coords, 3, "Arc should have 3 points")
    assertNear(coords[1][1], -180, 0.0001, "Point 1 longitude")
    assertNear(coords[1][2], -90, 0.0001, "Point 1 latitude")
    assertNear(coords[2][1], -179, 0.0001, "Point 2 longitude")
    assertNear(coords[2][2], -89.5, 0.0001, "Point 2 latitude")
    assertNear(coords[3][1], -179.5, 0.0001, "Point 3 longitude")
    assertNear(coords[3][2], -88.5, 0.0001, "Point 3 latitude")
end

-------------------------------------------------------------------------------
-- Test 2: Arc Decoding Without Transform
-------------------------------------------------------------------------------
local function testArcNoTransform()
    sasl.logInfo("\n=== Test 2: Arc Decoding Without Transform ===")

    -- Test with no quantization (direct coordinates)
    local arc = {{10, 20}, {5, 3}, {-2, 7}}
    local coords = topojson.decodeArc(arc, nil)

    -- Expected values:
    -- Point 1: x=10, y=20 → lon = 10, lat = 20
    -- Point 2: x=15, y=23 → lon = 15, lat = 23
    -- Point 3: x=13, y=30 → lon = 13, lat = 30

    assertEquals(#coords, 3, "Arc should have 3 points")
    assertNear(coords[1][1], 10, 0.0001, "Point 1 longitude")
    assertNear(coords[1][2], 20, 0.0001, "Point 1 latitude")
    assertNear(coords[2][1], 15, 0.0001, "Point 2 longitude")
    assertNear(coords[2][2], 23, 0.0001, "Point 2 latitude")
    assertNear(coords[3][1], 13, 0.0001, "Point 3 longitude")
    assertNear(coords[3][2], 30, 0.0001, "Point 3 latitude")
end

-------------------------------------------------------------------------------
-- Test 3: Simple TopoJSON Parsing
-------------------------------------------------------------------------------
local function testSimpleTopology()
    sasl.logInfo("\n=== Test 3: Simple TopoJSON Parsing ===")

    local topology = {
        type = "Topology",
        transform = {
            scale = {1, 1},
            translate = {0, 0}
        },
        arcs = {
            {{0, 0}, {10, 0}, {0, 10}, {-10, 0}, {0, -10}}  -- Square
        },
        objects = {
            test = {
                type = "GeometryCollection",
                geometries = {
                    {
                        type = "Polygon",
                        arcs = {{0}},
                        properties = {name = "Square"}
                    }
                }
            }
        }
    }

    local result = topojson.parseTopoJSON(topology, {shared_lines = false})

    assertEquals(type(result), "table", "Result should be a table")
    assertEquals(type(result.segments), "table", "Result should have segments")
    assertEquals(type(result.points), "table", "Result should have points")

    -- Should have at least one polygon (triangulated into segments)
    if #result.segments > 0 then
        sasl.logInfo("Generated " .. #result.segments .. " segments from polygon")
    else
        sasl.logWarning("No segments generated - check triangulation")
    end
end

-------------------------------------------------------------------------------
-- Test 4: Multi-Object TopoJSON
-------------------------------------------------------------------------------
local function testMultiObject()
    sasl.logInfo("\n=== Test 4: Multi-Object Selection ===")

    local topology = {
        type = "Topology",
        arcs = {
            {{0, 0}, {10, 0}}
        },
        objects = {
            first = {
                type = "LineString",
                arcs = {0},
                properties = {name = "First"}
            },
            second = {
                type = "LineString",
                arcs = {0},
                properties = {name = "Second"}
            }
        }
    }

    -- Should select first object by default
    local result1 = topojson.parseTopoJSON(topology)
    assertEquals(type(result1), "table", "Should parse first object by default")

    -- Should select named object
    local result2 = topojson.parseTopoJSON(topology, {object_name = "second"})
    assertEquals(type(result2), "table", "Should parse named object")
end

-------------------------------------------------------------------------------
-- Test 5: Invalid Input Handling
-------------------------------------------------------------------------------
local function testInvalidInput()
    sasl.logInfo("\n=== Test 5: Invalid Input Handling ===")

    -- Test with invalid topology type
    local invalid1 = {type = "FeatureCollection"}
    local result1 = topojson.parseTopoJSON(invalid1)
    assertEquals(#result1.segments, 0, "Should return empty for non-Topology")
    assertEquals(#result1.points, 0, "Should return empty points for non-Topology")

    -- Test with missing objects
    local invalid2 = {type = "Topology", arcs = {}}
    local result2 = topojson.parseTopoJSON(invalid2)
    assertEquals(#result2.segments, 0, "Should handle missing objects")

    -- Test with nonexistent object name
    local invalid3 = {
        type = "Topology",
        objects = {test = {type = "Point", coordinates = {0, 0}}}
    }
    local result3 = topojson.parseTopoJSON(invalid3, {object_name = "nonexistent"})
    assertEquals(#result3.segments, 0, "Should handle nonexistent object name")
end

-------------------------------------------------------------------------------
-- Test 6: All Geometry Types
-------------------------------------------------------------------------------
local function testGeometryTypes()
    sasl.logInfo("\n=== Test 6: All Geometry Types ===")

    local topology = {
        type = "Topology",
        arcs = {
            {{0, 0}, {10, 0}},  -- Line arc
            {{20, 0}, {5, 5}, {-5, 5}, {-5, -5}, {5, -5}}  -- Polygon arc
        },
        objects = {
            features = {
                type = "GeometryCollection",
                geometries = {
                    {type = "Point", coordinates = {5, 5}, properties = {type = "point"}},
                    {type = "MultiPoint", coordinates = {{0, 0}, {10, 10}}, properties = {type = "multipoint"}},
                    {type = "LineString", arcs = {0}, properties = {type = "line"}},
                    {type = "Polygon", arcs = {{1}}, properties = {type = "polygon"}},
                }
            }
        }
    }

    local result = topojson.parseTopoJSON(topology)

    -- Should have both points and segments
    sasl.logInfo("Generated " .. #result.points .. " points")
    sasl.logInfo("Generated " .. #result.segments .. " segments")

    if #result.points > 0 then
        sasl.logInfo("PASS: Points generated from Point/MultiPoint geometries")
    else
        sasl.logWarning("No points generated from Point/MultiPoint")
    end

    if #result.segments > 0 then
        sasl.logInfo("PASS: Segments generated from LineString/Polygon geometries")
    else
        sasl.logWarning("No segments generated from LineString/Polygon")
    end
end

-------------------------------------------------------------------------------
-- Run All Tests
-------------------------------------------------------------------------------
local function runAllTests()
    sasl.logInfo("\n" .. string.rep("=", 60))
    sasl.logInfo("TopoJSON Parser Unit Tests")
    sasl.logInfo(string.rep("=", 60))

    testArcDecoding()
    testArcNoTransform()
    testSimpleTopology()
    testMultiObject()
    testInvalidInput()
    testGeometryTypes()

    sasl.logInfo("\n" .. string.rep("=", 60))
    sasl.logInfo("All tests completed")
    sasl.logInfo(string.rep("=", 60) .. "\n")
end

-- Export test runner
return {
    runAllTests = runAllTests,
    testArcDecoding = testArcDecoding,
    testArcNoTransform = testArcNoTransform,
    testSimpleTopology = testSimpleTopology,
    testMultiObject = testMultiObject,
    testInvalidInput = testInvalidInput,
    testGeometryTypes = testGeometryTypes,
}