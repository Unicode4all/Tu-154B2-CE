#include "t154_gis_native/projection.h"

#include "t154_gis_native/constants.h"

#include <algorithm>
#include <cmath>

namespace t154_gis_native
{
double deg_to_rad(double deg) { return deg * kPi / 180.0; }
double rad_to_deg(double rad) { return rad * 180.0 / kPi; }

double normalize_lon(double lon)
{
    while (lon > 180.0) lon -= 360.0;
    while (lon < -180.0) lon += 360.0;
    return lon;
}


bool project_point(const t154_gis_view_state& view, double lat, double lon, double& px, double& py)
{
    const int projection = view.projection_type;
    const double ref_lat = view.center_lat;
    const double ref_lon = view.center_lon;

    if (projection == ProjectionMercator)
    {
        constexpr double max_lat = 85.05;
        const double clamped_lat = std::max(-max_lat, std::min(max_lat, lat));
        double lon_diff = lon - ref_lon;
        if (lon_diff > 180.0) lon_diff -= 360.0;
        if (lon_diff < -180.0) lon_diff += 360.0;
        if (std::abs(lon_diff) > 180.0) return false;
        const double lat_r = deg_to_rad(clamped_lat);
        const double lat0 = deg_to_rad(std::max(-max_lat, std::min(max_lat, ref_lat)));
        const double x = deg_to_rad(lon_diff);
        const double y = std::log(std::tan(kPi / 4.0 + lat_r / 2.0)) -
                         std::log(std::tan(kPi / 4.0 + lat0 / 2.0));
        px = view.map_center_x + x * kEarthRadiusKm * view.scale;
        py = view.map_center_y + y * kEarthRadiusKm * view.scale;
        return std::isfinite(px) && std::isfinite(py);
    }

    const double lat0 = deg_to_rad(ref_lat);
    const double lon0 = deg_to_rad(ref_lon);
    const double lat_r = deg_to_rad(lat);
    const double lon_r = deg_to_rad(lon);
    const double dlon = lon_r - lon0;
    const double cos_c = std::sin(lat0) * std::sin(lat_r) + std::cos(lat0) * std::cos(lat_r) * std::cos(dlon);

    double x = 0.0;
    double y = 0.0;
    if (projection == ProjectionPerspective)
    {
        const double altitude = view.perspective_altitude_km > 0.0 ? view.perspective_altitude_km : 35786.0;
        const double p = 1.0 + altitude / kEarthRadiusKm;
        if (cos_c < 1.0 / p) return false;
        const double k = (p - 1.0) / (p - cos_c);
        x = k * std::cos(lat_r) * std::sin(dlon);
        y = k * (std::cos(lat0) * std::sin(lat_r) - std::sin(lat0) * std::cos(lat_r) * std::cos(dlon));
    }
    else
    {
        if (cos_c <= 0.001) return false;
        x = std::cos(lat_r) * std::sin(dlon) / cos_c;
        y = (std::cos(lat0) * std::sin(lat_r) - std::sin(lat0) * std::cos(lat_r) * std::cos(dlon)) / cos_c;
    }

    // Grid north is a rotation in the tangent plane, before adding the screen origin.
    if (projection == ProjectionGrid && view.grid_rotation_deg != 0.0)
    {
        const double angle = deg_to_rad(view.grid_rotation_deg);
        const double c = std::cos(angle), s = std::sin(angle);
        const double east = x;
        x = east * c - y * s;
        y = east * s + y * c;
    }
    px = view.map_center_x + x * kEarthRadiusKm * view.scale;
    py = view.map_center_y + y * kEarthRadiusKm * view.scale;
    return std::isfinite(px) && std::isfinite(py);
}

bool bbox_visible(const BBox& bbox, double center_lat, double center_lon, double lat_range, double lon_range)
{
    const double view_min_lat = center_lat - lat_range;
    const double view_max_lat = center_lat + lat_range;
    constexpr double polar_threshold = 70.0;
    constexpr double at_pole_threshold = 89.0;
    if (center_lat >= at_pole_threshold) return bbox.max_lat >= std::max(view_min_lat - lat_range, 20.0);
    if (center_lat <= -at_pole_threshold) return bbox.min_lat <= std::min(view_max_lat + lat_range, -20.0);
    if (center_lat > polar_threshold) return bbox.max_lat >= view_min_lat;
    if (center_lat < -polar_threshold) return bbox.min_lat <= view_max_lat;
    const double view_min_lon = center_lon - lon_range;
    const double view_max_lon = center_lon + lon_range;
    return !(bbox.max_lat < view_min_lat || bbox.min_lat > view_max_lat ||
             bbox.max_lon < view_min_lon || bbox.min_lon > view_max_lon);
}

bool point_visible(double lat, double lon, double center_lat, double center_lon, double lat_range, double lon_range)
{
    constexpr double polar_threshold = 70.0;
    constexpr double at_pole_threshold = 89.0;
    if (center_lat >= at_pole_threshold) return lat >= std::max(center_lat - lat_range * 2.0, 20.0);
    if (center_lat <= -at_pole_threshold) return lat <= std::min(center_lat + lat_range * 2.0, -20.0);
    if (center_lat > polar_threshold) return lat >= center_lat - lat_range;
    if (center_lat < -polar_threshold) return lat <= center_lat + lat_range;
    return lat >= center_lat - lat_range && lat <= center_lat + lat_range &&
           lon >= center_lon - lon_range && lon <= center_lon + lon_range;
}

}
