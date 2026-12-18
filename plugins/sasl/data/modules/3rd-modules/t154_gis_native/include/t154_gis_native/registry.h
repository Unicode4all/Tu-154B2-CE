#pragma once

#include "t154_gis_native/types.h"

#include <cstdint>
#include <future>
#include <memory>
#include <string>

namespace t154_gis_native
{
struct LoadJob
{
    explicit LoadJob(std::future<LoadResult>&& load_future) : future(std::move(load_future)) {}
    std::future<LoadResult> future;
};

struct ProjectedCacheJob
{
    explicit ProjectedCacheJob(std::future<ProjectedCacheResult>&& cache_future) : future(std::move(cache_future)) {}
    std::future<ProjectedCacheResult> future;
};

std::string& last_error();
std::uint64_t store_layer(std::unique_ptr<Layer> layer);
Layer* lookup_layer(std::uint64_t handle);
std::shared_ptr<Layer> lookup_layer_shared(std::uint64_t handle);
void erase_layer(std::uint64_t handle);
std::uint64_t store_load_job(std::future<LoadResult>&& future);
int poll_load_job(std::uint64_t job_handle);
std::unique_ptr<LoadJob> take_finished_load_job(std::uint64_t job_handle);
void free_finished_load_job(std::uint64_t job_handle);
bool load_job_ready(const LoadJob& job);
std::uint64_t store_projected_cache(std::unique_ptr<ProjectedCache> cache);
std::shared_ptr<ProjectedCache> lookup_projected_cache_shared(std::uint64_t handle);
void erase_projected_cache(std::uint64_t handle);
std::uint64_t store_projected_cache_job(std::future<ProjectedCacheResult>&& future);
int poll_projected_cache_job(std::uint64_t job_handle);
std::unique_ptr<ProjectedCacheJob> take_finished_projected_cache_job(std::uint64_t job_handle);
void free_finished_projected_cache_job(std::uint64_t job_handle);
std::uint64_t store_feature_set(std::unique_ptr<FeatureSet> set);
std::shared_ptr<FeatureSet> lookup_feature_set_shared(std::uint64_t handle);
void erase_feature_set(std::uint64_t handle);
}
