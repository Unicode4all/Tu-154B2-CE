#include "t154_gis_native/api.h"
#include "t154_gis_native/async_jobs.h"

#include <atomic>
#include <condition_variable>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

namespace {
struct Pavement {
    std::vector<double> coords;
    std::vector<int> offsets, counts;
    std::atomic<bool> ready{false};
    t154_gis_triangle_mesh* mesh = nullptr;
    ~Pavement() { t154_gis_free_triangle_mesh(mesh); }
};
}

// Lua owns each job. The queue holds weak references so discarding an
// airport never waits for GEOS and skips its unstarted work.
struct t154_gis_pavement_job {
    std::shared_ptr<Pavement> data;
};

struct t154_gis_pavement_queue {
    std::mutex mutex;
    std::condition_variable wake;
    std::deque<std::weak_ptr<Pavement>> pending;
    bool stopping = false;
    std::thread worker;

    t154_gis_pavement_queue() : worker([this] {
        t154_gis_native::BackgroundThreadScope priority;
        for (;;) {
            std::shared_ptr<Pavement> p;
            {
                std::unique_lock<std::mutex> lock(mutex);
                wake.wait(lock, [this] { return stopping || !pending.empty(); });
                if (stopping) return;
                p = pending.front().lock();
                pending.pop_front();
            }
            if (!p) continue;
            try {
                p->mesh = t154_gis_triangulate_rings(p->coords.data(), p->offsets.data(),
                    p->counts.data(), static_cast<int>(p->counts.size()));
            } catch (...) {
                // A failed mesh leaves the existing outline fallback intact.
            }
            p->ready.store(true, std::memory_order_release);
        }
    }) {}

    ~t154_gis_pavement_queue() {
        {
            std::lock_guard<std::mutex> lock(mutex);
            stopping = true;
        }
        wake.notify_one();
        worker.join();
    }
};

T154_GIS_EXPORT t154_gis_pavement_queue* t154_gis_create_pavement_queue() {
    try { return new t154_gis_pavement_queue; }
    catch (...) { return nullptr; }
}

T154_GIS_EXPORT void t154_gis_free_pavement_queue(t154_gis_pavement_queue* queue) {
    delete queue;
}

T154_GIS_EXPORT t154_gis_pavement_job* t154_gis_submit_pavement(t154_gis_pavement_queue* queue,
    const double* coords, const int* offsets, const int* counts, int rings, int points) {
    if (!queue || !coords || !offsets || !counts || rings < 1 || points < 3) return nullptr;
    for (int i = 0; i < rings; ++i)
        if (offsets[i] < 0 || counts[i] < 3 || offsets[i] > points - counts[i]) return nullptr;
    try {
        auto p = std::make_shared<Pavement>();
        p->coords.assign(coords, coords + 2ULL * points);
        p->offsets.assign(offsets, offsets + rings);
        p->counts.assign(counts, counts + rings);
        auto job = std::make_unique<t154_gis_pavement_job>();
        job->data = p;
        {
            std::lock_guard<std::mutex> lock(queue->mutex);
            queue->pending.emplace_back(p);
        }
        queue->wake.notify_one();
        return job.release();
    } catch (...) { return nullptr; }
}

T154_GIS_EXPORT int t154_gis_poll_pavement(t154_gis_pavement_job* job, t154_gis_triangle_mesh** result) {
    if (!job || !result) return -1;
    auto& p = *job->data;
    if (!p.ready.load(std::memory_order_acquire)) return 0;
    *result = p.mesh;
    p.mesh = nullptr;
    return 1;
}

T154_GIS_EXPORT void t154_gis_free_pavement_job(t154_gis_pavement_job* job) {
    delete job;
}
