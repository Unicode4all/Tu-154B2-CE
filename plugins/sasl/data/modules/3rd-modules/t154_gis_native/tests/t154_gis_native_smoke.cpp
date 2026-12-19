#include "t154_gis_native/api.h"

#include <chrono>
#include <thread>

int main() {
    auto* queue = t154_gis_create_pavement_queue();
    if (!queue) return 1;
    const int offset = 0, count = 4;
    for (int i = 0; i < 50; ++i) {
        double coords[] = {0,0, 0,1, 1,1, 1,0};
        auto* job = t154_gis_submit_pavement(queue, coords, &offset, &count, 1, 4);
        if (!job) return 2;
        if (i % 5 == 0) {
            t154_gis_triangle_mesh* mesh = nullptr;
            auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
            while (!t154_gis_poll_pavement(job, &mesh)) {
                if (std::chrono::steady_clock::now() >= deadline) return 3;
                std::this_thread::sleep_for(std::chrono::milliseconds(1));
            }
            if (!mesh || mesh->triangle_count != 2) return 4;
            t154_gis_free_triangle_mesh(mesh);
        }
        t154_gis_free_pavement_job(job);
    }
    t154_gis_free_pavement_queue(queue);
}
