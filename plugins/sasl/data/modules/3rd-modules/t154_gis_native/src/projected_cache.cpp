#include "t154_gis_native/projected_cache.h"

#include "t154_gis_native/constants.h"
#include "t154_gis_native/geos_utils.h"
#include "t154_gis_native/projection.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace t154_gis_native
{
namespace
{
// Mercator seam handling. project_point wraps every vertex to center_lon +/- 180 on its
// own, so an edge or triangle spanning the meridian opposite the map center gets one end
// thrown to the far side of the map (horizontal bands across the whole view). Source
// geometry is in [-180, 180] and its edges are straight in lon/lat, so x is projected
// unwrapped instead (lon - center_lon in [-360, 360]; exact, Mercator x is linear in lon)
// and edges/triangles are cut at the world edges x = cx +/- W/2, each piece shifted by W.
struct MercatorSeam
{
    bool active = false;
    double cx = 0.0;
    double px_per_deg = 0.0;
    double half_width = 0.0;
};

MercatorSeam make_mercator_seam(const t154_gis_view_state& view)
{
    MercatorSeam seam;
    if (view.projection_type != ProjectionMercator) return seam;
    seam.px_per_deg = kPi / 180.0 * kEarthRadiusKm * view.scale;
    if (!std::isfinite(seam.px_per_deg) || seam.px_per_deg <= 0.0) return seam;
    seam.active = true;
    seam.cx = view.map_center_x;
    seam.half_width = 180.0 * seam.px_per_deg;
    return seam;
}

// Source longitude in [-180, 180]. Round-off past the antimeridian is clamped, not wrapped:
// Natural Earth has vertices at 180.00000000000006 (Wrangel Island), and wrapping those to
// -179.99999 moves them to the opposite side of their polygon.
double source_lon(double lon)
{
    constexpr double kOvershoot = 1e-6;
    if (std::abs(lon) <= 180.0 + kOvershoot) return std::max(-180.0, std::min(180.0, lon));
    return normalize_lon(lon);
}

// project_point with Mercator x left unwrapped relative to the map center.
bool project_unwrapped(const t154_gis_view_state& view, const MercatorSeam& seam,
                       double lat, double lon, double& px, double& py)
{
    if (!project_point(view, lat, lon, px, py)) return false;
    if (seam.active)
        px = seam.cx + (source_lon(lon) - normalize_lon(view.center_lon)) * seam.px_per_deg;
    return true;
}

// Index of the world copy x falls in (0 = the visible world).
int world_index(const MercatorSeam& seam, double x)
{
    return static_cast<int>(std::floor((x - seam.cx + seam.half_width) / (2.0 * seam.half_width)));
}

void finish_span(std::vector<t154_gis_span>& spans, std::vector<double>& target, int& offset)
{
    const int count = static_cast<int>(target.size()) - offset;
    if (count >= 4)
        spans.push_back({ offset, count });
    else
        target.resize(static_cast<std::size_t>(offset));
    offset = static_cast<int>(target.size());
}

void append_polyline(std::vector<t154_gis_span>& spans, std::vector<double>& target,
                     const std::vector<Coord>& coords, const t154_gis_view_state& view, bool close)
{
    const MercatorSeam seam = make_mercator_seam(view);
    int offset = static_cast<int>(target.size());
    int vertex_count = 0;
    double prev_x = 0.0;
    double prev_y = 0.0;
    double first_x = 0.0;
    double first_y = 0.0;

    auto add_vertex = [&](double x, double y) {
        if (vertex_count > 0 && seam.active)
        {
            // End the span at every world edge between the previous vertex and this one
            // and continue from the opposite edge.
            int k_prev = world_index(seam, prev_x);
            const int k_cur = world_index(seam, x);
            while (k_prev != k_cur)
            {
                const int dir = k_cur > k_prev ? 1 : -1;
                const double edge_x = seam.cx + (2 * k_prev + dir) * seam.half_width;
                const double t = (edge_x - prev_x) / (x - prev_x);
                const double edge_y = prev_y + t * (y - prev_y);
                const double shift = -2.0 * k_prev * seam.half_width;
                target.push_back(edge_x + shift);
                target.push_back(edge_y);
                finish_span(spans, target, offset);
                target.push_back(edge_x + shift - dir * 2.0 * seam.half_width);
                target.push_back(edge_y);
                k_prev += dir;
            }
        }
        const double shift = seam.active ? -2.0 * world_index(seam, x) * seam.half_width : 0.0;
        target.push_back(x + shift);
        target.push_back(y);
        prev_x = x;
        prev_y = y;
        ++vertex_count;
    };

    for (const auto& coord : coords)
    {
        double px = 0.0;
        double py = 0.0;
        if (!project_unwrapped(view, seam, coord.lat, coord.lon, px, py)) continue;
        if (vertex_count == 0)
        {
            first_x = px;
            first_y = py;
        }
        add_vertex(px, py);
    }
    if (close && vertex_count >= 2)
        add_vertex(first_x, first_y);
    finish_span(spans, target, offset);
}

// Sutherland-Hodgman clip of a convex polygon to x >= edge (keep_greater) or x <= edge.
void clip_polygon_x(std::vector<std::pair<double, double>>& poly, double edge, bool keep_greater)
{
    std::vector<std::pair<double, double>> out;
    out.reserve(poly.size() + 2);
    auto inside = [&](const std::pair<double, double>& p) {
        return keep_greater ? p.first >= edge : p.first <= edge;
    };
    for (std::size_t i = 0; i < poly.size(); ++i)
    {
        const auto& a = poly[i];
        const auto& b = poly[(i + 1) % poly.size()];
        const bool a_in = inside(a);
        const bool b_in = inside(b);
        if (a_in) out.push_back(a);
        if (a_in != b_in)
        {
            const double t = (edge - a.first) / (b.first - a.first);
            out.push_back({ edge, a.second + t * (b.second - a.second) });
        }
    }
    poly.swap(out);
}

void append_triangle(std::vector<double>& target, const MercatorSeam& seam,
                     const std::pair<double, double>& a, const std::pair<double, double>& b,
                     const std::pair<double, double>& c)
{
    if (!seam.active)
    {
        target.insert(target.end(), { a.first, a.second, b.first, b.second, c.first, c.second });
        return;
    }
    const int k_min = world_index(seam, std::min({ a.first, b.first, c.first }));
    const int k_max = world_index(seam, std::max({ a.first, b.first, c.first }));
    if (k_min == k_max)
    {
        const double shift = -2.0 * k_min * seam.half_width;
        target.insert(target.end(), {
            a.first + shift, a.second, b.first + shift, b.second, c.first + shift, c.second,
        });
        return;
    }
    // Straddles a world edge: draw each world copy's part, clipped to the visible world.
    for (int k = k_min; k <= k_max; ++k)
    {
        const double shift = -2.0 * k * seam.half_width;
        std::vector<std::pair<double, double>> poly = {
            { a.first + shift, a.second }, { b.first + shift, b.second }, { c.first + shift, c.second },
        };
        clip_polygon_x(poly, seam.cx - seam.half_width, true);
        if (poly.size() >= 3) clip_polygon_x(poly, seam.cx + seam.half_width, false);
        for (std::size_t i = 1; i + 1 < poly.size(); ++i)
        {
            target.insert(target.end(), {
                poly[0].first, poly[0].second,
                poly[i].first, poly[i].second,
                poly[i + 1].first, poly[i + 1].second,
            });
        }
    }
}
}

std::unique_ptr<ProjectedCache> build_projected_cache(Layer& layer, int lod_index,
                                                       const t154_gis_view_state& view,
                                                       std::uint64_t generation)
{
    std::lock_guard<std::mutex> lock(layer.projection_mutex);
    if (lod_index < 1 || lod_index > static_cast<int>(layer.lods.size())) lod_index = 1;
    LodLevel& lod = layer.lods[static_cast<std::size_t>(lod_index - 1)];
    auto cache = std::make_unique<ProjectedCache>();
    cache->generation = generation;
    const MercatorSeam seam = make_mercator_seam(view);

    for (auto& segment : lod.segments)
    {
        if (!bbox_visible(segment.bbox, view.view_center_lat, view.view_center_lon, view.lat_range, view.lon_range))
            continue;
        if (!segment.is_polygon)
        {
            append_polyline(cache->segments, cache->segment_coords, segment.coords, view, false);
            continue;
        }

        ensure_polygon_triangulation(segment);
        const std::vector<Coord>& mesh_coords = segment.fill_coords.empty() ? segment.coords : segment.fill_coords;
        std::vector<std::pair<double, double>> projected_mesh;
        std::vector<char> mesh_valid;
        projected_mesh.reserve(mesh_coords.size());
        mesh_valid.reserve(mesh_coords.size());
        for (const auto& coord : mesh_coords)
        {
            double px = 0.0;
            double py = 0.0;
            const bool ok = project_unwrapped(view, seam, coord.lat, coord.lon, px, py);
            projected_mesh.push_back({ px, py });
            mesh_valid.push_back(ok ? 1 : 0);
        }
        for (const auto& tri : segment.triangles)
        {
            if (tri.size() < 3) continue;
            const int a = tri[0] - 1;
            const int b = tri[1] - 1;
            const int c = tri[2] - 1;
            if (a < 0 || b < 0 || c < 0 ||
                a >= static_cast<int>(mesh_valid.size()) || b >= static_cast<int>(mesh_valid.size()) ||
                c >= static_cast<int>(mesh_valid.size()) || !mesh_valid[a] || !mesh_valid[b] || !mesh_valid[c])
                continue;
            append_triangle(cache->triangles, seam, projected_mesh[a], projected_mesh[b], projected_mesh[c]);
        }
        const auto& outlines = segment.outlines.empty()
            ? std::vector<std::vector<Coord>> { segment.coords }
            : segment.outlines;
        for (const auto& outline : outlines)
            append_polyline(cache->outlines, cache->outline_coords, outline, view, true);
    }

    for (const auto& point : lod.points)
    {
        if (!point_visible(point.lat, point.lon, view.view_center_lat, view.view_center_lon, view.lat_range, view.lon_range))
            continue;
        double px = 0.0;
        double py = 0.0;
        if (!project_point(view, point.lat, point.lon, px, py)) continue;
        cache->points.push_back({ px, py });
        cache->point_properties.push_back(point.properties);
    }
    return cache;
}
}
