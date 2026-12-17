#pragma once

#include "t154_gis_native/api.h"

#include <cstdint>

namespace t154_gis_native
{
class BackgroundThreadScope
{
public:
    BackgroundThreadScope();
    ~BackgroundThreadScope();

    BackgroundThreadScope(const BackgroundThreadScope&) = delete;
    BackgroundThreadScope& operator=(const BackgroundThreadScope&) = delete;

private:
    bool background_mode_ = false;
};

std::uint64_t start_projected_cache_cdata_job(std::uint64_t layer_handle,
                                              int lod_index,
                                              const t154_gis_view_state& view,
                                              std::uint64_t generation);
}
