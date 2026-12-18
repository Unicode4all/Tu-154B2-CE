#pragma once

#include "t154_gis_native/api.h"
#include "t154_gis_native/types.h"

namespace t154_gis_native
{
enum ProjectionType : int
{
    ProjectionGnomonic = 0,
    ProjectionMercator = 1,
    ProjectionGrid = 2,
    ProjectionPerspective = 3,
};

double normalize_lon(double lon);
bool project_point(const t154_gis_view_state& view, double lat, double lon, double& px, double& py);
bool bbox_visible(const BBox& bbox, double center_lat, double center_lon, double lat_range, double lon_range);
bool point_visible(double lat, double lon, double center_lat, double center_lon, double lat_range, double lon_range);
}
