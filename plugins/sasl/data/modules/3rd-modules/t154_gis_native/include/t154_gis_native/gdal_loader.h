#pragma once

#include "t154_gis_native/types.h"

#include <memory>
#include <string>
#include <vector>

class OGRFeature;

namespace t154_gis_native
{
void ensure_gdal_registered();
Properties read_properties(OGRFeature* feature);
std::unique_ptr<FeatureSet> query_features_impl(const char* path, const char* object_name, const BBox& bbox,
                                                const std::vector<std::string>& fields);
std::unique_ptr<Layer> load_layer_impl(const char* path, const char* object_name, bool shared_lines, bool use_lod);
int select_lod(const Layer& layer, double range_km);
}
