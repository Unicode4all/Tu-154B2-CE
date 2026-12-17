#pragma once

#include "t154_gis_native/types.h"

#include <memory>
#include <vector>

#include <geos_c.h>
#include <ogrsf_frmts.h>

namespace t154_gis_native
{
struct GeosContext
{
    GEOSContextHandle_t handle = nullptr;
    GEOSWKBReader* reader = nullptr;
    GEOSWKBWriter* writer = nullptr;

    GeosContext();
    ~GeosContext();

    GeosContext(const GeosContext&) = delete;
    GeosContext& operator=(const GeosContext&) = delete;
};

std::unique_ptr<OGRGeometry, void (*)(OGRGeometry*)> clone_valid_geometry(OGRGeometry* input, double simplify_epsilon);
std::vector<unsigned char> export_wkb(const OGRGeometry* geometry);
std::unique_ptr<OGRGeometry, void (*)(OGRGeometry*)> import_wkb_geometry(const std::vector<unsigned char>& wkb);
bool is_polygonal_type(OGRwkbGeometryType type);
std::vector<std::vector<Coord>> extract_boundary_outlines_geos(const OGRGeometry* geometry);
bool triangulate_polygon_geos(const OGRPolygon* polygon,
                              std::vector<Coord>& vertices,
                              std::vector<std::vector<int>>& triangles);
bool triangulate_rings_geos(const std::vector<std::vector<Coord>>& rings,
                            std::vector<Coord>& vertices,
                            std::vector<std::vector<int>>& triangles);
void append_coverage_boundaries_geos(LodLevel& lod);
bool ensure_polygon_triangulation(Segment& segment);
}
