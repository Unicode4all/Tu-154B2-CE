#include <atomic>
#include <cctype>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <utility>
#include <vector>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace
{
    enum bridge_status : int
    {
        status_idle = 0,
        status_building = 1,
        status_ready = 2,
        status_error = 3,
    };

    enum lookup_status : int
    {
        lookup_ok = 0,
        lookup_pending = 1,
        lookup_not_found = 2,
        lookup_error = 3,
    };

    struct airport_span
    {
        std::size_t file_index = 0;
        std::size_t start = 0;
        std::size_t end = 0;
    };

    struct mapped_file
    {
#ifdef _WIN32
        HANDLE file = INVALID_HANDLE_VALUE;
        HANDLE mapping = nullptr;
#else
        int fd = -1;
#endif
        const char* data = nullptr;
        std::size_t size = 0;

        mapped_file() = default;
        mapped_file(const mapped_file&) = delete;
        mapped_file& operator=(const mapped_file&) = delete;

        mapped_file(mapped_file&& other) noexcept
        {
            move_from(std::move(other));
        }

        mapped_file& operator=(mapped_file&& other) noexcept
        {
            if (this != &other)
            {
                close();
                move_from(std::move(other));
            }
            return *this;
        }

        ~mapped_file()
        {
            close();
        }

        void move_from(mapped_file&& other) noexcept
        {
#ifdef _WIN32
            file = other.file;
            mapping = other.mapping;
            other.file = INVALID_HANDLE_VALUE;
            other.mapping = nullptr;
#else
            fd = other.fd;
            other.fd = -1;
#endif
            data = other.data;
            size = other.size;
            other.data = nullptr;
            other.size = 0;
        }

        void close()
        {
#ifdef _WIN32
            if (data != nullptr)
            {
                UnmapViewOfFile(data);
                data = nullptr;
            }
            if (mapping != nullptr)
            {
                CloseHandle(mapping);
                mapping = nullptr;
            }
            if (file != INVALID_HANDLE_VALUE)
            {
                CloseHandle(file);
                file = INVALID_HANDLE_VALUE;
            }
#else
            if (data != nullptr && size > 0)
            {
                munmap(const_cast<char*>(data), size);
                data = nullptr;
            }
            if (fd >= 0)
            {
                ::close(fd);
                fd = -1;
            }
#endif
            size = 0;
        }
    };

    struct bridge_state
    {
        std::mutex mutex;
        bridge_status status = status_idle;
        std::string detail;
        std::string path;
        std::vector<mapped_file> mapped_files;
        std::unordered_map<std::string, airport_span> index;
        std::unordered_map<std::string, airport_span> fallback_index;
        std::thread worker;
        std::atomic<bool> cancel_requested { false };
    };

    bridge_state g_state;
    thread_local std::string g_thread_text;
    thread_local int g_last_lookup_status = lookup_pending;

    static std::string uppercase_ascii(std::string_view text)
    {
        std::string out;
        out.reserve(text.size());
        for (char ch : text)
            out.push_back(static_cast<char>(std::toupper(static_cast<unsigned char>(ch))));
        return out;
    }

    static bool next_token(std::string_view line, std::size_t& pos, std::string_view& token)
    {
        while (pos < line.size() && std::isspace(static_cast<unsigned char>(line[pos])))
            ++pos;
        if (pos >= line.size())
        {
            token = {};
            return false;
        }
        const std::size_t start = pos;
        while (pos < line.size() && !std::isspace(static_cast<unsigned char>(line[pos])))
            ++pos;
        token = line.substr(start, pos - start);
        return true;
    }

    static bool parse_header_icao(std::string_view line, std::string& out_icao)
    {
        std::size_t pos = 0;
        std::string_view token;
        if (!next_token(line, pos, token))
            return false;

        int row_code = -1;
        if (token == "1")
            row_code = 1;
        else if (token == "16")
            row_code = 16;
        else if (token == "17")
            row_code = 17;
        else
            return false;

        (void)row_code;
        for (int i = 0; i < 3; ++i)
        {
            if (!next_token(line, pos, token))
                return false;
        }
        if (!next_token(line, pos, token) || token.empty())
            return false;

        out_icao = uppercase_ascii(token);
        return true;
    }

#ifdef _WIN32
    static std::wstring utf8_to_utf16(const std::string& text, std::string& error)
    {
        error.clear();
        if (text.empty())
            return {};

        int needed = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
        if (needed <= 0)
        {
            error = "MultiByteToWideChar(size) failed";
            return {};
        }

        std::wstring wide(static_cast<std::size_t>(needed), L'\0');
        int written = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, wide.data(), needed);
        if (written <= 0)
        {
            error = "MultiByteToWideChar(write) failed";
            return {};
        }

        if (!wide.empty() && wide.back() == L'\0')
            wide.pop_back();
        return wide;
    }
#endif

    static bool open_mapped_file(const std::string& path, mapped_file& out, std::string& error)
    {
        error.clear();
#ifdef _WIN32
        std::wstring wide = utf8_to_utf16(path, error);
        if (!error.empty())
            return false;

        HANDLE file = CreateFileW(
            wide.c_str(),
            GENERIC_READ,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
            nullptr,
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL,
            nullptr);
        if (file == INVALID_HANDLE_VALUE)
        {
            error = "CreateFileW failed";
            return false;
        }

        LARGE_INTEGER file_size {};
        if (!GetFileSizeEx(file, &file_size) || file_size.QuadPart <= 0)
        {
            CloseHandle(file);
            error = "GetFileSizeEx failed";
            return false;
        }

        HANDLE mapping = CreateFileMappingW(file, nullptr, PAGE_READONLY, 0, 0, nullptr);
        if (mapping == nullptr)
        {
            CloseHandle(file);
            error = "CreateFileMappingW failed";
            return false;
        }

        void* view = MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, 0);
        if (view == nullptr)
        {
            CloseHandle(mapping);
            CloseHandle(file);
            error = "MapViewOfFile failed";
            return false;
        }

        out.file = file;
        out.mapping = mapping;
        out.data = static_cast<const char*>(view);
        out.size = static_cast<std::size_t>(file_size.QuadPart);
        return true;
#else
        int fd = open(path.c_str(), O_RDONLY);
        if (fd < 0)
        {
            error = "open failed";
            return false;
        }

        struct stat st {};
        if (fstat(fd, &st) != 0 || st.st_size <= 0)
        {
            ::close(fd);
            error = "fstat failed";
            return false;
        }

        void* view = mmap(nullptr, static_cast<std::size_t>(st.st_size), PROT_READ, MAP_PRIVATE, fd, 0);
        if (view == MAP_FAILED)
        {
            ::close(fd);
            error = "mmap failed";
            return false;
        }

        out.fd = fd;
        out.data = static_cast<const char*>(view);
        out.size = static_cast<std::size_t>(st.st_size);
        return true;
#endif
    }

    static std::string trim_ascii(std::string_view text)
    {
        std::size_t first = 0;
        while (first < text.size() && std::isspace(static_cast<unsigned char>(text[first])))
            ++first;
        std::size_t last = text.size();
        while (last > first && std::isspace(static_cast<unsigned char>(text[last - 1])))
            --last;
        return std::string(text.substr(first, last - first));
    }

    static std::vector<std::string> split_path_list(std::string_view text)
    {
        std::vector<std::string> paths;
        std::size_t start = 0;
        while (start <= text.size())
        {
            std::size_t end = text.find('\n', start);
            if (end == std::string_view::npos)
                end = text.size();
            std::string path = trim_ascii(text.substr(start, end - start));
            if (!path.empty())
                paths.push_back(std::move(path));
            if (end == text.size())
                break;
            start = end + 1;
        }
        return paths;
    }

    static void collect_finished_worker()
    {
        std::thread worker_to_join;
        {
            std::lock_guard<std::mutex> lock(g_state.mutex);
            if (g_state.worker.joinable() && g_state.status != status_building)
                worker_to_join = std::move(g_state.worker);
        }
        if (worker_to_join.joinable())
            worker_to_join.join();
    }

    static void stop_worker_and_reset()
    {
        std::thread worker_to_join;
        {
            std::lock_guard<std::mutex> lock(g_state.mutex);
            g_state.cancel_requested.store(true, std::memory_order_release);
            if (g_state.worker.joinable())
                worker_to_join = std::move(g_state.worker);
        }

        if (worker_to_join.joinable())
            worker_to_join.join();

        std::lock_guard<std::mutex> lock(g_state.mutex);
        g_state.cancel_requested.store(false, std::memory_order_release);
        g_state.index.clear();
        g_state.fallback_index.clear();
        g_state.path.clear();
        g_state.detail.clear();
        g_state.status = status_idle;
        g_state.mapped_files.clear();
    }

    static void worker_build_index()
    {
        struct file_view
        {
            const char* data = nullptr;
            std::size_t size = 0;
        };
        std::vector<file_view> files;
        std::string path;
        {
            std::lock_guard<std::mutex> lock(g_state.mutex);
            files.reserve(g_state.mapped_files.size());
            for (const auto& mapped : g_state.mapped_files)
                files.push_back(file_view { mapped.data, mapped.size });
            path = g_state.path;
        }

        std::unordered_map<std::string, airport_span> local_index;
        std::unordered_map<std::string, airport_span> fallback_index;
        local_index.reserve(65536);

        for (std::size_t file_index = 0; file_index < files.size(); ++file_index)
        {
            const char* data = files[file_index].data;
            const std::size_t size = files[file_index].size;
            std::string current_icao;
            std::size_t current_start = 0;
            std::size_t pos = 0;
            const auto finish_airport = [&](std::size_t end) {
                if (current_icao.empty())
                    return;
                const airport_span span { file_index, current_start, end };
                const auto [it, inserted] = local_index.try_emplace(current_icao, span);
                // The last file is the base scenery. Only retain extra spans
                // for airports shadowed by a higher-priority file.
                if (!inserted && file_index + 1 == files.size() && it->second.file_index != file_index)
                    fallback_index.try_emplace(current_icao, span);
            };

            while (pos < size)
            {
                if (g_state.cancel_requested.load(std::memory_order_acquire))
                    return;

                const std::size_t line_start = pos;
                while (pos < size && data[pos] != '\n')
                    ++pos;
                std::size_t line_end = pos;
                if (pos < size && data[pos] == '\n')
                    ++pos;
                if (line_end > line_start && data[line_end - 1] == '\r')
                    --line_end;

                std::string header_icao;
                if (parse_header_icao(std::string_view(data + line_start, line_end - line_start), header_icao))
                {
                    finish_airport(line_start);
                    current_icao = std::move(header_icao);
                    current_start = line_start;
                }
            }

            finish_airport(size);
        }

        if (g_state.cancel_requested.load(std::memory_order_acquire))
            return;

        std::lock_guard<std::mutex> lock(g_state.mutex);
        if (g_state.cancel_requested.load(std::memory_order_acquire))
            return;

        g_state.index = std::move(local_index);
        g_state.fallback_index = std::move(fallback_index);
        g_state.status = status_ready;
        g_state.detail = "indexed " + std::to_string(g_state.index.size()) + " airports from " +
                         std::to_string(files.size()) + " apt.dat files";
    }

    static const char* thread_text(std::string text)
    {
        g_thread_text = std::move(text);
        return g_thread_text.empty() ? nullptr : g_thread_text.c_str();
    }
}

#ifdef _WIN32
#define APT_DAT_EXPORT extern "C" __declspec(dllexport)
#else
#define APT_DAT_EXPORT extern "C"
#endif

APT_DAT_EXPORT int apt_dat_begin_prewarm(const char* path_utf8)
{
    collect_finished_worker();

    if (path_utf8 == nullptr || path_utf8[0] == '\0')
    {
        std::lock_guard<std::mutex> lock(g_state.mutex);
        g_state.status = status_error;
        g_state.detail = "missing apt.dat path";
        return 0;
    }

    const std::string path(path_utf8);
    {
        std::lock_guard<std::mutex> lock(g_state.mutex);
        if ((g_state.status == status_building || g_state.status == status_ready) && g_state.path == path)
            return 1;
    }

    stop_worker_and_reset();

    std::vector<std::string> paths = split_path_list(path);
    if (paths.empty())
    {
        std::lock_guard<std::mutex> lock(g_state.mutex);
        g_state.status = status_error;
        g_state.path = path;
        g_state.detail = "missing apt.dat path";
        return 0;
    }

    std::vector<mapped_file> mapped_files;
    mapped_files.reserve(paths.size());
    for (const auto& file_path : paths)
    {
        mapped_file mapped;
        std::string open_error;
        if (!open_mapped_file(file_path, mapped, open_error))
        {
            std::lock_guard<std::mutex> lock(g_state.mutex);
            g_state.status = status_error;
            g_state.path = path;
            g_state.detail = open_error + ": " + file_path;
            return 0;
        }
        mapped_files.push_back(std::move(mapped));
    }

    {
        std::lock_guard<std::mutex> lock(g_state.mutex);
        g_state.path = path;
        g_state.mapped_files = std::move(mapped_files);
        g_state.index.clear();
        g_state.cancel_requested.store(false, std::memory_order_release);
        g_state.status = status_building;
        g_state.detail = "building airport lookup";
        g_state.worker = std::thread(worker_build_index);
    }

    return 1;
}

APT_DAT_EXPORT int apt_dat_get_status(void)
{
    collect_finished_worker();
    std::lock_guard<std::mutex> lock(g_state.mutex);
    return static_cast<int>(g_state.status);
}

APT_DAT_EXPORT const char* apt_dat_get_status_detail(void)
{
    collect_finished_worker();
    std::lock_guard<std::mutex> lock(g_state.mutex);
    return thread_text(g_state.detail);
}

static const char* get_airport_block(const char* icao, bool fallback)
{
    collect_finished_worker();

    if (icao == nullptr || icao[0] == '\0')
    {
        g_last_lookup_status = lookup_not_found;
        return nullptr;
    }

    std::string lookup_key = uppercase_ascii(icao);
    std::lock_guard<std::mutex> lock(g_state.mutex);

    if (g_state.status == status_building || g_state.status == status_idle)
    {
        g_last_lookup_status = lookup_pending;
        return nullptr;
    }

    if (g_state.status == status_error || g_state.mapped_files.empty())
    {
        g_last_lookup_status = lookup_error;
        return nullptr;
    }

    const auto& index = fallback ? g_state.fallback_index : g_state.index;
    const auto it = index.find(lookup_key);
    if (it == index.end() || it->second.file_index >= g_state.mapped_files.size())
    {
        g_last_lookup_status = lookup_not_found;
        return nullptr;
    }

    const mapped_file& mapped = g_state.mapped_files[it->second.file_index];
    if (it->second.end <= it->second.start || it->second.end > mapped.size)
    {
        g_last_lookup_status = lookup_not_found;
        return nullptr;
    }

    const std::size_t block_size = it->second.end - it->second.start;
    char* buffer = static_cast<char*>(std::malloc(block_size + 1));
    if (buffer == nullptr)
    {
        g_last_lookup_status = lookup_error;
        return nullptr;
    }

    std::memcpy(buffer, mapped.data + it->second.start, block_size);
    buffer[block_size] = '\0';
    g_last_lookup_status = lookup_ok;
    return buffer;
}

APT_DAT_EXPORT const char* apt_dat_get_airport_block(const char* icao)
{
    return get_airport_block(icao, false);
}

APT_DAT_EXPORT const char* apt_dat_get_fallback_block(const char* icao)
{
    return get_airport_block(icao, true);
}

APT_DAT_EXPORT int apt_dat_get_last_lookup_status(void)
{
    return g_last_lookup_status;
}

APT_DAT_EXPORT void apt_dat_invalidate(void)
{
    stop_worker_and_reset();
}

APT_DAT_EXPORT void apt_dat_free_string(const char* ptr)
{
    std::free(const_cast<char*>(ptr));
}
