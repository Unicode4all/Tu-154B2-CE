#include "t154_gis_native/api.h"

#include "t154_gis_native/async_jobs.h"
#include "t154_gis_native/gdal_loader.h"
#include "t154_gis_native/geos_utils.h"
#include "t154_gis_native/geometry_utils.h"
#include "t154_gis_native/navaid_index.h"
#include "t154_gis_native/projected_cache.h"
#include "t154_gis_native/registry.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <future>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace t154_gis_native
{
namespace
{
template <typename T>
T* copy_vector(const std::vector<T>& values)
{
    if (values.empty()) return nullptr;
    T* out = static_cast<T*>(std::malloc(values.size() * sizeof(T)));
    if (!out) return nullptr;
    std::memcpy(out, values.data(), values.size() * sizeof(T));
    return out;
}
}
}

using namespace t154_gis_native;

T154_GIS_EXPORT const char* t154_gis_version()
{
    return "t154_gis_native/0.4";
}

T154_GIS_EXPORT t154_gis_triangle_mesh* t154_gis_triangulate_rings(const double* coords,
                                                                   const int* ring_offsets,
                                                                   const int* ring_counts,
                                                                   int ring_count)
{
    last_error().clear();
    if (!coords || !ring_offsets || !ring_counts || ring_count <= 0)
    {
        last_error() = "missing polygon rings";
        return nullptr;
    }

    std::vector<std::vector<Coord>> rings;
    rings.reserve(static_cast<std::size_t>(ring_count));
    for (int ring_idx = 0; ring_idx < ring_count; ++ring_idx)
    {
        const int offset = ring_offsets[ring_idx];
        const int count = ring_counts[ring_idx];
        if (offset < 0 || count < 3) continue;

        std::vector<Coord> ring;
        ring.reserve(static_cast<std::size_t>(count));
        for (int i = 0; i < count; ++i)
        {
            const int coord_idx = (offset + i) * 2;
            const double lon = coords[coord_idx];
            const double lat = coords[coord_idx + 1];
            if (std::isfinite(lon) && std::isfinite(lat)) ring.push_back({ lon, lat });
        }
        ring = sanitize_ring(ring);
        if (ring.size() >= 3) rings.push_back(std::move(ring));
    }

    std::vector<Coord> vertices;
    std::vector<std::vector<int>> triangles;
    if (!triangulate_rings_geos(rings, vertices, triangles))
    {
        last_error() = "GEOS constrained triangulation failed";
        return nullptr;
    }
    auto* mesh = static_cast<t154_gis_triangle_mesh*>(std::calloc(1, sizeof(t154_gis_triangle_mesh)));
    if (!mesh) return nullptr;
    std::vector<t154_gis_coord> native_coords;
    native_coords.reserve(vertices.size());
    for (const auto& coord : vertices) native_coords.push_back({ coord.lon, coord.lat });
    std::vector<t154_gis_triangle> native_triangles;
    native_triangles.reserve(triangles.size());
    for (const auto& triangle : triangles)
        if (triangle.size() >= 3) native_triangles.push_back({ triangle[0], triangle[1], triangle[2] });
    mesh->coord_count = static_cast<int>(native_coords.size());
    mesh->coords = copy_vector(native_coords);
    mesh->triangle_count = static_cast<int>(native_triangles.size());
    mesh->triangles = copy_vector(native_triangles);
    return mesh;
}

T154_GIS_EXPORT void t154_gis_free_triangle_mesh(t154_gis_triangle_mesh* mesh)
{
    if (!mesh) return;
    std::free(mesh->coords);
    std::free(mesh->triangles);
    std::free(mesh);
}

T154_GIS_EXPORT uint64_t t154_gis_load_layer(const char* path_utf8, const char* object_name, int shared_lines, int use_lod)
{
    last_error().clear();
    if (!path_utf8 || path_utf8[0] == '\0')
    {
        last_error() = "empty layer path";
        return 0;
    }

    auto layer = load_layer_impl(path_utf8, object_name, shared_lines != 0, use_lod != 0);
    if (!layer) return 0;

    return store_layer(std::move(layer));
}

T154_GIS_EXPORT uint64_t t154_gis_start_load_layer(const char* path_utf8, const char* object_name, int shared_lines, int use_lod)
{
    last_error().clear();
    if (!path_utf8 || path_utf8[0] == '\0')
    {
        last_error() = "empty layer path";
        return 0;
    }

    const std::string path(path_utf8);
    const std::string object = object_name ? object_name : "";
    auto future = std::async(std::launch::async, [path, object, shared_lines, use_lod]() -> LoadResult {
        BackgroundThreadScope background_thread;
        last_error().clear();
        LoadResult result;
        try
        {
            result.layer = load_layer_impl(path.c_str(), object.empty() ? nullptr : object.c_str(), shared_lines != 0, use_lod != 0);
            if (!result.layer) result.error = last_error().empty() ? "native layer load failed" : last_error();
        }
        catch (const std::exception& ex)
        {
            result.error = ex.what();
        }
        catch (...)
        {
            result.error = "native layer load failed with unknown exception";
        }
        return result;
    });

    return store_load_job(std::move(future));
}

T154_GIS_EXPORT int t154_gis_poll_load_job(uint64_t job_handle)
{
    return poll_load_job(job_handle);
}

T154_GIS_EXPORT uint64_t t154_gis_finish_load_job(uint64_t job_handle)
{
    std::unique_ptr<LoadJob> job = take_finished_load_job(job_handle);
    if (!job) return 0;

    LoadResult result;
    try
    {
        result = job->future.get();
    }
    catch (const std::exception& ex)
    {
        last_error() = ex.what();
        return 0;
    }
    catch (...)
    {
        last_error() = "native layer load job failed with unknown exception";
        return 0;
    }

    if (!result.layer)
    {
        last_error() = result.error.empty() ? "native layer load failed" : result.error;
        return 0;
    }

    last_error().clear();
    return store_layer(std::move(result.layer));
}

T154_GIS_EXPORT void t154_gis_free_load_job(uint64_t job_handle)
{
    free_finished_load_job(job_handle);
}

T154_GIS_EXPORT void t154_gis_free_layer(uint64_t handle)
{
    erase_layer(handle);
}

T154_GIS_EXPORT int t154_gis_select_lod(uint64_t handle, double range_km)
{
    Layer* layer = lookup_layer(handle);
    if (!layer)
    {
        last_error() = "invalid layer handle";
        return 0;
    }
    return select_lod(*layer, range_km);
}

T154_GIS_EXPORT int t154_gis_layer_lod_count(uint64_t handle)
{
    Layer* layer = lookup_layer(handle);
    if (!layer)
    {
        last_error() = "invalid layer handle";
        return 0;
    }
    return static_cast<int>(layer->lods.size());
}

T154_GIS_EXPORT int t154_gis_layer_lod_summary(uint64_t handle, int lod_index, t154_gis_lod_summary* out_summary)
{
    Layer* layer = lookup_layer(handle);
    if (!layer || !out_summary || lod_index < 1 || lod_index > static_cast<int>(layer->lods.size()))
    {
        last_error() = "invalid layer LOD summary request";
        return 0;
    }
    const LodLevel& lod = layer->lods[static_cast<std::size_t>(lod_index - 1)];
    out_summary->min_range_km = lod.min_range_km;
    out_summary->segment_count = static_cast<int>(lod.segments.size());
    out_summary->point_count = static_cast<int>(lod.points.size());
    return 1;
}

T154_GIS_EXPORT uint64_t t154_gis_build_projected_cache_cdata(uint64_t handle, int lod_index,
                                                               const t154_gis_view_state* view,
                                                               uint64_t generation)
{
    auto layer = lookup_layer_shared(handle);
    if (!layer || !view)
    {
        last_error() = "invalid projected cache request";
        return 0;
    }
    return store_projected_cache(build_projected_cache(*layer, lod_index, *view, generation));
}

T154_GIS_EXPORT uint64_t t154_gis_start_projected_cache_cdata_job(uint64_t handle,
                                                                  int lod_index,
                                                                  const t154_gis_view_state* view,
                                                                  uint64_t generation)
{
    last_error().clear();
    std::shared_ptr<Layer> layer = lookup_layer_shared(handle);
    if (!layer)
    {
        last_error() = "invalid layer handle";
        return 0;
    }
    if (!view)
    {
        last_error() = "missing view state";
        return 0;
    }
    return start_projected_cache_cdata_job(handle, lod_index, *view, generation);
}

T154_GIS_EXPORT int t154_gis_poll_projected_cache_job(uint64_t job_handle)
{
    return poll_projected_cache_job(job_handle);
}

T154_GIS_EXPORT uint64_t t154_gis_finish_projected_cache_job(uint64_t job_handle)
{
    std::unique_ptr<ProjectedCacheJob> job = take_finished_projected_cache_job(job_handle);
    if (!job) return 0;

    ProjectedCacheResult result;
    try
    {
        result = job->future.get();
    }
    catch (const std::exception& ex)
    {
        last_error() = ex.what();
        return 0;
    }
    catch (...)
    {
        last_error() = "native projected cache job failed with unknown exception";
        return 0;
    }

    if (!result.error.empty())
    {
        last_error() = result.error;
        return 0;
    }
    if (!result.cache) return 0;
    last_error().clear();
    return store_projected_cache(std::move(result.cache));
}

T154_GIS_EXPORT void t154_gis_free_projected_cache_job(uint64_t job_handle)
{
    free_finished_projected_cache_job(job_handle);
}

T154_GIS_EXPORT void t154_gis_free_projected_cache(uint64_t cache_handle)
{
    erase_projected_cache(cache_handle);
}

T154_GIS_EXPORT uint64_t t154_gis_projected_cache_generation(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache ? cache->generation : 0;
}

T154_GIS_EXPORT int t154_gis_projected_cache_segment_count(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache ? static_cast<int>(cache->segments.size()) : 0;
}

T154_GIS_EXPORT const t154_gis_span* t154_gis_projected_cache_segments(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache && !cache->segments.empty() ? cache->segments.data() : nullptr;
}

T154_GIS_EXPORT const double* t154_gis_projected_cache_segment_coords(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache && !cache->segment_coords.empty() ? cache->segment_coords.data() : nullptr;
}

T154_GIS_EXPORT int t154_gis_projected_cache_outline_count(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache ? static_cast<int>(cache->outlines.size()) : 0;
}

T154_GIS_EXPORT const t154_gis_span* t154_gis_projected_cache_outlines(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache && !cache->outlines.empty() ? cache->outlines.data() : nullptr;
}

T154_GIS_EXPORT const double* t154_gis_projected_cache_outline_coords(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache && !cache->outline_coords.empty() ? cache->outline_coords.data() : nullptr;
}

T154_GIS_EXPORT int t154_gis_projected_cache_triangle_count(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache ? static_cast<int>(cache->triangles.size() / 6) : 0;
}

T154_GIS_EXPORT const double* t154_gis_projected_cache_triangles(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache && !cache->triangles.empty() ? cache->triangles.data() : nullptr;
}

T154_GIS_EXPORT int t154_gis_projected_cache_rasterize_fill(uint64_t cache_handle,
                                                            double offset_x,
                                                            double offset_y,
                                                            unsigned char* rgba,
                                                            int width,
                                                            int height,
                                                            int clear,
                                                            int r,
                                                            int g,
                                                            int b,
                                                            int a)
{
    last_error().clear();
    auto cache = lookup_projected_cache_shared(cache_handle);
    if (!cache || !rgba || width <= 0 || height <= 0)
    {
        last_error() = "invalid projected cache or raster target";
        return -1;
    }
    auto* pixels = reinterpret_cast<std::uint32_t*>(rgba);
    if (clear) std::memset(rgba, 0, static_cast<size_t>(width) * static_cast<size_t>(height) * 4);

    auto clamp_byte = [](int v) { return static_cast<std::uint32_t>(v < 0 ? 0 : (v > 255 ? 255 : v)); };
    // Bytes in memory are R, G, B, A (little-endian word).
    const std::uint32_t color = clamp_byte(r) | (clamp_byte(g) << 8) | (clamp_byte(b) << 16) | (clamp_byte(a) << 24);

    // Pixel (x, y) is sampled at its centre; row 0 is the bottom row, as in the map's y-up
    // screen space and OpenGL textures. Samples exactly on an edge belong to one side only
    // (owner chosen by edge direction), so triangles sharing an edge never fill a pixel twice
    // or leave a gap: the overall fill is uniform at the fill alpha.
    const std::vector<double>& tris = cache->triangles;
    const size_t tri_count = tris.size() / 6;
    int drawn = 0;
    for (size_t t = 0; t < tri_count; ++t)
    {
        double x[3] = { tris[t * 6] + offset_x, tris[t * 6 + 2] + offset_x, tris[t * 6 + 4] + offset_x };
        double y[3] = { tris[t * 6 + 1] + offset_y, tris[t * 6 + 3] + offset_y, tris[t * 6 + 5] + offset_y };
        const double area = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0]);
        if (!(std::fabs(area) > 1e-12)) continue;
        if (area < 0)
        {
            std::swap(x[1], x[2]);
            std::swap(y[1], y[2]);
        }

        // Edge i runs v[i] -> v[i+1]; E(p) = dx * (py - y0) - dy * (px - x0) is > 0 inside.
        double edx[3], edy[3];
        bool owns_zero[3];
        for (int e = 0; e < 3; ++e)
        {
            const int n = (e + 1) % 3;
            edx[e] = x[n] - x[e];
            edy[e] = y[n] - y[e];
            owns_zero[e] = edy[e] < 0 || (edy[e] == 0 && edx[e] > 0);
        }
        auto inside = [&](double px, double py) {
            for (int e = 0; e < 3; ++e)
            {
                const double w = edx[e] * (py - y[e]) - edy[e] * (px - x[e]);
                if (w < 0 || (w == 0 && !owns_zero[e])) return false;
            }
            return true;
        };

        const double min_y = std::min(y[0], std::min(y[1], y[2]));
        const double max_y = std::max(y[0], std::max(y[1], y[2]));
        const double min_x = std::min(x[0], std::min(x[1], x[2]));
        const double max_x = std::max(x[0], std::max(x[1], x[2]));
        if (!std::isfinite(min_x) || !std::isfinite(max_x) || !std::isfinite(min_y) || !std::isfinite(max_y)) continue;
        const int row_lo = std::max(0, static_cast<int>(std::floor(min_y - 0.5)));
        const int row_hi = std::min(height - 1, static_cast<int>(std::ceil(max_y - 0.5)));
        if (row_lo > row_hi || max_x < 0 || min_x > width) continue;

        for (int row = row_lo; row <= row_hi; ++row)
        {
            const double py = row + 0.5;
            // Each edge bounds px from one side: E(px) = -dy * px + (dx * (py - y0) + dy * x0).
            double lo = min_x, hi = max_x;
            bool empty = false;
            for (int e = 0; e < 3 && !empty; ++e)
            {
                const double k = -edy[e];
                const double c = edx[e] * (py - y[e]) + edy[e] * x[e];
                if (k > 0) lo = std::max(lo, -c / k);
                else if (k < 0) hi = std::min(hi, -c / k);
                else if (c < 0) empty = true;
            }
            if (empty || lo > hi + 1.0) continue;
            int xs = std::max(0, static_cast<int>(std::floor(lo - 0.5)));
            int xe = std::min(width - 1, static_cast<int>(std::ceil(hi - 0.5)));
            while (xs <= xe && !inside(xs + 0.5, py)) ++xs;
            while (xe >= xs && !inside(xe + 0.5, py)) --xe;
            if (xs > xe) continue;
            std::uint32_t* out = pixels + static_cast<size_t>(row) * static_cast<size_t>(width);
            for (int px = xs; px <= xe; ++px) out[px] = color;
        }
        ++drawn;
    }
    return drawn;
}

T154_GIS_EXPORT int t154_gis_projected_cache_point_count(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache ? static_cast<int>(cache->points.size()) : 0;
}

T154_GIS_EXPORT const t154_gis_projected_point* t154_gis_projected_cache_points(uint64_t cache_handle)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    return cache && !cache->points.empty() ? cache->points.data() : nullptr;
}

T154_GIS_EXPORT const char* t154_gis_projected_cache_point_property(uint64_t cache_handle, int point_index,
                                                                    const char* key)
{
    auto cache = lookup_projected_cache_shared(cache_handle);
    if (!cache || !key || point_index < 0 || point_index >= static_cast<int>(cache->point_properties.size()))
        return nullptr;
    const auto it = cache->point_properties[static_cast<std::size_t>(point_index)].values.find(key);
    return it == cache->point_properties[static_cast<std::size_t>(point_index)].values.end() ? nullptr : it->second.c_str();
}

T154_GIS_EXPORT uint64_t t154_gis_query_features(const char* path_utf8,
                                                 const char* object_name,
                                                 double min_lat,
                                                 double max_lat,
                                                 double min_lon,
                                                 double max_lon,
                                                 const char* const* fields,
                                                 int field_count)
{
    last_error().clear();
    if (!path_utf8 || path_utf8[0] == '\0')
    {
        last_error() = "empty layer path";
        return 0;
    }
    if (!(min_lat <= max_lat) || !(min_lon <= max_lon))
    {
        last_error() = "invalid query rectangle";
        return 0;
    }

    std::vector<std::string> field_names;
    for (int i = 0; fields && i < field_count; ++i)
        if (fields[i]) field_names.emplace_back(fields[i]);

    BBox bbox;
    bbox.min_lat = min_lat;
    bbox.max_lat = max_lat;
    bbox.min_lon = min_lon;
    bbox.max_lon = max_lon;
    try
    {
        auto set = query_features_impl(path_utf8, object_name, bbox, field_names);
        if (!set) return 0;
        return store_feature_set(std::move(set));
    }
    catch (const std::exception& ex)
    {
        last_error() = std::string("feature query failed: ") + ex.what();
        return 0;
    }
}

T154_GIS_EXPORT int t154_gis_feature_set_count(uint64_t set_handle)
{
    auto set = lookup_feature_set_shared(set_handle);
    return set ? static_cast<int>(set->features.size()) : 0;
}

T154_GIS_EXPORT const t154_gis_feature* t154_gis_feature_set_features(uint64_t set_handle)
{
    auto set = lookup_feature_set_shared(set_handle);
    return set && !set->features.empty() ? set->features.data() : nullptr;
}

T154_GIS_EXPORT const t154_gis_span* t154_gis_feature_set_parts(uint64_t set_handle)
{
    auto set = lookup_feature_set_shared(set_handle);
    return set && !set->parts.empty() ? set->parts.data() : nullptr;
}

T154_GIS_EXPORT const double* t154_gis_feature_set_coords(uint64_t set_handle)
{
    auto set = lookup_feature_set_shared(set_handle);
    return set && !set->coords.empty() ? set->coords.data() : nullptr;
}

T154_GIS_EXPORT const char* t154_gis_feature_set_property(uint64_t set_handle, int feature_index, const char* key)
{
    auto set = lookup_feature_set_shared(set_handle);
    if (!set || !key || feature_index < 0 || feature_index >= static_cast<int>(set->properties.size()))
        return nullptr;
    const auto& values = set->properties[static_cast<std::size_t>(feature_index)].values;
    const auto it = values.find(key);
    return it == values.end() ? nullptr : it->second.c_str();
}

T154_GIS_EXPORT void t154_gis_free_feature_set(uint64_t set_handle)
{
    erase_feature_set(set_handle);
}

T154_GIS_EXPORT int t154_gis_rebuild_navaid_index(const t154_gis_navaid_record* records, int count)
{
    last_error().clear();
    std::string error;
    const int indexed = rebuild_navaid_index(records, count, error);
    if (!error.empty()) last_error() = error;
    return indexed;
}

T154_GIS_EXPORT int t154_gis_query_navaids(double min_lat,
                                           double max_lat,
                                           double min_lon,
                                           double max_lon,
                                           const int* types,
                                           int type_count,
                                           t154_gis_navaid_result** out_records)
{
    last_error().clear();
    if (min_lat > max_lat)
    {
        last_error() = "invalid navaid query latitude range";
        if (out_records) *out_records = nullptr;
        return 0;
    }

    std::string error;
    const int count = query_navaids_cdata(min_lat, max_lat, min_lon, max_lon, types, type_count, out_records, error);
    if (!error.empty()) last_error() = error;
    return count;
}

T154_GIS_EXPORT int t154_gis_query_navaid_indices(double min_lat,
                                                  double max_lat,
                                                  double min_lon,
                                                  double max_lon,
                                                  const int* types,
                                                  int type_count,
                                                  int** out_indices)
{
    last_error().clear();
    if (min_lat > max_lat)
    {
        last_error() = "invalid navaid query latitude range";
        if (out_indices) *out_indices = nullptr;
        return 0;
    }

    std::string error;
    const int count = query_navaid_indices_cdata(min_lat, max_lat, min_lon, max_lon, types, type_count, out_indices,
                                                 error);
    if (!error.empty()) last_error() = error;
    return count;
}

T154_GIS_EXPORT void t154_gis_free_navaid_indices(int* indices)
{
    std::free(indices);
}

T154_GIS_EXPORT int t154_gis_build_navaid_screen_cache(double min_lat,
                                                       double max_lat,
                                                       double min_lon,
                                                       double max_lon,
                                                       const int* types,
                                                       int type_count,
                                                       const t154_gis_view_state* view,
                                                       t154_gis_navaid_screen_item** out_items)
{
    last_error().clear();
    if (!view)
    {
        last_error() = "missing view state";
        if (out_items) *out_items = nullptr;
        return 0;
    }

    std::string error;
    const int count = build_navaid_screen_cache_cdata(min_lat, max_lat, min_lon, max_lon, types, type_count, *view,
                                                      out_items, error);
    if (!error.empty()) last_error() = error;
    return count;
}

T154_GIS_EXPORT void t154_gis_free_navaid_results(t154_gis_navaid_result* records)
{
    std::free(records);
}

T154_GIS_EXPORT void t154_gis_free_navaid_screen_items(t154_gis_navaid_screen_item* items)
{
    std::free(items);
}

T154_GIS_EXPORT const char* t154_gis_get_last_error()
{
    return last_error().c_str();
}
