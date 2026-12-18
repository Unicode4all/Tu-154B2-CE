#include "t154_gis_native/geos_utils.h"

#include "t154_gis_native/constants.h"
#include "t154_gis_native/geometry_utils.h"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <utility>

namespace t154_gis_native
{
GeosContext::GeosContext()
{
    handle = GEOS_init_r();
    if (handle)
    {
        reader = GEOSWKBReader_create_r(handle);
        writer = GEOSWKBWriter_create_r(handle);
        if (writer)
        {
            GEOSWKBWriter_setByteOrder_r(handle, writer, GEOS_WKB_NDR);
            GEOSWKBWriter_setOutputDimension_r(handle, writer, 2);
        }
    }
}

GeosContext::~GeosContext()
{
    if (writer) GEOSWKBWriter_destroy_r(handle, writer);
    if (reader) GEOSWKBReader_destroy_r(handle, reader);
    if (handle) GEOS_finish_r(handle);
}

std::unique_ptr<OGRGeometry, void (*)(OGRGeometry*)> clone_valid_geometry(OGRGeometry* input, double simplify_epsilon)
{
    using OgrPtr = std::unique_ptr<OGRGeometry, void (*)(OGRGeometry*)>;
    if (!input) return OgrPtr(nullptr, OGRGeometryFactory::destroyGeometry);
    OGRGeometry* working = input->clone();
    if (simplify_epsilon > 0.0 && working)
    {
        OGRGeometry* simplified = working->SimplifyPreserveTopology(simplify_epsilon);
        OGRGeometryFactory::destroyGeometry(working);
        working = simplified;
    }
    if (!working) return OgrPtr(nullptr, OGRGeometryFactory::destroyGeometry);

    GeosContext geos;
    if (!geos.handle || !geos.reader || !geos.writer) return OgrPtr(working, OGRGeometryFactory::destroyGeometry);

    std::vector<unsigned char> wkb(static_cast<std::size_t>(working->WkbSize()));
    if (working->exportToWkb(wkbNDR, wkb.data()) != OGRERR_NONE) return OgrPtr(working, OGRGeometryFactory::destroyGeometry);

    GEOSGeometry* geos_geom = GEOSWKBReader_read_r(geos.handle, geos.reader, wkb.data(), wkb.size());
    if (!geos_geom) return OgrPtr(working, OGRGeometryFactory::destroyGeometry);

    GEOSGeometry* valid_geom = geos_geom;
    if (GEOSisValid_r(geos.handle, geos_geom) == 0)
    {
        valid_geom = GEOSMakeValid_r(geos.handle, geos_geom);
        GEOSGeom_destroy_r(geos.handle, geos_geom);
    }

    if (!valid_geom) return OgrPtr(working, OGRGeometryFactory::destroyGeometry);

    std::size_t valid_wkb_size = 0;
    unsigned char* valid_wkb = GEOSWKBWriter_write_r(geos.handle, geos.writer, valid_geom, &valid_wkb_size);
    GEOSGeom_destroy_r(geos.handle, valid_geom);
    if (!valid_wkb || valid_wkb_size == 0) return OgrPtr(working, OGRGeometryFactory::destroyGeometry);

    OGRGeometry* ogr_valid = nullptr;
    const OGRErr err = OGRGeometryFactory::createFromWkb(valid_wkb, nullptr, &ogr_valid, static_cast<int>(valid_wkb_size));
    GEOSFree_r(geos.handle, valid_wkb);
    if (err != OGRERR_NONE || !ogr_valid) return OgrPtr(working, OGRGeometryFactory::destroyGeometry);

    OGRGeometryFactory::destroyGeometry(working);
    return OgrPtr(ogr_valid, OGRGeometryFactory::destroyGeometry);
}

std::vector<unsigned char> export_wkb(const OGRGeometry* geometry)
{
    std::vector<unsigned char> wkb;
    if (!geometry) return wkb;
    wkb.resize(static_cast<std::size_t>(const_cast<OGRGeometry*>(geometry)->WkbSize()));
    if (wkb.empty()) return wkb;
    if (const_cast<OGRGeometry*>(geometry)->exportToWkb(wkbNDR, wkb.data()) != OGRERR_NONE) wkb.clear();
    return wkb;
}

std::unique_ptr<OGRGeometry, void (*)(OGRGeometry*)> import_wkb_geometry(const std::vector<unsigned char>& wkb)
{
    using OgrPtr = std::unique_ptr<OGRGeometry, void (*)(OGRGeometry*)>;
    if (wkb.empty()) return OgrPtr(nullptr, OGRGeometryFactory::destroyGeometry);

    OGRGeometry* geometry = nullptr;
    const OGRErr err = OGRGeometryFactory::createFromWkb(
        wkb.data(),
        nullptr,
        &geometry,
        static_cast<int>(wkb.size()));
    if (err != OGRERR_NONE || !geometry) return OgrPtr(nullptr, OGRGeometryFactory::destroyGeometry);
    return OgrPtr(geometry, OGRGeometryFactory::destroyGeometry);
}

bool is_polygonal_type(OGRwkbGeometryType type)
{
    const auto flat = wkbFlatten(type);
    return flat == wkbPolygon || flat == wkbMultiPolygon;
}

GEOSGeometry* ogr_to_geos(GeosContext& geos, const OGRGeometry* geometry)
{
    if (!geos.handle || !geos.reader || !geometry) return nullptr;
    std::vector<unsigned char> wkb = export_wkb(geometry);
    if (wkb.empty()) return nullptr;
    GEOSGeometry* out = GEOSWKBReader_read_r(geos.handle, geos.reader, wkb.data(), wkb.size());
    if (out) GEOSNormalize_r(geos.handle, out);
    return out;
}

GEOSGeometry* wkb_to_geos(GeosContext& geos, const std::vector<unsigned char>& wkb)
{
    if (!geos.handle || !geos.reader || wkb.empty()) return nullptr;
    GEOSGeometry* out = GEOSWKBReader_read_r(geos.handle, geos.reader, wkb.data(), wkb.size());
    if (out) GEOSNormalize_r(geos.handle, out);
    return out;
}

std::vector<Coord> geos_line_to_coords(GEOSContextHandle_t ctx, const GEOSGeometry* line)
{
    std::vector<Coord> coords;
    if (!ctx || !line) return coords;
    const GEOSCoordSequence* seq = GEOSGeom_getCoordSeq_r(ctx, line);
    if (!seq) return coords;

    unsigned int count = 0;
    if (!GEOSCoordSeq_getSize_r(ctx, seq, &count)) return coords;
    coords.reserve(count);
    for (unsigned int i = 0; i < count; ++i)
    {
        double x = 0.0;
        double y = 0.0;
        if (!GEOSCoordSeq_getXY_r(ctx, seq, i, &x, &y)) continue;
        if (std::isfinite(x) && std::isfinite(y)) coords.push_back({ x, y });
    }
    return sanitize_ring(coords);
}

GEOSGeometry* create_geos_ring(GEOSContextHandle_t ctx, const std::vector<Coord>& input)
{
    if (!ctx) return nullptr;
    std::vector<Coord> coords = sanitize_ring(input);
    if (coords.size() < 3) return nullptr;
    coords.push_back(coords.front());

    GEOSCoordSequence* seq = GEOSCoordSeq_create_r(ctx, static_cast<unsigned int>(coords.size()), 2);
    if (!seq) return nullptr;
    for (unsigned int i = 0; i < coords.size(); ++i)
    {
        if (!GEOSCoordSeq_setXY_r(ctx, seq, i, coords[i].lon, coords[i].lat))
        {
            GEOSCoordSeq_destroy_r(ctx, seq);
            return nullptr;
        }
    }

    GEOSGeometry* ring = GEOSGeom_createLinearRing_r(ctx, seq);
    if (!ring) GEOSCoordSeq_destroy_r(ctx, seq);
    return ring;
}

GEOSGeometry* create_geos_polygon_from_rings(GeosContext& geos, const std::vector<std::vector<Coord>>& rings)
{
    if (!geos.handle || rings.empty()) return nullptr;

    std::size_t outer_index = 0;
    double outer_area = 0.0;
    for (std::size_t i = 0; i < rings.size(); ++i)
    {
        const double area = std::abs(ring_signed_area(sanitize_ring(rings[i])));
        if (area > outer_area)
        {
            outer_area = area;
            outer_index = i;
        }
    }
    if (outer_area <= kGeoEpsilon) return nullptr;

    GEOSGeometry* shell = create_geos_ring(geos.handle, rings[outer_index]);
    if (!shell) return nullptr;

    std::vector<GEOSGeometry*> holes;
    for (std::size_t i = 0; i < rings.size(); ++i)
    {
        if (i == outer_index) continue;
        GEOSGeometry* hole = create_geos_ring(geos.handle, rings[i]);
        if (hole) holes.push_back(hole);
    }

    GEOSGeometry* polygon = GEOSGeom_createPolygon_r(
        geos.handle,
        shell,
        holes.empty() ? nullptr : holes.data(),
        static_cast<unsigned int>(holes.size()));
    if (!polygon)
    {
        GEOSGeom_destroy_r(geos.handle, shell);
        for (GEOSGeometry* hole : holes) GEOSGeom_destroy_r(geos.handle, hole);
        return nullptr;
    }

    GEOSGeometry* valid_polygon = polygon;
    if (GEOSisValid_r(geos.handle, polygon) == 0)
    {
        valid_polygon = GEOSMakeValid_r(geos.handle, polygon);
        GEOSGeom_destroy_r(geos.handle, polygon);
    }
    if (valid_polygon) GEOSNormalize_r(geos.handle, valid_polygon);
    return valid_polygon;
}

void collect_geos_lines(GEOSContextHandle_t ctx, const GEOSGeometry* geom, std::vector<std::vector<Coord>>& lines)
{
    if (!ctx || !geom) return;
    const int type = GEOSGeomTypeId_r(ctx, geom);
    if (type == GEOS_LINESTRING || type == GEOS_LINEARRING)
    {
        auto coords = geos_line_to_coords(ctx, geom);
        if (coords.size() >= 2) lines.push_back(std::move(coords));
        return;
    }

    const int count = GEOSGetNumGeometries_r(ctx, geom);
    for (int i = 0; i < count; ++i)
    {
        collect_geos_lines(ctx, GEOSGetGeometryN_r(ctx, geom, i), lines);
    }
}

std::vector<std::vector<Coord>> extract_boundary_outlines_geos(const OGRGeometry* geometry)
{
    std::vector<std::vector<Coord>> outlines;
    GeosContext geos;
    GEOSGeometry* geos_geom = ogr_to_geos(geos, geometry);
    if (!geos_geom) return outlines;

    GEOSGeometry* boundary = GEOSBoundary_r(geos.handle, geos_geom);
    GEOSGeom_destroy_r(geos.handle, geos_geom);
    if (!boundary) return outlines;

    collect_geos_lines(geos.handle, boundary, outlines);
    GEOSGeom_destroy_r(geos.handle, boundary);
    return outlines;
}


bool append_geos_triangle(GEOSContextHandle_t ctx, const GEOSGeometry* triangle,
                          std::vector<Coord>& vertices, std::vector<std::vector<int>>& triangles)
{
    if (!ctx || !triangle) return false;

    const GEOSGeometry* ring = GEOSGetExteriorRing_r(ctx, triangle);
    if (!ring) return false;

    const GEOSCoordSequence* seq = GEOSGeom_getCoordSeq_r(ctx, ring);
    if (!seq) return false;

    unsigned int count = 0;
    if (!GEOSCoordSeq_getSize_r(ctx, seq, &count) || count < 4) return false;

    std::vector<Coord> tri_coords;
    tri_coords.reserve(3);
    for (unsigned int i = 0; i < count && tri_coords.size() < 3; ++i)
    {
        double x = 0.0;
        double y = 0.0;
        if (!GEOSCoordSeq_getXY_r(ctx, seq, i, &x, &y)) return false;

        Coord coord { x, y };
        if (!std::isfinite(coord.lon) || !std::isfinite(coord.lat)) return false;
        if (!tri_coords.empty() && same_coord(tri_coords.back(), coord)) continue;
        if (!tri_coords.empty() && same_coord(tri_coords.front(), coord)) break;
        tri_coords.push_back(coord);
    }

    if (tri_coords.size() != 3) return false;
    if (std::abs(ring_signed_area(tri_coords)) <= kGeoEpsilon) return false;

    std::vector<int> indices;
    indices.reserve(3);
    for (const Coord& coord : tri_coords)
    {
        vertices.push_back(coord);
        indices.push_back(static_cast<int>(vertices.size())); // Lua-facing convention: 1-based indices.
    }

    if (ring_signed_area(tri_coords) < 0.0) std::swap(indices[1], indices[2]);
    triangles.push_back(std::move(indices));
    return true;
}

void collect_geos_triangles(GEOSContextHandle_t ctx, const GEOSGeometry* geom,
                            std::vector<Coord>& vertices, std::vector<std::vector<int>>& triangles)
{
    if (!ctx || !geom) return;

    const int type = GEOSGeomTypeId_r(ctx, geom);
    if (type == GEOS_POLYGON)
    {
        append_geos_triangle(ctx, geom, vertices, triangles);
        return;
    }

    const int count = GEOSGetNumGeometries_r(ctx, geom);
    for (int i = 0; i < count; ++i)
    {
        const GEOSGeometry* child = GEOSGetGeometryN_r(ctx, geom, i);
        collect_geos_triangles(ctx, child, vertices, triangles);
    }
}

bool triangulate_polygon_geos(const OGRPolygon* polygon,
                              std::vector<Coord>& vertices,
                              std::vector<std::vector<int>>& triangles)
{
    vertices.clear();
    triangles.clear();
    if (!polygon) return false;

    GeosContext geos;
    if (!geos.handle || !geos.reader) return false;

    GEOSGeometry* geos_geom = ogr_to_geos(geos, polygon);
    if (!geos_geom) return false;

    GEOSGeometry* triangulated = GEOSConstrainedDelaunayTriangulation_r(geos.handle, geos_geom);
    GEOSGeom_destroy_r(geos.handle, geos_geom);
    if (!triangulated) return false;

    collect_geos_triangles(geos.handle, triangulated, vertices, triangles);
    GEOSGeom_destroy_r(geos.handle, triangulated);

    return !vertices.empty() && !triangles.empty();
}

bool triangulate_rings_geos(const std::vector<std::vector<Coord>>& rings,
                            std::vector<Coord>& vertices,
                            std::vector<std::vector<int>>& triangles)
{
    vertices.clear();
    triangles.clear();
    if (rings.empty()) return false;

    GeosContext geos;
    if (!geos.handle) return false;

    GEOSGeometry* polygon = create_geos_polygon_from_rings(geos, rings);
    if (!polygon) return false;

    GEOSGeometry* triangulated = GEOSConstrainedDelaunayTriangulation_r(geos.handle, polygon);
    GEOSGeom_destroy_r(geos.handle, polygon);
    if (!triangulated) return false;

    collect_geos_triangles(geos.handle, triangulated, vertices, triangles);
    GEOSGeom_destroy_r(geos.handle, triangulated);
    return !vertices.empty() && !triangles.empty();
}

bool ensure_polygon_triangulation(Segment& segment)
{
    if (!segment.is_polygon) return false;
    if (!segment.triangles.empty()) return true;
    if (segment.polygon_wkb.empty()) return false;

    auto geometry = import_wkb_geometry(segment.polygon_wkb);
    if (!geometry) return false;

    const auto type = wkbFlatten(geometry->getGeometryType());
    if (type != wkbPolygon) return false;

    std::vector<Coord> fill_coords;
    std::vector<std::vector<int>> triangles;
    if (!triangulate_polygon_geos(geometry->toPolygon(), fill_coords, triangles)) return false;

    segment.fill_coords = std::move(fill_coords);
    segment.triangles = std::move(triangles);
    return !segment.triangles.empty();
}

void append_coverage_boundaries_geos(LodLevel& lod)
{
    GeosContext geos;
    if (!geos.handle || !geos.reader) return;

    std::vector<GEOSGeometry*> geoms;
    for (const auto& segment : lod.segments)
    {
        if (!segment.is_polygon || segment.polygon_wkb.empty()) continue;
        GEOSGeometry* geom = wkb_to_geos(geos, segment.polygon_wkb);
        if (geom) geoms.push_back(geom);
    }
    if (geoms.empty()) return;

    GEOSGeometry* collection = GEOSGeom_createCollection_r(
        geos.handle,
        GEOS_MULTIPOLYGON,
        geoms.data(),
        static_cast<unsigned int>(geoms.size()));
    if (!collection)
    {
        for (GEOSGeometry* geom : geoms) GEOSGeom_destroy_r(geos.handle, geom);
        return;
    }

    GEOSGeometry* coverage = GEOSCoverageUnion_r(geos.handle, collection);
    if (!coverage) coverage = GEOSUnaryUnion_r(geos.handle, collection);
    GEOSGeom_destroy_r(geos.handle, collection);
    if (!coverage) return;

    GEOSGeometry* boundary = GEOSBoundary_r(geos.handle, coverage);
    GEOSGeom_destroy_r(geos.handle, coverage);
    if (!boundary) return;

    std::vector<std::vector<Coord>> lines;
    collect_geos_lines(geos.handle, boundary, lines);
    GEOSGeom_destroy_r(geos.handle, boundary);

    for (auto& line : lines)
    {
        if (line.size() < 2) continue;
        Segment boundary;
        boundary.is_boundary = true;
        boundary.coords = std::move(line);
        boundary.bbox = compute_bbox(boundary.coords);
        lod.segments.push_back(std::move(boundary));
    }
}

}
