#include "t154_gis_native/async_jobs.h"

#include "t154_gis_native/projected_cache.h"
#include "t154_gis_native/registry.h"

#include <exception>
#include <future>
#include <memory>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

namespace t154_gis_native
{
BackgroundThreadScope::BackgroundThreadScope()
{
#ifdef _WIN32
    // Vector loading is latency-insensitive background work. Windows background
    // mode lowers CPU, I/O and memory scheduling priority together, which keeps
    // cold GDAL/GEOS work from starving X-Plane's foreground simulation thread.
    background_mode_ =
        SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_BEGIN) != FALSE;
    if (!background_mode_)
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
#endif
}

BackgroundThreadScope::~BackgroundThreadScope()
{
#ifdef _WIN32
    if (background_mode_)
        SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_END);
#endif
}

std::uint64_t start_projected_cache_cdata_job(std::uint64_t layer_handle,
                                              int lod_index,
                                              const t154_gis_view_state& view,
                                              std::uint64_t generation)
{
    std::shared_ptr<Layer> layer = lookup_layer_shared(layer_handle);
    if (!layer)
    {
        last_error() = "invalid layer handle";
        return 0;
    }

    auto future = std::async(std::launch::async, [layer, lod_index, view, generation]() -> ProjectedCacheResult {
        BackgroundThreadScope background_thread;
        ProjectedCacheResult result;
        try
        {
            result.cache = build_projected_cache(*layer, lod_index, view, generation);
        }
        catch (const std::exception& ex)
        {
            result.error = ex.what();
        }
        catch (...)
        {
            result.error = "native projected cache job failed with unknown exception";
        }
        return result;
    });

    return store_projected_cache_job(std::move(future));
}
}
