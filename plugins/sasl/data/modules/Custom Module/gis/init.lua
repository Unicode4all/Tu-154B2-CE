-- gis/init.lua: GIS module aggregator
-- Provides convenient access to all GIS functionality
--
-- Usage in SASL modules:
--   local gis = request("gis/init.lua")
--   local px, py = gis.projections.geoToGnomonic(...)
--   local parsed = gis.geojson.parseGeoJSON(...)
--   local points = gis.geodesic.subdivideGreatCircle(...)
--
-- Or load individual modules:
--   local projections = request("gis/projections.lua")
--   local geojson = request("gis/geojson.lua")

local M = {}

-- Load all submodules
M.projections = request("gis/projections.lua")
M.geojson = request("gis/geojson.lua")
M.topojson = request("gis/topojson.lua")
M.geodesic = request("gis/geodesic.lua")
M.map_funcs = request("gis/map_funcs.lua")
M.map_symbols = request("gis/map_symbols.lua")
M.navaid_database = request("gis/navaid_database.lua")
M.airway_database = request("gis/airway_database.lua")
M.fra_airspace = request("gis/fra_airspace.lua")
M.procedure_legs = request("gis/procedure_legs.lua")
M.cifp_database = request("gis/cifp_database.lua")

-- Re-export commonly used functions at top level for convenience

-- Projection functions
M.geoToGnomonic = M.projections.geoToGnomonic
M.gnomonicToGeo = M.projections.gnomonicToGeo
M.geoToMercator = M.projections.geoToMercator
M.mercatorToGeo = M.projections.mercatorToGeo
M.getProjectionFunc = M.projections.getProjectionFunc
M.getReverseProjectionFunc = M.projections.getReverseProjectionFunc

-- Backward compatibility aliases
M.geoToMap = M.projections.geoToGnomonic
M.mapToGeo = M.projections.gnomonicToGeo
M.geoToMapMercator = M.projections.geoToMercator
M.mapToGeoMercator = M.projections.mercatorToGeo

-- GeoJSON functions
M.parseGeoJSON = M.geojson.parseGeoJSON
M.loadGeoJSONFile = M.geojson.loadGeoJSONFile
M.computeBoundingBox = M.geojson.computeBoundingBox
M.triangulatePolygon = M.geojson.triangulatePolygon

-- TopoJSON functions
M.parseTopoJSON = M.topojson.parseTopoJSON
M.loadTopoJSONFile = M.topojson.loadTopoJSONFile
M.decodeArc = M.topojson.decodeArc

-- Geodesic functions
M.haversineDistance = M.geodesic.haversineDistance
M.initialBearing = M.geodesic.initialBearing
M.finalBearing = M.geodesic.finalBearing
M.subdivideGreatCircle = M.geodesic.subdivideGreatCircle
M.getArcSegments = M.geodesic.getArcSegments
M.midpoint = M.geodesic.midpoint
M.destinationPoint = M.geodesic.destinationPoint
M.crossTrackDistance = M.geodesic.crossTrackDistance
M.alongTrackDistance = M.geodesic.alongTrackDistance

-- Map utility functions
M.computeViewport = M.map_funcs.computeViewport
M.isInViewport = M.map_funcs.isInViewport
M.isSegmentPotentiallyVisible = M.map_funcs.isSegmentPotentiallyVisible
M.isPointVisible = M.map_funcs.isPointVisible
M.findEdgeCrossing = M.map_funcs.findEdgeCrossing
M.buildViewState = M.map_funcs.buildViewState
M.viewStateChanged = M.map_funcs.viewStateChanged
M.viewStateChangedDetailed = M.map_funcs.viewStateChangedDetailed
M.calculateGridSpacing = M.map_funcs.calculateGridSpacing
M.formatCoordAsWaypoint = M.map_funcs.formatCoordAsWaypoint
M.formatLatitude = M.map_funcs.formatLatitude
M.formatLongitude = M.map_funcs.formatLongitude

-- Math utilities
M.angleTo360 = M.map_funcs.angleTo360
M.remainder = M.map_funcs.remainder
M.calcBearing360 = M.map_funcs.calcBearing360
M.getMagVarEast = M.map_funcs.getMagVarEast
M.magToTrue = M.map_funcs.magToTrue
M.trueToMag = M.map_funcs.trueToMag
M.lightenColor = M.map_funcs.lightenColor

-- Coordinate validation
M.isValidCoord = M.map_funcs.isValidCoord
M.isValidPoint = M.map_funcs.isValidPoint

-- Distance calculations
M.pointDistance = M.map_funcs.pointDistance
M.pointToSegmentDistance = M.map_funcs.pointToSegmentDistance
M.subdividePoints = M.map_funcs.subdividePoints

-- NVU route calculations
M.calcNVUConvergenceE = M.map_funcs.calcNVUConvergenceE
M.computeNVULegEndpoint = M.map_funcs.computeNVULegEndpoint
M.computeNVULegEndpoint_XNVU = M.map_funcs.computeNVULegEndpoint_XNVU
M.buildNVURouteKey = M.map_funcs.buildNVURouteKey
M.resolveNVURouteStart = M.map_funcs.resolveNVURouteStart

-- Map symbol drawing
M.drawVORSymbol = M.map_symbols.drawVORSymbol
M.drawNDBSymbol = M.map_symbols.drawNDBSymbol
M.drawFIXSymbol = M.map_symbols.drawFIXSymbol
M.drawRSBNSymbol = M.map_symbols.drawRSBNSymbol
M.drawVLFSymbol = M.map_symbols.drawVLFSymbol
M.drawAirportSymbol = M.map_symbols.drawAirportSymbol

-- Navaid database functions (for FPLN Editor Map only)
M.buildNavaidCache = M.navaid_database.buildGlobalCache
M.isCacheLoaded = M.navaid_database.isCacheLoaded
M.queryBoundingBox = M.navaid_database.queryBoundingBox
M.queryRadius = M.navaid_database.queryRadius
M.queryRSBN = M.navaid_database.queryRSBN
M.getAllRSBN = M.navaid_database.getAllRSBN
M.getCacheStats = M.navaid_database.getCacheStats
M.getNativeNavaidIndexRecords = M.navaid_database.getNativeIndexRecords
M.getAirportById = M.navaid_database.getAirportById
M.clearNavaidCache = M.navaid_database.clearCache
M.rebuildNavaidCache = M.navaid_database.rebuildCache
-- Async (non-blocking) navaid cache build: pump per-frame, query progress
M.pumpNavaidCacheBuild = M.navaid_database.pumpBuild
M.isNavaidCacheBuilding = M.navaid_database.isBuilding

-- Airway database functions (for FPLN Editor Map only)
M.loadAirwayDatabase = M.airway_database.loadDatabase
M.isAirwayCacheLoaded = M.airway_database.isLoaded
M.isAirwayCacheLoading = M.airway_database.isLoading
M.queryAirwayViewport = M.airway_database.queryViewport
M.getAirwayStats = M.airway_database.getStats
M.clearAirwayCache = M.airway_database.clearCache
M.rebuildAirwayCache = M.airway_database.rebuildCache
-- Async (non-blocking) airway cache build: pump per-frame, query progress
M.pumpAirwayCacheBuild = M.airway_database.pumpBuild
M.isAirwayCacheBuilding = M.airway_database.isBuilding

-- Airway type constants
M.NAV_AIRWAY_HIGH = M.airway_database.NAV_AIRWAY_HIGH
M.NAV_AIRWAY_LOW = M.airway_database.NAV_AIRWAY_LOW

-- CIFP/procedure database functions
M.loadCIFPAirport = M.cifp_database.loadAirport
M.loadCIFPAirportFromPath = M.cifp_database.loadAirportFromPath
M.listCIFPProcedures = M.cifp_database.listProcedures
M.resolveCIFPSelection = M.cifp_database.resolveSelection
M.matchCIFPBareToken = M.cifp_database.matchBareToken
M.clearCIFPCache = M.cifp_database.clearCache
M.buildProcedureRoute = M.procedure_legs.buildSelectedProceduresRoute
M.buildProcedureSelection = M.procedure_legs.buildSelection
M.buildArcRenderPoints = M.procedure_legs.buildArcRenderPoints

-- Constants
M.EARTH_RADIUS_KM = M.projections.EARTH_RADIUS_KM
M.DEG_PER_KM = M.map_funcs.DEG_PER_KM

return M
