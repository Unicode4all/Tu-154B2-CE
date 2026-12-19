#pragma once

#include <cstdint>

#ifdef _WIN32
#define T154_GIS_EXPORT extern "C" __declspec(dllexport)
#else
#define T154_GIS_EXPORT extern "C"
#endif

struct t154_gis_view_state
{
    int projection_type;
    double center_lat;
    double center_lon;
    double map_center_x;
    double map_center_y;
    double scale;
    double view_center_lat;
    double view_center_lon;
    double lat_range;
    double lon_range;
    double perspective_altitude_km;
    double grid_rotation_deg;
};

struct t154_gis_navaid_record
{
    int type;
    double lat;
    double lon;
    double alt;
    double freq;
    double heading;
    const char* id;
    const char* name;
    int has_dme;
};

struct t154_gis_navaid_result
{
    int type;
    double lat;
    double lon;
    double alt;
    double freq;
    double heading;
    int has_dme;
    char id[32];
    char name[128];
};

struct t154_gis_navaid_screen_item
{
    int type;
    double px;
    double py;
    double lat;
    double lon;
    double alt;
    double freq;
    double heading;
    int has_dme;
    char id[32];
    char name[128];
    char label[192];
};

struct t154_gis_span
{
    int offset;
    int count;
};

struct t154_gis_projected_point
{
    double px;
    double py;
};

struct t154_gis_coord
{
    double lon;
    double lat;
};

struct t154_gis_triangle
{
    int a;
    int b;
    int c;
};

struct t154_gis_triangle_mesh
{
    int coord_count;
    t154_gis_coord* coords;
    int triangle_count;
    t154_gis_triangle* triangles;
};

// Raw geographic features from t154_gis_query_features. Multi-geometries are split into one
// feature per member. kind: T154_GIS_FEATURE_POINT/LINE/POLYGON. A polygon's first part is
// its exterior ring, the rest are holes; rings keep the source's closing point.
#define T154_GIS_FEATURE_POINT 1
#define T154_GIS_FEATURE_LINE 2
#define T154_GIS_FEATURE_POLYGON 3

struct t154_gis_feature
{
    int kind;
    int part_offset;
    int part_count;
};

struct t154_gis_lod_summary
{
    double min_range_km;
    int segment_count;
    int point_count;
};

T154_GIS_EXPORT const char* t154_gis_version();
T154_GIS_EXPORT t154_gis_triangle_mesh* t154_gis_triangulate_rings(const double* coords,
                                                                   const int* ring_offsets,
                                                                   const int* ring_counts,
                                                                   int ring_count);
T154_GIS_EXPORT void t154_gis_free_triangle_mesh(t154_gis_triangle_mesh* mesh);

struct t154_gis_pavement_queue;
struct t154_gis_pavement_job;
T154_GIS_EXPORT t154_gis_pavement_queue* t154_gis_create_pavement_queue();
T154_GIS_EXPORT void t154_gis_free_pavement_queue(t154_gis_pavement_queue*);
T154_GIS_EXPORT t154_gis_pavement_job* t154_gis_submit_pavement(t154_gis_pavement_queue*,
    const double*, const int*, const int*, int, int);
T154_GIS_EXPORT int t154_gis_poll_pavement(t154_gis_pavement_job*, t154_gis_triangle_mesh**);
T154_GIS_EXPORT void t154_gis_free_pavement_job(t154_gis_pavement_job*);

T154_GIS_EXPORT std::uint64_t t154_gis_load_layer(const char* path_utf8,
                                                  const char* object_name,
                                                  int shared_lines,
                                                  int use_lod);
T154_GIS_EXPORT std::uint64_t t154_gis_start_load_layer(const char* path_utf8,
                                                        const char* object_name,
                                                        int shared_lines,
                                                        int use_lod);
T154_GIS_EXPORT int t154_gis_poll_load_job(std::uint64_t job_handle);
T154_GIS_EXPORT std::uint64_t t154_gis_finish_load_job(std::uint64_t job_handle);
T154_GIS_EXPORT void t154_gis_free_load_job(std::uint64_t job_handle);
T154_GIS_EXPORT void t154_gis_free_layer(std::uint64_t handle);
T154_GIS_EXPORT int t154_gis_select_lod(std::uint64_t handle, double range_km);
T154_GIS_EXPORT int t154_gis_layer_lod_count(std::uint64_t handle);
T154_GIS_EXPORT int t154_gis_layer_lod_summary(std::uint64_t handle, int lod_index, t154_gis_lod_summary* out_summary);
T154_GIS_EXPORT std::uint64_t t154_gis_build_projected_cache_cdata(std::uint64_t handle,
                                                                   int lod_index,
                                                                   const t154_gis_view_state* view,
                                                                   std::uint64_t generation);
T154_GIS_EXPORT std::uint64_t t154_gis_start_projected_cache_cdata_job(std::uint64_t handle,
                                                                       int lod_index,
                                                                       const t154_gis_view_state* view,
                                                                       std::uint64_t generation);
T154_GIS_EXPORT int t154_gis_poll_projected_cache_job(std::uint64_t job_handle);
T154_GIS_EXPORT std::uint64_t t154_gis_finish_projected_cache_job(std::uint64_t job_handle);
T154_GIS_EXPORT void t154_gis_free_projected_cache_job(std::uint64_t job_handle);
T154_GIS_EXPORT void t154_gis_free_projected_cache(std::uint64_t cache_handle);
T154_GIS_EXPORT std::uint64_t t154_gis_projected_cache_generation(std::uint64_t cache_handle);
T154_GIS_EXPORT int t154_gis_projected_cache_segment_count(std::uint64_t cache_handle);
T154_GIS_EXPORT const t154_gis_span* t154_gis_projected_cache_segments(std::uint64_t cache_handle);
T154_GIS_EXPORT const double* t154_gis_projected_cache_segment_coords(std::uint64_t cache_handle);
T154_GIS_EXPORT int t154_gis_projected_cache_outline_count(std::uint64_t cache_handle);
T154_GIS_EXPORT const t154_gis_span* t154_gis_projected_cache_outlines(std::uint64_t cache_handle);
T154_GIS_EXPORT const double* t154_gis_projected_cache_outline_coords(std::uint64_t cache_handle);
T154_GIS_EXPORT int t154_gis_projected_cache_triangle_count(std::uint64_t cache_handle);
T154_GIS_EXPORT const double* t154_gis_projected_cache_triangles(std::uint64_t cache_handle);
// Fills the cache's triangles, translated by offset_x/y, into a width x height RGBA8 buffer
// (row 0 = bottom) with one solid colour; pixels outside the fill are left as they are, or
// zeroed first when clear is non-zero. Returns the number of triangles drawn, -1 on error.
// Lets a caller upload a whole polygon fill as one texture instead of one call per triangle.
T154_GIS_EXPORT int t154_gis_projected_cache_rasterize_fill(std::uint64_t cache_handle,
                                                            double offset_x,
                                                            double offset_y,
                                                            unsigned char* rgba,
                                                            int width,
                                                            int height,
                                                            int clear,
                                                            int r,
                                                            int g,
                                                            int b,
                                                            int a);
T154_GIS_EXPORT int t154_gis_projected_cache_point_count(std::uint64_t cache_handle);
T154_GIS_EXPORT const t154_gis_projected_point* t154_gis_projected_cache_points(std::uint64_t cache_handle);
T154_GIS_EXPORT const char* t154_gis_projected_cache_point_property(std::uint64_t cache_handle,
                                                                    int point_index,
                                                                    const char* key);
// Reads the features of a vector source that intersect a lon/lat rectangle (OGR spatial
// filter; a rectangle past ±180° longitude wraps). fields: attribute names to keep, all
// when field_count is 0. Returns a feature set handle, 0 on failure.
T154_GIS_EXPORT std::uint64_t t154_gis_query_features(const char* path_utf8,
                                                      const char* object_name,
                                                      double min_lat,
                                                      double max_lat,
                                                      double min_lon,
                                                      double max_lon,
                                                      const char* const* fields,
                                                      int field_count);
T154_GIS_EXPORT int t154_gis_feature_set_count(std::uint64_t set_handle);
T154_GIS_EXPORT const t154_gis_feature* t154_gis_feature_set_features(std::uint64_t set_handle);
T154_GIS_EXPORT const t154_gis_span* t154_gis_feature_set_parts(std::uint64_t set_handle);
T154_GIS_EXPORT const double* t154_gis_feature_set_coords(std::uint64_t set_handle);
T154_GIS_EXPORT const char* t154_gis_feature_set_property(std::uint64_t set_handle, int feature_index, const char* key);
T154_GIS_EXPORT void t154_gis_free_feature_set(std::uint64_t set_handle);
T154_GIS_EXPORT int t154_gis_rebuild_navaid_index(const t154_gis_navaid_record* records, int count);
T154_GIS_EXPORT int t154_gis_query_navaids(double min_lat,
                                           double max_lat,
                                           double min_lon,
                                           double max_lon,
                                           const int* types,
                                           int type_count,
                                           t154_gis_navaid_result** out_records);
// Same query, returning only each match's position in the record array last passed to
// t154_gis_rebuild_navaid_index (0-based), so the caller can reuse its own records
// instead of copying them out. Free with t154_gis_free_navaid_indices.
T154_GIS_EXPORT int t154_gis_query_navaid_indices(double min_lat,
                                                  double max_lat,
                                                  double min_lon,
                                                  double max_lon,
                                                  const int* types,
                                                  int type_count,
                                                  int** out_indices);
T154_GIS_EXPORT void t154_gis_free_navaid_indices(int* indices);
T154_GIS_EXPORT int t154_gis_build_navaid_screen_cache(double min_lat,
                                                       double max_lat,
                                                       double min_lon,
                                                       double max_lon,
                                                       const int* types,
                                                       int type_count,
                                                       const t154_gis_view_state* view,
                                                       t154_gis_navaid_screen_item** out_items);
T154_GIS_EXPORT void t154_gis_free_navaid_results(t154_gis_navaid_result* records);
T154_GIS_EXPORT void t154_gis_free_navaid_screen_items(t154_gis_navaid_screen_item* items);
T154_GIS_EXPORT const char* t154_gis_get_last_error();
