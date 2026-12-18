#include "t154_gis_native/geometry_utils.h"

#include "t154_gis_native/constants.h"

#include <algorithm>
#include <cmath>

namespace t154_gis_native
{
bool same_coord(const Coord& a, const Coord& b)
{
    return std::abs(a.lon - b.lon) <= kGeoEpsilon && std::abs(a.lat - b.lat) <= kGeoEpsilon;
}

BBox compute_bbox(const std::vector<Coord>& coords)
{
    BBox bbox;
    for (const auto& coord : coords)
    {
        bbox.min_lat = std::min(bbox.min_lat, coord.lat);
        bbox.max_lat = std::max(bbox.max_lat, coord.lat);
        bbox.min_lon = std::min(bbox.min_lon, coord.lon);
        bbox.max_lon = std::max(bbox.max_lon, coord.lon);
    }
    return bbox;
}

void expand_bbox(BBox& bbox, const Coord& coord)
{
    bbox.min_lat = std::min(bbox.min_lat, coord.lat);
    bbox.max_lat = std::max(bbox.max_lat, coord.lat);
    bbox.min_lon = std::min(bbox.min_lon, coord.lon);
    bbox.max_lon = std::max(bbox.max_lon, coord.lon);
}

BBox compute_bbox(const std::vector<std::vector<Coord>>& rings)
{
    BBox bbox;
    for (const auto& ring : rings)
    {
        for (const auto& coord : ring) expand_bbox(bbox, coord);
    }
    return bbox;
}

std::vector<Coord> sanitize_ring(const std::vector<Coord>& input)
{
    std::vector<Coord> out;
    out.reserve(input.size());
    for (const auto& coord : input)
    {
        if (!std::isfinite(coord.lon) || !std::isfinite(coord.lat)) continue;
        if (out.empty() || !same_coord(out.back(), coord)) out.push_back(coord);
    }
    if (out.size() >= 2 && same_coord(out.front(), out.back())) out.pop_back();
    return out;
}

double ring_signed_area(const std::vector<Coord>& ring)
{
    if (ring.size() < 3) return 0.0;
    double area = 0.0;
    for (std::size_t i = 0; i < ring.size(); ++i)
    {
        const auto& a = ring[i];
        const auto& b = ring[(i + 1) % ring.size()];
        area += a.lon * b.lat - b.lon * a.lat;
    }
    return area * 0.5;
}

}
