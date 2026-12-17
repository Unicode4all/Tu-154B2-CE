-- Lightweight procedure leg geometry tests. Run with:
--   local test = request("gis/test_procedure_legs.lua"); test.runAllTests()

local function ensure_request()
    if request then
        return
    end

    local source = debug.getinfo(1, "S").source:gsub("^@", "")
    local root = source:gsub("gis[/\\][^/\\]+$", "")
    local cache = {}
    function request(path)
        local full = root .. path
        if cache[full] then
            return cache[full]
        end
        local value = dofile(full)
        cache[full] = value
        return value
    end
end

ensure_request()

local legs = request("gis/procedure_legs.lua")
local geodesic = request("gis/geodesic.lua")

local M = {}

local fixIndex = {
    START = { lat = 55.0, lon = 37.0 },
    CENTER = { lat = 55.0, lon = 37.0 },
    RG = { lat = 54.5395, lon = 55.886944444 },
}

local function addFix(name, index)
    fixIndex[name] = {
        lat = 55.0 + index * 0.02,
        lon = 37.0 + index * 0.03,
    }
end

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

local function assert_near(actual, expected, tolerance, message)
    if math.abs((actual or 0) - expected) > tolerance then
        error(string.format("%s expected %.3f got %.3f", message or "assert_near", expected, actual or 0), 2)
    end
end

local function angle_difference(a, b)
    return math.abs(((a - b + 180) % 360) - 180)
end

local function chord_offset(point, first, last)
    local dx = last.lon - first.lon
    local dy = last.lat - first.lat
    local len2 = dx * dx + dy * dy
    if len2 <= 0 then
        return 0
    end
    return math.abs(dx * (first.lat - point.lat) - (first.lon - point.lon) * dy) / math.sqrt(len2)
end

local function assert_curved_arc(leg, message)
    local points = leg.geometry and leg.geometry.points or {}
    assert_true(#points > 3, (message or "arc") .. " has sampled points")
    local first = points[1]
    local last = points[#points]
    local maxOffset = 0
    for index = 2, #points - 1 do
        maxOffset = math.max(maxOffset, chord_offset(points[index], first, last))
    end
    assert_true(maxOffset > 0.001, (message or "arc") .. " is not collapsed onto a straight chord")
end

local function makeRecord(pathTerminator, index)
    local fix = "F" .. tostring(index)
    addFix(fix, index)
    return {
        pathTerminator = pathTerminator,
        fixIdent = fix,
        recommendedNavaidIdent = "CENTER",
        centerFixIdent = "CENTER",
        turnDirection = index % 2 == 0 and "R" or "L",
        course = 45 + index,
        distance = 6,
        constraints = {
            altitudeDescriptor = "+",
            altitude1 = 3000 + index,
            speedLimit = 220,
        },
    }
end

function M.testAllObservedTerminators()
    local prev = { lat = 55.0, lon = 37.0 }
    local context = {
        startPoint = prev,
        fixIndex = fixIndex,
    }

    for index, pt in ipairs(legs.SUPPORTED_PATH_TERMINATORS) do
        local record = makeRecord(pt, index)
        if legs.OPEN_ENDED_TERMINATORS[pt] then
            record.fixIdent = ""
        end

        local leg = legs.normalizeLeg(record, context, prev, { disableSaslLookup = true })
        assert_true(leg.pathTerminator == pt, "path terminator preserved for " .. pt)
        assert_true(leg.geometry ~= nil, "geometry present for " .. pt)
        assert_true(#(leg.geometry.points or {}) >= 1, "geometry points present for " .. pt)
        if legs.OPEN_ENDED_TERMINATORS[pt] then
            assert_true(leg.flags.openEnded == true, "open-ended flag set for " .. pt)
            assert_true(leg.geometry.flags.openEnded == true, "open-ended geometry metadata set for " .. pt)
        end
        if leg.endPoint then
            prev = leg.endPoint
            context.startPoint = prev
        end
    end
end

function M.testHoldGeometryIsTrackAligned()
    local fix = { lat = 55.0, lon = 37.0 }
    local inbound = 37.0
    local outbound = (inbound + 180) % 360

    for _, turn in ipairs({ "R", "L" }) do
        local leg = legs.normalizeLeg({
            pathTerminator = "HM",
            fixIdent = "HOLD",
            turnDirection = turn,
            course = inbound,
        }, {
            fixIndex = { HOLD = fix },
        }, nil, { disableSaslLookup = true })

        local points = leg.geometry and leg.geometry.points or {}
        assert_eq(#points, 53, turn .. " hold uses sampled straight legs and semicircular turns")
        assert_true(leg.geometry.flags.hold == true, turn .. " hold metadata preserved")
        assert_eq(leg.geometry.flags.turnDirection, turn, turn .. " hold turn direction preserved")

        local function bearing(first, last)
            return geodesic.initialBearing(
                points[first].lat,
                points[first].lon,
                points[last].lat,
                points[last].lon
            )
        end

        local outbound_bearing = bearing(1, 2)
        local inbound_bearing = bearing(27, 28)
        assert_true(angle_difference(outbound_bearing, outbound) < 0.2,
            turn .. " hold outbound leg is reciprocal to published inbound course")
        assert_true(angle_difference(inbound_bearing, inbound) < 0.2,
            turn .. " hold inbound leg follows published course")

        -- Right-hand: outbound leg to the right of the inbound track
        local expected_offset = (inbound + (turn == "R" and 90 or -90)) % 360
        local actual_offset = bearing(9, 27)
        assert_true(angle_difference(actual_offset, expected_offset) < 0.2,
            turn .. " hold remains on the correct turning side")

        assert_true(angle_difference(bearing(8, 9), bearing(9, 10)) < 6,
            turn .. " hold outbound turn joins its straight leg tangentially")
        assert_true(angle_difference(bearing(26, 27), bearing(27, 28)) < 6,
            turn .. " hold first turn joins the inbound leg tangentially")
        assert_true(angle_difference(bearing(34, 35), bearing(35, 36)) < 6,
            turn .. " hold inbound turn joins its straight leg tangentially")
        assert_true(angle_difference(bearing(52, 53), bearing(1, 2)) < 6,
            turn .. " hold closes tangentially at the fix")
    end
end

function M.testApproachRoleDecoding()
    local expected = {
        A = "IAF",
        C = "IAF",
        I = "IF",
        F = "FAF",
        M = "MAPt",
        H = "HOLD",
    }
    for code, role in pairs(expected) do
        local leg = legs.normalizeLeg({
            pathTerminator = "IF",
            fixIdent = "ROLEFIX",
            waypointDescription = "E  " .. code,
        }, {
            procedure = { kind = "APPCH" },
            fixIndex = { ROLEFIX = { lat = 55, lon = 37 } },
        }, nil, { disableSaslLookup = true })
        assert_eq(leg.role, role, "waypoint description role " .. code)
    end
end

function M.testDerivedHoldUsesIncomingTrackWhenCourseIsBlank()
    local uu422 = { lat = 54.323222222, lon = 55.602555556 }
    local uu421 = { lat = 54.431416667, lon = 55.474722222 }
    local procedure = {
        kind = "APPCH",
        ident = "I14RZ",
        initialTransitions = {},
        finalLegs = {},
        missedApproachLegs = {
            {
                pathTerminator = "DF",
                fixIdent = "UU422",
                turnDirection = "R",
            },
            {
                pathTerminator = "TF",
                fixIdent = "UU421",
                waypointDescription = "E  H",
                course = nil,
            },
        },
    }

    local built = legs.buildSelection({
        kind = "APPCH",
        procedure = procedure,
        airport = { runways = {} },
        ident = "I14RZ",
    }, {
        fixIndex = {
            UU421 = uu421,
            UU422 = uu422,
        },
        disableSaslLookup = true,
    })

    assert_eq(#built.missedApproach, 3, "blank-course holding fix appends a derived hold")
    local track_leg = built.missedApproach[2]
    local hold = built.missedApproach[3]
    assert_eq(track_leg.fix, "UU421", "incoming track terminates at the holding fix")
    assert_true(hold.flags.derivedHold == true, "UU421 hold is derived from waypoint description")

    local expected_course = geodesic.initialBearing(uu422.lat, uu422.lon, uu421.lat, uu421.lon)
    assert_true(angle_difference(hold.course, expected_course) < 0.2,
        "derived hold exposes the incoming geographic track as its course")

    local points = hold.geometry.points
    local hold_inbound = geodesic.initialBearing(
        points[27].lat,
        points[27].lon,
        points[28].lat,
        points[28].lon
    )
    assert_true(angle_difference(hold_inbound, expected_course) < 0.2,
        "derived hold racetrack aligns with the incoming UU422-UU421 track")
end

function M.testAltitudeToDirectTurnPreviewMatchesUwuuTopology()
    local runway = { lat = 54.570578333, lon = 55.842940000 }
    local uu422 = { lat = 54.323222222, lon = 55.602555556 }
    local procedure = {
        kind = "APPCH",
        ident = "I14RZ",
        initialTransitions = {},
        finalLegs = {},
        missedApproachLegs = {
            {
                pathTerminator = "CA",
                course = 138.0,
                altitudeDescriptor = "+",
                altitude1 = 1700,
            },
            {
                pathTerminator = "DF",
                fixIdent = "UU422",
                turnDirection = "R",
            },
        },
    }

    local built = legs.buildSelection({
        kind = "APPCH",
        procedure = procedure,
        runway = "14R",
        airport = {
            runways = {
                RW14R = {
                    latitude = runway.lat,
                    longitude = runway.lon,
                },
            },
        },
        ident = "I14RZ",
    }, {
        fixIndex = { UU422 = uu422 },
        disableSaslLookup = true,
    })

    assert_eq(#built.missedApproach, 2, "UWUU altitude-to-direct sequence builds two legs")
    local climb = built.missedApproach[1]
    local turn = built.missedApproach[2]
    local climb_distance_nm = geodesic.haversineDistance(
        climb.geometry.points[1].lat,
        climb.geometry.points[1].lon,
        climb.endPoint.lat,
        climb.endPoint.lon
    ) / 1.852
    assert_near(climb_distance_nm, 6.0, 0.05, "altitude-terminated preview does not use the generic 25 NM ray")
    assert_true(angle_difference(
        geodesic.initialBearing(
            climb.geometry.points[1].lat,
            climb.geometry.points[1].lon,
            climb.endPoint.lat,
            climb.endPoint.lon
        ),
        138.0
    ) < 0.2, "UWUU climb preview follows the published 138 course")

    local points = turn.geometry.points
    local max_heading_change = 0
    local previous_bearing = nil
    for index = 1, #points - 1 do
        local bearing = geodesic.initialBearing(
            points[index].lat,
            points[index].lon,
            points[index + 1].lat,
            points[index + 1].lon
        )
        if previous_bearing then
            max_heading_change = math.max(max_heading_change, angle_difference(bearing, previous_bearing))
        end
        previous_bearing = bearing
    end

    assert_true(turn.geometry.flags.turnPreview == true, "UU422 DF leg keeps turn-preview metadata")
    assert_eq(turn.geometry.flags.turnDirection, "R", "UU422 DF preview preserves the right turn")
    assert_true((turn.geometry.flags.turnArcPointCount or 0) > 4, "UU422 turn contains a sampled circular arc")
    assert_true(max_heading_change < 8, "circular turn joins both adjacent tracks tangentially")
    assert_near(points[#points].lat, uu422.lat, 0.000001, "direct segment terminates at UU422 latitude")
    assert_near(points[#points].lon, uu422.lon, 0.000001, "direct segment terminates at UU422 longitude")
end

function M.testProcedureNavaidLookupUsesIdentifierOnly()
    local old_find = findNavAid
    local old_info = getNavAidInfo
    local old_not_found = NAV_NOT_FOUND
    local old_fix = NAV_FIX
    local old_vor = NAV_VOR
    local old_ndb = NAV_NDB
    local old_airport = NAV_AIRPORT
    local calls = {}

    NAV_NOT_FOUND = -1
    NAV_FIX = 1
    NAV_VOR = 2
    NAV_NDB = 3
    NAV_AIRPORT = 4
    findNavAid = function(fragment_name, fragment_id, lat, lon, frequency, nav_type)
        calls[#calls + 1] = {
            fragmentName = fragment_name,
            fragmentId = fragment_id,
            navType = nav_type,
        }
        if fragment_name == nil and fragment_id == "RG" and nav_type == NAV_VOR then
            return 42
        end
        return NAV_NOT_FOUND
    end
    getNavAidInfo = function(ref)
        if ref == 42 then
            return NAV_VOR, 54.5395, 55.886944444, 492, 11230, 130, "RG", "UFA"
        end
        return nil
    end

    local ok, err = pcall(function()
        local start = { lat = 54.570578333, lon = 55.84294 }
        local leg = legs.normalizeLeg({
            pathTerminator = "CD",
            recommendedNavaidIdent = "RG",
            recommendedNavaidSection = "D",
            course = 135.0,
            distance = 5.4,
        }, {
            startPoint = start,
            referencePoint = start,
        }, start, {
            getMagneticVariationEast = function()
                return 0
            end,
        })

        assert_true(#calls > 0, "procedure lookup calls the SASL navaid search")
        assert_true(calls[1].fragmentName == nil, "procedure lookup does not require the display name to match")
        assert_eq(calls[1].fragmentId, "RG", "procedure lookup searches by the CIFP navaid identifier")
        assert_true(leg.geometry.flags.courseToDme ~= nil,
            "RG VOR/DME resolves even though its display name is UFA")
        assert_eq(leg.geometry.flags.courseToDme.navaid, "RG", "resolved DME metadata keeps the RG identifier")
    end)

    findNavAid = old_find
    getNavAidInfo = old_info
    NAV_NOT_FOUND = old_not_found
    NAV_FIX = old_fix
    NAV_VOR = old_vor
    NAV_NDB = old_ndb
    NAV_AIRPORT = old_airport

    if not ok then
        error(err, 0)
    end
end

function M.testBuildSelectedProcedureRoute()
    local procedure = {
        kind = "APPCH",
        ident = "I07",
        isRNAV = false,
        classification = "ILS",
        initialTransitions = {},
        finalLegs = {
            makeRecord("IF", 101),
            makeRecord("CF", 102),
        },
        missedApproachLegs = {
            makeRecord("CA", 103),
            makeRecord("VM", 104),
        },
    }
    local fpln = {
        procedures = {
            approach = {
                kind = "APPCH",
                procedure = procedure,
                airport = { runways = {} },
                airportIcao = "TEST",
                ident = "I07",
            },
        },
    }

    local route = legs.buildSelectedProceduresRoute(fpln, {
        fixIndex = fixIndex,
        disableSaslLookup = true,
    })
    assert_true(#route.legs == 2, "active approach legs separated")
    assert_true(#route.missedApproach == 2, "missed approach legs separated")
    assert_true(route.missedApproach[1].flags.missedApproach == true, "missed flag set")
end

function M.testSuspiciousDuplicateFallback()
    local prev = { lat = 55.0, lon = 37.0 }
    local record = {
        pathTerminator = "CF",
        fixIdent = "DUP",
        course = 90,
        distance = 8,
    }
    local leg = legs.normalizeLeg(record, { referencePoint = prev }, prev, {
        disableSaslLookup = true,
        resolveFix = function()
            return { lat = -35.0, lon = 150.0 }
        end,
    })
    assert_true(#(leg.geometry.points or {}) >= 2, "fallback geometry has a segment")
    local end_point = leg.endPoint
    assert_true(end_point and end_point.lat > 54 and end_point.lat < 56, "fallback stays near previous leg")
end

function M.testDmeArcGeometryMetadata()
    local prev = { lat = 55.10, lon = 37.00 }
    fixIndex.ARCEND = { lat = 55.00, lon = 37.17 }
    local record = {
        pathTerminator = "AF",
        fixIdent = "ARCEND",
        recommendedNavaidIdent = "CENTER",
        centerFixIdent = "CENTER",
        turnDirection = "R",
        rho = 6.0,
    }
    local leg = legs.normalizeLeg(record, {
        startPoint = prev,
        referencePoint = prev,
        fixIndex = fixIndex,
    }, prev, { disableSaslLookup = true })
    assert_true(leg.kind == "arc", "AF leg is classified as arc")
    assert_true(leg.geometry and leg.geometry.flags and leg.geometry.flags.arcCenter ~= nil, "arc center metadata present")
    assert_true((leg.geometry.points and #leg.geometry.points or 0) > 3, "arc geometry is sampled into curved points")
    assert_true((leg.geometry.flags.arcRadiusNm or 0) > 0, "arc radius metadata present")
    assert_true(leg.geometry.flags.arcNavaid == "CENTER", "arc navaid metadata present")
end

function M.testDmeArcFromCifpRadials()
    local record = {
        pathTerminator = "AF",
        fixIdent = "CD14R",
        transitionIdent = "D020L",
        recommendedNavaidIdent = "RG",
        recommendedNavaidSection = "D",
        turnDirection = "L",
        theta = 315.0,
        rho = 12.4,
        course = 20.0,
    }
    local leg = legs.normalizeLeg(record, {
        referencePoint = fixIndex.RG,
        fixIndex = fixIndex,
    }, nil, { disableSaslLookup = true })
    assert_true(leg.kind == "arc", "AF DME leg is classified as arc")
    assert_curved_arc(leg, "D020L to CD14R left arc")
    local first = leg.geometry.points[1]
    local last = leg.geometry.points[#leg.geometry.points]
    assert_true(first and last and math.abs(first.lat - last.lat) > 0.001,
        "arc start and end are different DME radial fixes")
    assert_near(leg.geometry.flags.arcRadiusNm, 12.4, 0.05, "DME arc radius comes from rho distance")
    assert_true(leg.geometry.flags.arcNavaid == "RG", "DME arc navaid comes from recommended navaid")
    assert_true(leg.geometry.flags.turnDirection == "L", "left arc turn direction preserved")
    assert_true(leg.geometry.flags.arcStartIdent == "D020L", "left arc start fix label preserved")
    assert_true(leg.geometry.flags.arcEndIdent == "CD14R", "left arc end fix label preserved")
    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon, first.lat, first.lon), 20.0, 0.2,
        "left arc starts on CIFP course radial")
    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon, last.lat, last.lon), 315.0, 0.2,
        "left arc ends on CIFP theta radial")

    local badPrev = { lat = 56.0, lon = 37.0 }
    local corrected = legs.normalizeLeg(record, {
        referencePoint = fixIndex.RG,
        fixIndex = fixIndex,
    }, badPrev, { disableSaslLookup = true })
    assert_near(corrected.geometry.flags.arcRadiusNm, 12.4, 0.05,
        "bad previous IF fix does not corrupt AF DME arc radius")
    assert_curved_arc(corrected, "corrected DME arc")
end

function M.testDmeRadialsUseLocalMagneticVariation()
    local record = {
        pathTerminator = "AF",
        fixIdent = "CD14R",
        transitionIdent = "D020L",
        recommendedNavaidIdent = "RG",
        recommendedNavaidSection = "D",
        turnDirection = "L",
        theta = 315.0,
        rho = 12.4,
        course = 20.0,
    }
    local opts = {
        disableSaslLookup = true,
        getMagneticVariationEast = function()
            return 13.0
        end,
    }
    local leg = legs.normalizeLeg(record, {
        referencePoint = fixIndex.RG,
        fixIndex = fixIndex,
    }, nil, opts)
    local first = leg.geometry.points[1]
    local last = leg.geometry.points[#leg.geometry.points]

    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon, first.lat, first.lon), 33.0, 0.2,
        "DME arc start radial is converted from magnetic to true")
    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon, last.lat, last.lon), 328.0, 0.2,
        "DME arc end radial is converted from magnetic to true")
    assert_near(leg.geometry.flags.arcStartRadial, 20.0, 0.01,
        "published magnetic start radial remains available for labels")
    assert_near(leg.geometry.flags.arcEndRadial, 315.0, 0.01,
        "published magnetic end radial remains available for labels")

    local rendered = legs.buildArcRenderPoints(leg)
    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon,
        rendered.points[1].lat, rendered.points[1].lon), 33.0, 0.2,
        "renderer preserves corrected true start bearing")
    assert_true(string.find(rendered.startLabel or "", "R020", 1, true) ~= nil,
        "renderer labels the published magnetic radial")
end

function M.testUnselectedDmeTransitionsBecomeContext()
    local center = fixIndex.RG
    local function radial_fix(radial)
        local lat, lon = geodesic.destinationPoint(center.lat, center.lon, radial, 12.4 * 1.852)
        return { lat = lat, lon = lon }
    end
    local local_fixes = {
        RG = center,
        SEL = radial_fix(178),
        ALT = radial_fix(58),
        DUP = radial_fix(178),
    }
    local function arc_record(start_radial, end_radial, turn, fix)
        return {
            pathTerminator = "AF",
            fixIdent = fix,
            recommendedNavaidIdent = "RG",
            recommendedNavaidSection = "D",
            course = start_radial,
            theta = end_radial,
            rho = 12.4,
            turnDirection = turn,
        }
    end
    local procedure = {
        kind = "APPCH",
        ident = "GENERIC",
        finalLegs = {},
        missedApproachLegs = {},
        initialTransitions = {
            SELECTED = {
                legs = {
                    { pathTerminator = "IF", fixIdent = "SEL" },
                    arc_record(178, 247, "R", "S247"),
                },
            },
            ALTERNATE = {
                legs = {
                    { pathTerminator = "IF", fixIdent = "ALT" },
                    arc_record(58, 20, "L", "A020"),
                    arc_record(20, 315, "L", "A315"),
                },
            },
            DUPLICATE = {
                legs = {
                    { pathTerminator = "IF", fixIdent = "DUP" },
                    arc_record(178, 247, "R", "D247"),
                },
            },
        },
    }

    local built = legs.buildSelection({
        kind = "APPCH",
        procedure = procedure,
        transition = "SELECTED",
        airport = { runways = {} },
    }, {
        fixIndex = local_fixes,
        disableSaslLookup = true,
    })

    assert_eq(#built.legs, 2, "selected DME transition remains the active route")
    local context_arcs = 0
    local context_ifs = 0
    for _, leg in ipairs(built.contextLegs or {}) do
        assert_true(leg.context == true, "unselected transition leg is marked as chart context")
        if leg.kind == "arc" then
            context_arcs = context_arcs + 1
        elseif leg.pathTerminator == "IF" then
            context_ifs = context_ifs + 1
            assert_true(leg.contextLabel ~= nil, "context IF carries its radial/DME chart label")
            assert_true(leg.contextLabelPoint ~= nil, "context IF label is anchored to the DME arc start")
        end
    end
    assert_eq(context_arcs, 2, "unique unselected DME arc segments are included once")
    assert_eq(context_ifs, 2, "unselected DME transition IFs remain available for display")
end

function M.testUwuuRightDmeArcChain()
    local records = {
        {
            pathTerminator = "AF",
            fixIdent = "D247L",
            transitionIdent = "D178L",
            recommendedNavaidIdent = "RG",
            recommendedNavaidSection = "D",
            turnDirection = "R",
            theta = 247.0,
            rho = 12.4,
            course = 178.0,
        },
        {
            pathTerminator = "AF",
            fixIdent = "D291L",
            transitionIdent = "D178L",
            recommendedNavaidIdent = "RG",
            recommendedNavaidSection = "D",
            turnDirection = "R",
            theta = 291.3,
            rho = 12.4,
            course = 247.0,
        },
        {
            pathTerminator = "AF",
            fixIdent = "CD14R",
            transitionIdent = "D178L",
            recommendedNavaidIdent = "RG",
            recommendedNavaidSection = "D",
            turnDirection = "R",
            theta = 315.0,
            rho = 12.4,
            course = 291.0,
        },
    }
    local context = {
        referencePoint = fixIndex.RG,
        fixIndex = fixIndex,
    }
    local prev = nil
    for index, record in ipairs(records) do
        local leg = legs.normalizeLeg(record, context, prev, { disableSaslLookup = true })
        assert_true(leg.kind == "arc", "right chain leg " .. index .. " is arc")
        assert_curved_arc(leg, "right chain leg " .. index)
        assert_near(leg.geometry.flags.arcRadiusNm, 12.4, 0.05, "right chain radius preserved")
        assert_true(leg.geometry.flags.arcNavaid == "RG", "right chain navaid preserved")
        assert_true(leg.geometry.flags.turnDirection == "R", "right chain turn direction preserved")
        assert_true(leg.geometry.flags.arcEndIdent == record.fixIdent, "right chain end label preserved")
        prev = leg.endPoint
        context.referencePoint = prev
    end
    assert_true(prev and prev.ident == "CD14R", "right arc chain ends at CD14R")
end

function M.testUwuuMissedApproachGeometry()
    local procedure = {
        kind = "APPCH",
        ident = "D14R",
        isRNAV = false,
        classification = "VOR/DME",
        initialTransitions = {},
        finalLegs = {
            {
                pathTerminator = "IF",
                fixIdent = "CD14R",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                theta = 315.0,
                rho = 12.4,
                waypointDescription = "E  I",
            },
            {
                pathTerminator = "CF",
                fixIdent = "FD14R",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                theta = 315.0,
                rho = 7.4,
                course = 135.0,
                distance = 5.0,
                waypointDescription = "E  F",
            },
            {
                pathTerminator = "CF",
                fixIdent = "MD14R",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                theta = 315.0,
                rho = 3.2,
                course = 135.0,
                distance = 4.2,
                waypointDescription = "E  M",
            },
        },
        missedApproachLegs = {
            {
                pathTerminator = "CD",
                fixIdent = "",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                course = 135.0,
                distance = 5.4,
            },
            {
                pathTerminator = "DF",
                fixIdent = "RG",
                fixSection = "D",
                fixSubsection = "",
                turnDirection = "L",
            },
            {
                pathTerminator = "CF",
                fixIdent = "D291L",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                theta = 291.3,
                rho = 12.4,
                course = 291.0,
                distance = 12.4,
                waypointDescription = "EE H",
            },
        },
    }
    local built = legs.buildSelection({
        kind = "APPCH",
        procedure = procedure,
        airport = { runways = {} },
        ident = "D14R",
    }, {
        fixIndex = fixIndex,
        disableSaslLookup = true,
    })

    assert_eq(#built.legs, 3, "UWUU final active missed split remains three active legs")
    assert_eq(built.legs[1].pathTerminator, "IF", "final IF preserved")
    assert_eq(built.legs[2].pathTerminator, "CF", "final FD14R CF preserved")
    assert_eq(built.legs[3].pathTerminator, "CF", "final MD14R CF preserved")
    assert_eq(#built.missedApproach, 4, "derived hold is appended to three missed legs")

    local cd = built.missedApproach[1]
    assert_eq(cd.pathTerminator, "CD", "missed CD preserved")
    assert_true(cd.geometry.flags.courseToDme ~= nil, "CD course-to-DME metadata present")
    local cd_end = cd.endPoint
    local cd_radius_nm = geodesic.haversineDistance(fixIndex.RG.lat, fixIndex.RG.lon, cd_end.lat, cd_end.lon) / 1.852
    assert_near(cd_radius_nm, 5.4, 0.05, "CD terminates at D10.0 km RG internally as 5.4 NM")
    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon, cd_end.lat, cd_end.lon), 135.0, 0.5,
        "CD endpoint is on the outbound 135 radial")
    assert_true(cd.geometry.points[#cd.geometry.points].chartMarker == false,
        "anonymous course-to-DME endpoint does not render as a named chart fix")

    local df = built.missedApproach[2]
    assert_eq(df.pathTerminator, "DF", "missed DF preserved")
    assert_true(df.geometry.flags.turnPreview == true, "DF turn preview metadata present")
    assert_true(#df.geometry.points > 3, "DF turn preview has sampled geometry")
    assert_curved_arc(df, "DF left turn preview")
    assert_true(df.geometry.points[#df.geometry.points].chartMarker == false,
        "direct-to navaid endpoint does not duplicate navaid as a procedure fix")

    local cf = built.missedApproach[3]
    assert_eq(cf.pathTerminator, "CF", "missed outbound CF preserved")
    assert_eq(cf.fix, "D291L", "missed outbound CF terminates at D291L")
    local cf_end = cf.endPoint
    local cf_radius_nm = geodesic.haversineDistance(fixIndex.RG.lat, fixIndex.RG.lon, cf_end.lat, cf_end.lon) / 1.852
    assert_near(cf_radius_nm, 12.4, 0.05, "CF terminates at D23.0 km RG internally as 12.4 NM")
    assert_near(geodesic.initialBearing(fixIndex.RG.lat, fixIndex.RG.lon, cf_end.lat, cf_end.lon), 291.3, 0.5,
        "CF endpoint is on R291 RG")

    local hold = built.missedApproach[4]
    assert_eq(hold.pathTerminator, "HM", "derived hold leg appended")
    assert_true(hold.flags.derivedHold == true, "derived hold flag present")
    assert_true(hold.geometry.flags.hold == true, "derived hold has racetrack geometry")
    assert_eq(built.legs[1].role, "IF", "approach initial fix role is decoded")
    assert_eq(built.legs[2].role, "FAF", "approach final approach fix role is decoded")
    assert_eq(built.legs[3].role, "MAPt", "approach missed approach point role is decoded")
    assert_eq(hold.role, "HOLD", "derived hold role is decoded")
    assert_eq(hold.fix, "D291L", "derived hold is anchored at holding fix")
    assert_true(#hold.geometry.points > 20, "derived hold racetrack is sampled with rounded turns")
    -- No turn direction in the CIFP: the hold takes the missed approach's left turn (AIP: left)
    assert_eq(hold.turn, "L", "derived hold inherits the missed approach's left turn")
    assert_true(hold.flags.turnDerived == true, "inherited turn direction is flagged")
    local hp = hold.geometry.points
    assert_near(geodesic.initialBearing(hp[1].lat, hp[1].lon, hp[2].lat, hp[2].lon), 111.0, 0.5,
        "hold inbound side lies on R291 RG, drawn outward from the fix")
    assert_near(geodesic.initialBearing(hp[9].lat, hp[9].lon, hp[27].lat, hp[27].lon), 201.0, 0.5,
        "left-hand hold lies left (south-west) of the 291 inbound track")
end

function M.testHoldCourseIsMagnetic()
    local leg = legs.normalizeLeg({
        pathTerminator = "HM",
        fixIdent = "HOLD",
        turnDirection = "R",
        course = 291.0,
    }, {
        fixIndex = { HOLD = { lat = 54.7, lon = 55.5 } },
    }, nil, { magneticVariationEast = 13 })
    local p = leg.geometry.points
    assert_near(geodesic.initialBearing(p[27].lat, p[27].lon, p[28].lat, p[28].lon), 304.0, 0.5,
        "magnetic inbound 291 with 13E variation is flown on true 304")
end

function M.testMissedApproachStartsAtRunwayDepartureEnd()
    local airport = {
        runways = {
            {
                id1 = "14R",
                id2 = "32L",
                lat1 = 54.99,
                lon1 = 55.99,
                lat2 = 55.01,
                lon2 = 56.01,
            },
        },
    }
    local procedure = {
        kind = "APPCH",
        ident = "D14R",
        initialTransitions = {},
        finalLegs = {
            {
                pathTerminator = "IF",
                fixIdent = "MD14R",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                theta = 315.0,
                rho = 3.2,
            },
        },
        missedApproachLegs = {
            {
                pathTerminator = "CD",
                recommendedNavaidIdent = "RG",
                recommendedNavaidSection = "D",
                course = 135.0,
                distance = 5.4,
            },
        },
    }

    local built = legs.buildSelection({
        kind = "APPCH",
        procedure = procedure,
        airport = airport,
        runway = "RW14R",
        ident = "D14R",
    }, {
        fixIndex = fixIndex,
        disableSaslLookup = true,
    })

    local first = built.missedApproach[1].geometry.points[1]
    assert_near(first.lat, 55.01, 0.0001, "missed preview starts at runway departure end latitude")
    assert_near(first.lon, 56.01, 0.0001, "missed preview starts at runway departure end longitude")
end

function M.testBuildArcRenderPoints()
    local record = {
        pathTerminator = "AF",
        fixIdent = "CD14R",
        transitionIdent = "D020L",
        recommendedNavaidIdent = "RG",
        recommendedNavaidSection = "D",
        turnDirection = "L",
        theta = 315.0,
        rho = 12.4,
        course = 20.0,
    }
    local leg = legs.normalizeLeg(record, {
        referencePoint = fixIndex.RG,
        fixIndex = fixIndex,
    }, nil, { disableSaslLookup = true })

    local arc = legs.buildArcRenderPoints(leg)
    assert_true(arc ~= nil, "buildArcRenderPoints returns data for an arc leg")
    assert_true(#arc.points > 3, "buildArcRenderPoints emits a sampled curve")
    assert_true(arc.startLabel ~= nil and arc.endLabel ~= nil, "arc endpoint DME labels are formatted")
    assert_true(string.sub(arc.startLabel, 1, 4) == "R020", "start label uses CIFP course radial")
    assert_true(string.sub(arc.endLabel, 1, 4) == "R315", "end label uses CIFP theta radial")
    assert_true(string.find(arc.startLabel, "D23.0", 1, true) ~= nil, "label DME distance is radius in km")
    assert_true(string.find(arc.startLabel, "RG", 1, true) ~= nil, "label carries the DME navaid ident")
    assert_eq(arc.navaid, "RG", "arc navaid returned")
    -- endpoint points carry their labels for the renderer
    assert_true(arc.points[1].dmeLabel == arc.startLabel, "first point tagged with start label")
    assert_true(arc.points[#arc.points].dmeLabel == arc.endLabel, "last point tagged with end label")

    -- non-arc legs and nil input yield nil
    local tf = legs.normalizeLeg({ pathTerminator = "TF", fixIdent = "START" }, {
        fixIndex = fixIndex,
    }, nil, { disableSaslLookup = true })
    assert_true(legs.buildArcRenderPoints(tf) == nil, "non-arc leg returns nil")
    assert_true(legs.buildArcRenderPoints(nil) == nil, "nil leg returns nil")
end

function M.testBuildArcRenderPointsFromChord()
    -- Simulate the in-sim failure mode: the DME center navaid does not resolve,
    -- so the build falls back to a straight chord (no arcCenter flag). The
    -- endpoints DO resolve (via fixIndex). buildArcRenderPoints must reconstruct
    -- a curve from the chord + radius.
    local prev = { lat = 55.10, lon = 37.30 }
    fixIndex.ARCEND2 = { lat = 55.02, lon = 37.42 }
    local record = {
        pathTerminator = "AF",
        fixIdent = "ARCEND2",
        recommendedNavaidIdent = "NOSUCHVOR",
        centerFixIdent = "NOSUCHVOR",
        turnDirection = "R",
        rho = 8.0,
        course = 40.0,
        theta = 95.0,
    }
    local leg = legs.normalizeLeg(record, {
        startPoint = prev,
        referencePoint = prev,
        fixIndex = fixIndex,
    }, prev, { disableSaslLookup = true })

    assert_true(leg.kind == "arc", "AF leg without a resolvable center is still an arc")
    assert_true(leg.geometry and leg.geometry.flags and leg.geometry.flags.arcCenter == nil,
        "no arc center resolved (chord fallback in the builder)")

    local arc = legs.buildArcRenderPoints(leg)
    assert_true(arc ~= nil and #arc.points > 3, "chord fallback reconstructs a sampled curve")

    -- the reconstruction must bulge away from the chord (be a real arc)
    local first = arc.points[1]
    local last = arc.points[#arc.points]
    local max_off = 0
    for _, p in ipairs(arc.points) do
        max_off = math.max(max_off, chord_offset(p, first, last))
    end
    assert_true(max_off > 0.002, "reconstructed arc deviates from the chord")
    assert_true(arc.startLabel ~= nil and arc.endLabel ~= nil, "chord fallback still labels endpoints")
end

-- SID: runway transition -> common route -> enroute transition; STAR: enroute transition
-- -> common route -> runway transition. (UUEE SOTO3F from 06C used to put its CA/CF
-- runway legs after the common route, anchoring them far down the SID.)
function M.testSidStarSegmentOrder()
    local function fixes_of(route)
        local out = {}
        for _, leg in ipairs(route.legs) do
            out[#out + 1] = leg.fix
        end
        return table.concat(out, ",")
    end
    local function build(kind, procedure, runway, transition)
        local selection = {
            kind = kind,
            procedure = procedure,
            airport = { runways = {} },
            airportIcao = "TEST",
            ident = procedure.ident,
            runway = runway,
            transition = transition,
        }
        local fpln = { procedures = { [kind == "SID" and "sid" or "star"] = selection } }
        return legs.buildSelectedProceduresRoute(fpln, { fixIndex = fixIndex, disableSaslLookup = true })
    end

    local sid = {
        kind = "SID",
        ident = "TEST1A",
        commonLegs = { makeRecord("IF", 211), makeRecord("TF", 212) },
        segments = {
            RW06C = { ident = "RW06C", kind = "runway", legs = { makeRecord("CF", 211) } },
            EXIT = { ident = "EXIT", kind = "transition", legs = { makeRecord("TF", 213) } },
        },
        allLegs = {},
    }
    assert_true(fixes_of(build("SID", sid, "RW06C", "EXIT")) == "F211,F211,F212,F213",
        "SID flies runway transition, common route, then enroute transition")

    local star = {
        kind = "STAR",
        ident = "TEST1B",
        commonLegs = { makeRecord("TF", 222) },
        segments = {
            ENTRY = { ident = "ENTRY", kind = "transition", legs = { makeRecord("IF", 220), makeRecord("TF", 221) } },
            RW24L = { ident = "RW24L", kind = "runway", legs = { makeRecord("TF", 223) } },
        },
        allLegs = {},
    }
    assert_true(fixes_of(build("STAR", star, "RW24L", "ENTRY")) == "F220,F221,F222,F223",
        "STAR flies enroute transition, common route, then runway transition")
    assert_true(fixes_of(build("STAR", star, "RW24L", nil)) == "F222,F223",
        "STAR without a transition still ends with the runway transition")
end

function M.runAllTests()
    M.testAllObservedTerminators()
    M.testSidStarSegmentOrder()
    M.testHoldGeometryIsTrackAligned()
    M.testApproachRoleDecoding()
    M.testDerivedHoldUsesIncomingTrackWhenCourseIsBlank()
    M.testAltitudeToDirectTurnPreviewMatchesUwuuTopology()
    M.testProcedureNavaidLookupUsesIdentifierOnly()
    M.testBuildSelectedProcedureRoute()
    M.testSuspiciousDuplicateFallback()
    M.testDmeArcGeometryMetadata()
    M.testDmeArcFromCifpRadials()
    M.testDmeRadialsUseLocalMagneticVariation()
    M.testUnselectedDmeTransitionsBecomeContext()
    M.testUwuuRightDmeArcChain()
    M.testUwuuMissedApproachGeometry()
    M.testHoldCourseIsMagnetic()
    M.testMissedApproachStartsAtRunwayDepartureEnd()
    M.testBuildArcRenderPoints()
    M.testBuildArcRenderPointsFromChord()
    print("test_procedure_legs: PASS")
    return true
end

return M
