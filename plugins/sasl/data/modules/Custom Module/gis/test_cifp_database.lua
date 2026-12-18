-- Lightweight CIFP parser tests. Run with:
--   local test = request("gis/test_cifp_database.lua"); test.runAllTests()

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

local cifp = request("gis/cifp_database.lua")

local M = {}

local fixtures = {
    USRR = {
        "RWY:RW07 ,     ,      ,00180, ,IGK ,1,   ;N61203762,E073223387,0000;",
        "RWY:RW25 ,     ,      ,00194, ,IAM ,1,   ;N61203821,E073254157,0000;",
        "SID:010,2,ANIK1C,RW07, , , , ,    , ,   ,CA, , , , , ,      ,    ,    ,0730,    ,+,02150,     ,02600, ,   ,    ,   ,USRR,US,P,A, , , , ;",
        "SID:015,2,ANIK1C,RW07, , , , ,    ,R,   ,VI, , , , , ,      ,    ,    ,2070,    , ,     ,     ,     , ,   ,    ,   , , , , , , , , ;",
        "SID:020,2,ANIK1C,RW07,ANIKI,US,E,A,EEC , ,   ,CF, ,GV,US,D, ,      ,2289,0496,2370,0500, ,     ,     ,     , ,   ,    ,   , , , , , , , , ;",
        "APPCH:010,A,I07,GK1,GK,US,P,N,E  C, ,   ,IF, , , , , ,      ,    ,    ,    ,    , ,FL040,     ,     , ,   ,    ,   , , , , , ,0,N,S;",
        "APPCH:020,A,I07,GK1,GK,US,P,N,EY  , ,   ,FC, ,GV,US,D, ,      ,2506,0034,2800,0070, ,02150,     ,     , ,   ,    ,   , , , , , ,0,N,S;",
        "APPCH:010,I,I07, ,CF07,US,P,C,E  I, ,   ,IF, ,IGK,US,P,I,      ,2526,0087,    ,    ,I,01830,01830,     , ,   ,    ,   , , , , , ,0,N,S;",
        "APPCH:020,I,I07, ,FF07,US,P,C,E  F, ,   ,CF, ,IGK,US,P,I,      ,2526,0067,0730,0020,G,01830,01830,     , ,   ,-300,   ,USRR,US,P,A, ,0,N,S;",
        "APPCH:030,I,I07, ,RW07,US,P,G,G  M, ,   ,CF, ,IGK,US,P,I,      ,2527,0017,0730,0050, ,00232,     ,     , ,   ,-300,   , , , , , ,0,N,S;",
        "APPCH:040,I,I07, , , , , ,  M , ,   ,CA, , , , , ,      ,    ,    ,0730,    ,+,00840,     ,     , ,   ,    ,   , , , , , ,0,N,S;",
        "APPCH:050,I,I07, , , , , , E  ,L,   ,VM,Y, , , , ,      ,    ,    ,2530,    , ,02150,     ,     , ,   ,    ,   , , , , , ,0,N,S;",
    },
    UWUU = {
        "RWY:RW14R,+0630,      ,00372, ,IPT ,2,   ;N54342347,E055505764,0000;",
        "SID:010,2,GAPM2J,RW14R,DE14R,UW,P,C,EY  , ,   ,DF, , , , , ,      ,    ,    ,    ,    , ,     ,     ,05000, ,   ,    ,   ,UWUU,UW,P,A, , , , ;",
        "SID:020,2,GAPM2J,RW14R, , , , ,    , ,   ,CD, ,RG,UW,D, ,      ,    ,    ,1380,0046, ,     ,     ,     , ,   ,    ,   , , , , , , , , ;",
        "SID:025,2,GAPM2J,RW14R,RG,UW,D, ,VY  ,L,   ,CF,Y,RG,UW,D, ,      ,0000,0000,2670,0040, ,     ,     ,     ,-,225,    ,   , , , , , , , , ;",
        "SID:030,2,GAPM2J,RW14R,GAPMA,UW,E,A,EEC , ,   ,TF, , , , , ,      ,    ,    ,    ,    ,+,FL080,     ,     , ,   ,    ,   , , , , , , , , ;",
        "APPCH:010,A,D14R,D020L,D020L,UW,P,C,E  A, ,   ,IF, , , , , ,      ,    ,    ,    ,    ,+,FL070,     ,07000, ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,A,D14R,D020L,CD14R,UW,P,C,EE B,L,   ,AF, ,RG,UW,D, ,      ,3150,0124,0200,    ,+,03000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:010,A,D14R,D058L,D058L,UW,P,C,E  A, ,   ,IF, , , , , ,      ,    ,    ,    ,    ,+,FL080,     ,07000, ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,A,D14R,D058L,D020L,UW,P,C,E   ,L,   ,AF, ,RG,UW,D, ,      ,0200,0124,0580,    ,+,FL070,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:030,A,D14R,D058L,CD14R,UW,P,C,EE B,L,   ,AF, ,RG,UW,D, ,      ,3150,0124,0200,    ,+,03000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:010,A,D14R,D178L,D178L,UW,P,C,E  A, ,   ,IF, , , , , ,      ,    ,    ,    ,    ,+,FL080,     ,07000, ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,A,D14R,D178L,D247L,UW,P,C,E   ,R,   ,AF, ,RG,UW,D, ,      ,2470,0124,1780,    ,+,FL070,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:030,A,D14R,D178L,D291L,UW,P,C,E   ,R,   ,AF, ,RG,UW,D, ,      ,2913,0124,2470,    ,+,05000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:040,A,D14R,D178L,CD14R,UW,P,C,EE B,R,   ,AF, ,RG,UW,D, ,      ,3150,0124,2910,    ,+,03000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:010,A,D14R,D247L,D247L,UW,P,C,E  A, ,   ,IF, , , , , ,      ,    ,    ,    ,    ,+,FL070,     ,07000, ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,A,D14R,D247L,D291L,UW,P,C,E   ,R,   ,AF, ,RG,UW,D, ,      ,2913,0124,2470,    ,+,05000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:030,A,D14R,D247L,CD14R,UW,P,C,EE B,R,   ,AF, ,RG,UW,D, ,      ,3150,0124,2910,    ,+,03000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:010,A,D14R,D291L,D291L,UW,P,C,E  C, ,   ,IF, , , , , ,      ,    ,    ,    ,    ,+,05000,     ,07000, ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,A,D14R,D291L,CD14R,UW,P,C,EE B,R,   ,AF, ,RG,UW,D, ,      ,3150,0124,2910,    ,+,03000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:010,D,D14R, ,CD14R,UW,P,C,E  I, ,   ,IF, ,RG,UW,D, ,      ,3150,0124,    ,    ,+,03000,     ,07000, ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,D,D14R, ,FD14R,UW,P,C,E  F, ,   ,CF, ,RG,UW,D, ,      ,3150,0074,1350,0050, ,02000,     ,     , ,   ,    ,   ,UWUU,UW,P,A, ,0, ,S;",
        "APPCH:030,D,D14R, ,MD14R,UW,P,C,E  M, ,   ,CF, ,RG,UW,D, ,      ,3150,0032,1350,0042, ,00682,     ,     , ,   ,-300,   , , , , , ,0, ,S;",
        "APPCH:040,D,D14R, , , , , ,  M , ,   ,CD, ,RG,UW,D, ,      ,    ,    ,1350,0054, ,     ,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:050,D,D14R, ,RG,UW,D, ,V   ,L,   ,DF, , , , , ,      ,    ,    ,    ,    , ,     ,     ,     ,-,225,    ,   , , , , , ,0, ,S;",
        "APPCH:060,D,D14R, ,D291L,UW,P,C,EE H, ,   ,CF, ,RG,UW,D, ,      ,2913,0124,2910,0124,+,03000,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
    },
    ULLI = {
        "RWY:RW10L,     ,      ,00061, ,IPU ,3,   ;N59483509,E030144347,0000;",
        "SID:010,5,KERI1A,RW28R,LI719,UL,P,C,E   , ,   ,CF, ,SPB,UL,D, ,      ,2745,0051,2750,0050, ,     ,     ,03500, ,   ,    ,   ,ULLI,UL,P,A, , , , ;",
        "SID:020,5,KERI1A,RW28R,LI709,UL,P,C,E   , ,   ,TF, , , , , ,      ,    ,    ,    ,    , ,     ,     ,     ,-,225,    ,   , , , , , , , , ;",
        "APPCH:010,D,D10L, ,LEPTO,UL,P,C,E  I, ,   ,IF, ,SPB,UL,D, ,      ,2750,0101,    ,    , ,02500,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:020,D,D10L, ,FD10L,UL,P,C,E  F, ,   ,CF, ,SPB,UL,D, ,      ,2750,0069,0950,0032, ,02000,     ,     , ,   ,    ,   ,ULLI,UL,P,A, ,0, ,S;",
        "APPCH:030,D,D10L, ,MD10L,UL,P,C,E  M, ,   ,CF, ,SPB,UL,D, ,      ,2752,0018,0950,0015, ,00403,     ,     , ,   ,-300,   , , , , , ,0, ,S;",
        "APPCH:040,D,D10L, ,SPB,UL,D, ,V M , ,   ,CF, ,SPB,UL,D, ,      ,0000,0000,0950,0018, ,     ,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:050,D,D10L, , , , , ,    , ,   ,CD, ,SPB,UL,D, ,      ,    ,    ,0950,0008, ,     ,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:060,D,D10L, , , , , ,    , ,   ,CI, , , , , ,      ,    ,    ,0350,    , ,     ,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:070,D,D10L, ,D065O,UL,P,C,E   , ,   ,CF, ,SPB,UL,D, ,      ,0650,0146,0650,0120, ,02500,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
        "APPCH:080,D,D10L, ,D065O,UL,P,C,EE H,R,   ,HM, , , , , ,      ,    ,    ,2450,0043,+,02500,     ,     , ,   ,    ,   , , , , , ,0, ,S;",
    },
}

local function assert_true(value, message)
    if not value then
        error(message or "assertion failed", 2)
    end
end

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        error(string.format("%s expected=%s actual=%s", message or "assert_eq", tostring(expected), tostring(actual)), 2)
    end
end

function M.testParseGrouping()
    local usrr = cifp.parseAirportLines(fixtures.USRR, "USRR", "fixture")
    assert_true(usrr.runways.RW07 ~= nil, "USRR RW07 parsed")
    assert_true(usrr.runways.RW07.latitude > 61 and usrr.runways.RW07.longitude > 73, "USRR runway coordinates parsed")
    assert_eq(#usrr.procedures.SID.ANIK1C.allLegs, 3, "USRR SID leg count")
    assert_eq(usrr.procedures.SID.ANIK1C.segments.RW07.legs[1].pathTerminator, "CA", "SID path terminator")
    assert_true(usrr.procedures.APPCH.I07.finalLegs[1] ~= nil, "USRR approach final parsed")
    assert_eq(#usrr.procedures.APPCH.I07.missedApproachLegs, 2, "USRR missed approach split")
end

function M.testClassificationAndFiltering()
    local uwuu = cifp.parseAirportLines(fixtures.UWUU, "UWUU", "fixture")
    local sid = uwuu.procedures.SID.GAPM2J
    assert_true(sid ~= nil and not sid.isRNAV, "UWUU conventional SID classified")
    assert_true(cifp.listProcedures(uwuu, "SID", { includeRNAV = false, runway = "14R" })[1] ~= nil,
        "UWUU conventional SID visible")

    local ulli = cifp.parseAirportLines(fixtures.ULLI, "ULLI", "fixture")
    assert_true(ulli.procedures.SID.KERI1A.isRNAV, "ULLI route type 5 SID classified RNAV")
    assert_eq(#cifp.listProcedures(ulli, "SID", { includeRNAV = false }), 0, "RNAV SID hidden by default")
    assert_eq(#cifp.listProcedures(ulli, "SID", { includeRNAV = true }), 1, "RNAV SID shown when enabled")
end

function M.testUwuuD14RGrouping()
    local uwuu = cifp.parseAirportLines(fixtures.UWUU, "UWUU", "fixture")
    local app = uwuu.procedures.APPCH.D14R
    assert_true(app ~= nil and not app.isRNAV, "UWUU D14R conventional approach parsed")
    assert_true(app.initialTransitions.D020L ~= nil, "D020L transition parsed")
    assert_true(app.initialTransitions.D058L ~= nil, "D058L transition parsed")
    assert_true(app.initialTransitions.D178L ~= nil, "D178L transition parsed")
    assert_true(app.initialTransitions.D247L ~= nil, "D247L transition parsed")
    assert_true(app.initialTransitions.D291L ~= nil, "D291L transition parsed")
    assert_eq(#app.initialTransitions.D020L.legs, 2, "D020L transition has IF plus AF")
    assert_eq(app.initialTransitions.D020L.legs[1].altitude1Raw, "FL070",
        "raw flight-level token is preserved")
    assert_eq(app.initialTransitions.D020L.legs[1].constraints.altitude1Raw, "FL070",
        "raw flight-level token is available through constraints")
    assert_eq(#app.initialTransitions.D058L.legs, 3, "D058L transition has chained AF legs")
    assert_eq(#app.initialTransitions.D178L.legs, 4, "D178L transition has right arc chain")
    assert_eq(app.initialTransitions.D178L.legs[2].pathTerminator, "AF", "D178L transition keeps AF leg")
    assert_eq(app.initialTransitions.D178L.legs[2].recommendedNavaidIdent, "RG", "AF leg keeps DME navaid")
    assert_eq(app.initialTransitions.D178L.legs[2].recommendedNavaidSection, "D", "AF leg keeps DME section")
    assert_eq(#app.finalLegs, 3, "D14R final segment stops at MAP")
    assert_eq(#app.missedApproachLegs, 3, "D14R missed approach split after MAP")
    assert_eq(app.finalLegs[1].pathTerminator, "IF", "D14R final starts at CD14R IF")
    assert_eq(app.finalLegs[2].pathTerminator, "CF", "D14R final keeps FD14R CF")
    assert_eq(app.finalLegs[3].pathTerminator, "CF", "D14R final keeps MD14R CF")
    assert_eq(app.missedApproachLegs[1].pathTerminator, "CD", "D14R missed starts with course-to-DME")
    assert_eq(app.missedApproachLegs[2].pathTerminator, "DF", "D14R missed keeps turn/direct-to RG")
    assert_eq(app.missedApproachLegs[2].fixIdent, "RG", "D14R missed DF targets RG")
    assert_eq(app.missedApproachLegs[3].pathTerminator, "CF", "D14R missed keeps outbound CF")
    assert_eq(app.missedApproachLegs[3].fixIdent, "D291L", "D14R missed outbound targets D291L")
    assert_true(string.find(app.missedApproachLegs[3].waypointDescription or "", "H", 1, true) ~= nil,
        "D14R missed final fix carries holding marker")
end

function M.testSelectionAndBareMatch()
    local usrr = cifp.parseAirportLines(fixtures.USRR, "USRR", "fixture")
    local selection = cifp.resolveSelection(usrr, "APP", "I07.GK1", { runway = "07" })
    assert_true(selection and selection.procedure.ident == "I07", "explicit APP selection")
    assert_eq(selection.transition, "GK1", "explicit transition preserved")

    local matches = cifp.matchBareToken({ { airport = usrr, kinds = { "SID", "APPCH" }, runway = "07" } }, "ANIK1C",
        { includeRNAV = false })
    assert_eq(#matches, 1, "bare SID match")
    assert_eq(matches[1].kind, "SID", "bare SID kind")

    local sid_selection = cifp.resolveSelection(usrr, "SID", "ANIK1C", { runway = "07" })
    local built = cifp.buildSelectionGeometry(sid_selection, { disableSaslLookup = true })
    assert_true(#built.legs >= 1, "SID selection builds legs")
    assert_true(#(built.legs[1].geometry.points or {}) >= 2, "SID vector starts at runway")
end

function M.testApproachIdentParsing()
    local function check(ident, exp_prefix, exp_runway, exp_variant)
        local prefix, runway, variant = cifp.parseApproachIdent(ident)
        assert_eq(prefix, exp_prefix, ident .. " prefix")
        assert_eq(runway, exp_runway, ident .. " runway")
        assert_eq(variant, exp_variant, ident .. " variant")
    end

    check("I05", "I", "RW05", "")
    check("R23", "R", "RW23", "")
    check("I04LZ", "I", "RW04L", "Z")
    check("I01-Z", "I", "RW01", "Z")
    check("D01RZ", "D", "RW01R", "Z")
    check("D01LU", "D", "RW01L", "U")
    check("B26-Y", "B", "RW26", "Y")
    check("D03-2", "D", "RW03", "2")

    -- Variant approaches must still expose their runway so the UI can render
    -- "ILS. RWY 04L Z" instead of collapsing to a bare "ILS".
    local airport = cifp.parseAirportLines({
        "APPCH:010,I,I04LZ, ,FI04L,US,P,C,E  F, ,   ,IF, , , , , ,      ,    ,    ,    ,    , ,     ,     ,     , ,   ,    ,   , , , , , ,0,N,S;",
        "APPCH:020,I,I04LZ, ,RW04L,US,P,G,G  M, ,   ,CF, , , , , ,      ,    ,    ,    ,    , ,     ,     ,     , ,   ,    ,   , , , , , ,0,N,S;",
    }, "TEST", "fixture")
    local proc = airport.procedures.APPCH.I04LZ
    assert_true(proc ~= nil, "variant approach parsed")
    assert_eq(proc.approachSuffix, "Z", "variant suffix stored")
    assert_true(proc.runways.RW04L == true, "variant approach runway derived from ident")
end

function M.runAllTests()
    M.testParseGrouping()
    M.testClassificationAndFiltering()
    M.testUwuuD14RGrouping()
    M.testSelectionAndBareMatch()
    M.testApproachIdentParsing()
    print("test_cifp_database: PASS")
    return true
end

return M
