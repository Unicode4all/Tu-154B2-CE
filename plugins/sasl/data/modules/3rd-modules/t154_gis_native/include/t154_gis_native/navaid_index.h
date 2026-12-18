#pragma once

#include "t154_gis_native/api.h"

#include <string>

namespace t154_gis_native
{
int rebuild_navaid_index(const t154_gis_navaid_record* records, int count, std::string& error);
int query_navaids_cdata(double min_lat,
                        double max_lat,
                        double min_lon,
                        double max_lon,
                        const int* types,
                        int type_count,
                        t154_gis_navaid_result** out_records,
                        std::string& error);
int query_navaid_indices_cdata(double min_lat,
                               double max_lat,
                               double min_lon,
                               double max_lon,
                               const int* types,
                               int type_count,
                               int** out_indices,
                               std::string& error);
int build_navaid_screen_cache_cdata(double min_lat,
                                    double max_lat,
                                    double min_lon,
                                    double max_lon,
                                    const int* types,
                                    int type_count,
                                    const t154_gis_view_state& view,
                                    t154_gis_navaid_screen_item** out_items,
                                    std::string& error);
}
