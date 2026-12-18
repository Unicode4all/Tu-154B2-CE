#pragma once

#include "t154_gis_native/types.h"

#include <vector>

namespace t154_gis_native
{
bool same_coord(const Coord& a, const Coord& b);
BBox compute_bbox(const std::vector<Coord>& coords);
BBox compute_bbox(const std::vector<std::vector<Coord>>& rings);
std::vector<Coord> sanitize_ring(const std::vector<Coord>& input);
double ring_signed_area(const std::vector<Coord>& ring);
}
