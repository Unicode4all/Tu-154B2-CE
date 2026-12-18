#pragma once

#include "t154_gis_native/api.h"
#include "t154_gis_native/types.h"

#include <cstdint>
#include <memory>

namespace t154_gis_native
{
std::unique_ptr<ProjectedCache> build_projected_cache(Layer& layer, int lod_index,
                                                      const t154_gis_view_state& view,
                                                      std::uint64_t generation);
}
