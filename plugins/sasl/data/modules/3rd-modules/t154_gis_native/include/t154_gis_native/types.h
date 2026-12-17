#pragma once

#include "t154_gis_native/api.h"

#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace t154_gis_native
{
struct Coord
{
    double lon = 0.0;
    double lat = 0.0;
};

struct BBox
{
    double min_lat = 90.0;
    double max_lat = -90.0;
    double min_lon = 180.0;
    double max_lon = -180.0;
};

struct Properties
{
    std::map<std::string, std::string> values;
};

struct Segment
{
    // For lines: rendered line coordinates.
    // For polygons: boundary outlines extracted by GEOS. Do not force fill
    // triangles to index these rings; GEOS returns an independent triangle mesh.
    std::vector<Coord> coords;
    std::vector<std::vector<Coord>> outlines;
    std::vector<Coord> fill_coords;
    BBox bbox;
    bool is_polygon = false;
    bool is_boundary = false;
    std::vector<std::vector<int>> triangles;
    std::vector<unsigned char> polygon_wkb;
    Properties properties;
};

struct PointFeature
{
    double lon = 0.0;
    double lat = 0.0;
    Properties properties;
};

struct PolygonFeature
{
    std::vector<unsigned char> geometry_wkb;
    Properties properties;
};

struct CanonicalLayerData
{
    std::vector<Segment> line_segments;
    std::vector<PointFeature> points;
    std::vector<PolygonFeature> polygons;
};

struct LodLevel
{
    double min_range_km = 0.0;
    std::vector<Segment> segments;
    std::vector<PointFeature> points;
};

struct Layer
{
    std::mutex projection_mutex;
    std::vector<LodLevel> lods;
};

struct LoadResult
{
    std::unique_ptr<Layer> layer;
    std::string error;
};

struct ProjectedCache
{
    std::uint64_t generation = 0;
    std::vector<t154_gis_span> segments;
    std::vector<double> segment_coords;
    std::vector<t154_gis_span> outlines;
    std::vector<double> outline_coords;
    std::vector<double> triangles;
    std::vector<t154_gis_projected_point> points;
    std::vector<Properties> point_properties;
};

struct FeatureSet
{
    std::vector<t154_gis_feature> features;
    std::vector<t154_gis_span> parts; // offset/count in points into coords
    std::vector<double> coords;       // lon, lat pairs
    std::vector<Properties> properties;
};

struct ProjectedCacheResult
{
    std::unique_ptr<ProjectedCache> cache;
    std::string error;
};
}
