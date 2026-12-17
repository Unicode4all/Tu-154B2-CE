#include "t154_gis_native/navaid_index.h"

#include "t154_gis_native/projection.h"

#include <cmath>
#include <cstdlib>
#include <cstring>
#include <iomanip>
#include <mutex>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace t154_gis_native
{
namespace
{
struct NativeNavaid
{
    int type = 0;
    double lat = 0.0;
    double lon = 0.0;
    double alt = 0.0;
    double freq = 0.0;
    double heading = 0.0;
    std::string id;
    std::string name;
    bool has_dme = false;
    // Position in the record array passed to rebuild_navaid_index (invalid records are
    // skipped, so it can differ from the position in g_navaids).
    int source_index = 0;
};

std::mutex g_navaid_mutex;
std::vector<NativeNavaid> g_navaids;
std::unordered_map<std::string, std::vector<std::size_t>> g_navaid_grid;
constexpr double kNavaidGridCellDeg = 5.0;

std::string grid_key(int lat_cell, int lon_cell)
{
    return std::to_string(lat_cell) + ":" + std::to_string(lon_cell);
}

int lat_cell(double lat)
{
    return static_cast<int>(std::floor(lat / kNavaidGridCellDeg));
}

int lon_cell(double lon)
{
    return static_cast<int>(std::floor(normalize_lon(lon) / kNavaidGridCellDeg));
}

bool type_allowed(int type, const std::unordered_set<int>& types)
{
    return types.empty() || types.find(type) != types.end();
}

bool lon_in_range(double lon, double min_lon, double max_lon)
{
    if ((max_lon - min_lon) >= 360.0) return true;
    const double wlon = normalize_lon(lon);
    const double wmin = normalize_lon(min_lon);
    const double wmax = normalize_lon(max_lon);
    if (wmin <= wmax) return wlon >= wmin && wlon <= wmax;
    return wlon >= wmin || wlon <= wmax;
}

// Positions in g_navaids of the navaids inside the box. Caller holds g_navaid_mutex.
std::vector<std::size_t> query_indices_locked(double min_lat,
                                              double max_lat,
                                              double min_lon,
                                              double max_lon,
                                              const int* types,
                                              int type_count)
{
    std::unordered_set<int> type_set;
    for (int i = 0; types && i < type_count; ++i) type_set.insert(types[i]);

    std::vector<std::size_t> out;
    std::unordered_set<std::size_t> seen;
    if (g_navaids.empty()) return out;

    const int lat_start = lat_cell(min_lat);
    const int lat_end = lat_cell(max_lat);
    const bool unlimited_lon = (max_lon - min_lon) >= 360.0;
    const double wmin = normalize_lon(min_lon);
    const double wmax = normalize_lon(max_lon);

    auto scan_lon_range = [&](int current_lat_cell, double scan_min_lon, double scan_max_lon) {
        const int lon_start = lon_cell(scan_min_lon);
        const int lon_end = lon_cell(scan_max_lon);
        for (int current_lon_cell = lon_start; current_lon_cell <= lon_end; ++current_lon_cell)
        {
            const auto it = g_navaid_grid.find(grid_key(current_lat_cell, current_lon_cell));
            if (it == g_navaid_grid.end()) continue;
            for (std::size_t idx : it->second)
            {
                if (!seen.insert(idx).second || idx >= g_navaids.size()) continue;
                const NativeNavaid& nav = g_navaids[idx];
                if (!type_allowed(nav.type, type_set)) continue;
                if (nav.lat < min_lat || nav.lat > max_lat) continue;
                if (!lon_in_range(nav.lon, min_lon, max_lon)) continue;
                out.push_back(idx);
            }
        }
    };

    for (int current_lat_cell = lat_start; current_lat_cell <= lat_end; ++current_lat_cell)
    {
        if (unlimited_lon)
        {
            scan_lon_range(current_lat_cell, -180.0, 180.0);
        }
        else if (wmin <= wmax)
        {
            scan_lon_range(current_lat_cell, wmin, wmax);
        }
        else
        {
            scan_lon_range(current_lat_cell, wmin, 180.0);
            scan_lon_range(current_lat_cell, -180.0, wmax);
        }
    }

    return out;
}

std::vector<NativeNavaid> query_snapshot(double min_lat,
                                         double max_lat,
                                         double min_lon,
                                         double max_lon,
                                         const int* types,
                                         int type_count)
{
    std::vector<NativeNavaid> out;
    std::lock_guard<std::mutex> lock(g_navaid_mutex);
    const auto indices = query_indices_locked(min_lat, max_lat, min_lon, max_lon, types, type_count);
    out.reserve(indices.size());
    for (std::size_t idx : indices) out.push_back(g_navaids[idx]);
    return out;
}

std::string build_label(const NativeNavaid& nav)
{
    if (nav.type == 100 && nav.freq != 0.0) return nav.id + " ch" + std::to_string(static_cast<int>(nav.freq));
    if ((nav.type == 101 || nav.type == 102) && !nav.name.empty()) return nav.name;
    if (nav.type == 4)
    {
        std::ostringstream label;
        label << nav.name << "\n" << nav.id << " " << std::setprecision(6) << nav.freq;
        return label.str();
    }
    if (nav.type == 2)
    {
        std::ostringstream label;
        label << nav.name << " " << std::setprecision(6) << nav.freq;
        return label.str();
    }
    return nav.id;
}

void copy_fixed(char* dest, std::size_t dest_size, const std::string& src)
{
    if (!dest || dest_size == 0) return;
    const std::size_t len = std::min(dest_size - 1, src.size());
    std::memcpy(dest, src.data(), len);
    dest[len] = '\0';
}

void fill_navaid_result(t154_gis_navaid_result& out, const NativeNavaid& nav)
{
    out.type = nav.type;
    out.lat = nav.lat;
    out.lon = nav.lon;
    out.alt = nav.alt;
    out.freq = nav.freq;
    out.heading = nav.heading;
    out.has_dme = nav.has_dme ? 1 : 0;
    copy_fixed(out.id, sizeof(out.id), nav.id);
    copy_fixed(out.name, sizeof(out.name), nav.name);
}

void fill_screen_item(t154_gis_navaid_screen_item& out,
                      const NativeNavaid& nav,
                      double px,
                      double py,
                      const std::string& label)
{
    out.type = nav.type;
    out.px = px;
    out.py = py;
    out.lat = nav.lat;
    out.lon = nav.lon;
    out.alt = nav.alt;
    out.freq = nav.freq;
    out.heading = nav.heading;
    out.has_dme = nav.has_dme ? 1 : 0;
    copy_fixed(out.id, sizeof(out.id), nav.id);
    copy_fixed(out.name, sizeof(out.name), nav.name);
    copy_fixed(out.label, sizeof(out.label), label);
}
}

int rebuild_navaid_index(const t154_gis_navaid_record* records, int count, std::string& error)
{
    if (count < 0)
    {
        error = "invalid navaid count";
        return 0;
    }

    std::vector<NativeNavaid> navaids;
    navaids.reserve(static_cast<std::size_t>(count));
    std::unordered_map<std::string, std::vector<std::size_t>> grid;
    for (int i = 0; records && i < count; ++i)
    {
        const t154_gis_navaid_record& record = records[i];
        if (!std::isfinite(record.lat) || !std::isfinite(record.lon) ||
            record.lat < -90.0 || record.lat > 90.0)
            continue;

        NativeNavaid nav;
        nav.type = record.type;
        nav.lat = record.lat;
        nav.lon = normalize_lon(record.lon);
        nav.alt = record.alt;
        nav.freq = record.freq;
        nav.heading = record.heading;
        nav.id = record.id ? record.id : "";
        nav.name = record.name ? record.name : "";
        nav.has_dme = record.has_dme != 0;
        nav.source_index = i;

        const std::size_t idx = navaids.size();
        grid[grid_key(lat_cell(nav.lat), lon_cell(nav.lon))].push_back(idx);
        navaids.push_back(std::move(nav));
    }

    std::lock_guard<std::mutex> lock(g_navaid_mutex);
    g_navaids = std::move(navaids);
    g_navaid_grid = std::move(grid);
    return static_cast<int>(g_navaids.size());
}

int query_navaids_cdata(double min_lat,
                        double max_lat,
                        double min_lon,
                        double max_lon,
                        const int* types,
                        int type_count,
                        t154_gis_navaid_result** out_records,
                        std::string& error)
{
    if (!out_records)
    {
        error = "missing navaid result output";
        return 0;
    }
    *out_records = nullptr;

    const auto navaids = query_snapshot(min_lat, max_lat, min_lon, max_lon, types, type_count);
    if (navaids.empty()) return 0;

    auto* records = static_cast<t154_gis_navaid_result*>(
        std::calloc(navaids.size(), sizeof(t154_gis_navaid_result)));
    if (!records)
    {
        error = "navaid result allocation failed";
        return 0;
    }

    for (std::size_t i = 0; i < navaids.size(); ++i) fill_navaid_result(records[i], navaids[i]);
    *out_records = records;
    return static_cast<int>(navaids.size());
}

int query_navaid_indices_cdata(double min_lat,
                               double max_lat,
                               double min_lon,
                               double max_lon,
                               const int* types,
                               int type_count,
                               int** out_indices,
                               std::string& error)
{
    if (!out_indices)
    {
        error = "missing navaid index output";
        return 0;
    }
    *out_indices = nullptr;

    std::lock_guard<std::mutex> lock(g_navaid_mutex);
    const auto indices = query_indices_locked(min_lat, max_lat, min_lon, max_lon, types, type_count);
    if (indices.empty()) return 0;

    auto* result = static_cast<int*>(std::malloc(indices.size() * sizeof(int)));
    if (!result)
    {
        error = "navaid index allocation failed";
        return 0;
    }
    for (std::size_t i = 0; i < indices.size(); ++i) result[i] = g_navaids[indices[i]].source_index;
    *out_indices = result;
    return static_cast<int>(indices.size());
}

int build_navaid_screen_cache_cdata(double min_lat,
                                    double max_lat,
                                    double min_lon,
                                    double max_lon,
                                    const int* types,
                                    int type_count,
                                    const t154_gis_view_state& view,
                                    t154_gis_navaid_screen_item** out_items,
                                    std::string& error)
{
    if (!out_items)
    {
        error = "missing navaid screen item output";
        return 0;
    }
    *out_items = nullptr;

    const auto navaids = query_snapshot(min_lat, max_lat, min_lon, max_lon, types, type_count);
    std::vector<t154_gis_navaid_screen_item> items;
    items.reserve(navaids.size());
    for (const NativeNavaid& nav : navaids)
    {
        double px = 0.0, py = 0.0;
        if (!project_point(view, nav.lat, nav.lon, px, py)) continue;
        t154_gis_navaid_screen_item item{};
        fill_screen_item(item, nav, px, py, build_label(nav));
        items.push_back(item);
    }

    if (items.empty()) return 0;
    auto* result = static_cast<t154_gis_navaid_screen_item*>(
        std::malloc(items.size() * sizeof(t154_gis_navaid_screen_item)));
    if (!result)
    {
        error = "navaid screen item allocation failed";
        return 0;
    }
    std::memcpy(result, items.data(), items.size() * sizeof(t154_gis_navaid_screen_item));
    *out_items = result;
    return static_cast<int>(items.size());
}

}
