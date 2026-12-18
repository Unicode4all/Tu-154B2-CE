#include "t154_gis_native/registry.h"

#include <chrono>
#include <mutex>
#include <unordered_map>
#include <utility>

namespace t154_gis_native
{
namespace
{
std::mutex g_mutex;
std::unordered_map<std::uint64_t, std::shared_ptr<Layer>> g_layers;
std::unordered_map<std::uint64_t, std::unique_ptr<LoadJob>> g_load_jobs;
std::unordered_map<std::uint64_t, std::shared_ptr<ProjectedCache>> g_projected_caches;
std::unordered_map<std::uint64_t, std::unique_ptr<ProjectedCacheJob>> g_projected_cache_jobs;
std::unordered_map<std::uint64_t, std::shared_ptr<FeatureSet>> g_feature_sets;
std::uint64_t g_next_handle = 1;
thread_local std::string g_last_error;
}

std::string& last_error()
{
    return g_last_error;
}

std::uint64_t store_layer(std::unique_ptr<Layer> layer)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    const std::uint64_t handle = g_next_handle++;
    g_layers[handle] = std::shared_ptr<Layer>(std::move(layer));
    return handle;
}

Layer* lookup_layer(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_layers.find(handle);
    return it == g_layers.end() ? nullptr : it->second.get();
}

std::shared_ptr<Layer> lookup_layer_shared(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_layers.find(handle);
    return it == g_layers.end() ? std::shared_ptr<Layer>() : it->second;
}

void erase_layer(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    g_layers.erase(handle);
}

std::uint64_t store_load_job(std::future<LoadResult>&& future)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    const std::uint64_t handle = g_next_handle++;
    g_load_jobs[handle] = std::make_unique<LoadJob>(std::move(future));
    return handle;
}

bool load_job_ready(const LoadJob& job)
{
    return job.future.wait_for(std::chrono::seconds(0)) == std::future_status::ready;
}

int poll_load_job(std::uint64_t job_handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_load_jobs.find(job_handle);
    if (it == g_load_jobs.end())
    {
        g_last_error = "invalid load job handle";
        return -1;
    }
    return load_job_ready(*it->second) ? 1 : 0;
}

std::unique_ptr<LoadJob> take_finished_load_job(std::uint64_t job_handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_load_jobs.find(job_handle);
    if (it == g_load_jobs.end())
    {
        g_last_error = "invalid load job handle";
        return nullptr;
    }
    if (!load_job_ready(*it->second))
    {
        g_last_error = "load job is still running";
        return nullptr;
    }

    std::unique_ptr<LoadJob> job = std::move(it->second);
    g_load_jobs.erase(it);
    return job;
}

void free_finished_load_job(std::uint64_t job_handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_load_jobs.find(job_handle);
    if (it == g_load_jobs.end()) return;
    if (!load_job_ready(*it->second))
    {
        g_last_error = "load job is still running";
        return;
    }
    g_load_jobs.erase(it);
}

std::uint64_t store_projected_cache(std::unique_ptr<ProjectedCache> cache)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    const std::uint64_t handle = g_next_handle++;
    g_projected_caches[handle] = std::shared_ptr<ProjectedCache>(std::move(cache));
    return handle;
}

std::shared_ptr<ProjectedCache> lookup_projected_cache_shared(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_projected_caches.find(handle);
    return it == g_projected_caches.end() ? std::shared_ptr<ProjectedCache>() : it->second;
}

void erase_projected_cache(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    g_projected_caches.erase(handle);
}

std::uint64_t store_projected_cache_job(std::future<ProjectedCacheResult>&& future)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    const std::uint64_t handle = g_next_handle++;
    g_projected_cache_jobs[handle] = std::make_unique<ProjectedCacheJob>(std::move(future));
    return handle;
}

int poll_projected_cache_job(std::uint64_t job_handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_projected_cache_jobs.find(job_handle);
    if (it == g_projected_cache_jobs.end())
    {
        g_last_error = "invalid projected cache job handle";
        return -1;
    }
    return it->second->future.wait_for(std::chrono::seconds(0)) == std::future_status::ready ? 1 : 0;
}

std::unique_ptr<ProjectedCacheJob> take_finished_projected_cache_job(std::uint64_t job_handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_projected_cache_jobs.find(job_handle);
    if (it == g_projected_cache_jobs.end())
    {
        g_last_error = "invalid projected cache job handle";
        return nullptr;
    }
    if (it->second->future.wait_for(std::chrono::seconds(0)) != std::future_status::ready)
    {
        g_last_error = "projected cache job is still running";
        return nullptr;
    }

    std::unique_ptr<ProjectedCacheJob> job = std::move(it->second);
    g_projected_cache_jobs.erase(it);
    return job;
}

void free_finished_projected_cache_job(std::uint64_t job_handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_projected_cache_jobs.find(job_handle);
    if (it == g_projected_cache_jobs.end()) return;
    if (it->second->future.wait_for(std::chrono::seconds(0)) != std::future_status::ready)
    {
        g_last_error = "projected cache job is still running";
        return;
    }
    g_projected_cache_jobs.erase(it);
}

std::uint64_t store_feature_set(std::unique_ptr<FeatureSet> set)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    const std::uint64_t handle = g_next_handle++;
    g_feature_sets[handle] = std::shared_ptr<FeatureSet>(std::move(set));
    return handle;
}

std::shared_ptr<FeatureSet> lookup_feature_set_shared(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    auto it = g_feature_sets.find(handle);
    return it == g_feature_sets.end() ? std::shared_ptr<FeatureSet>() : it->second;
}

void erase_feature_set(std::uint64_t handle)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    g_feature_sets.erase(handle);
}
}
