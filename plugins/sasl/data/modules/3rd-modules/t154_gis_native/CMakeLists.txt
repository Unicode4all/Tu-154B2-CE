cmake_minimum_required(VERSION 3.21)

set(VCPKG_APPLOCAL_DEPS OFF CACHE BOOL "Use explicit vendor/win64 DLL deployment" FORCE)

project(t154_gis_native LANGUAGES CXX)

set(T154_GIS_NATIVE_OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}" CACHE PATH "Directory for the built t154_gis_native runtime")
set(T154_GIS_NATIVE_VENDOR_DIR "${CMAKE_CURRENT_SOURCE_DIR}/vendor/win64" CACHE PATH "Directory for copied Windows runtime dependencies")

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Threads REQUIRED)
find_package(GDAL REQUIRED)
find_package(GEOS CONFIG REQUIRED)

add_library(t154_gis_native SHARED
    src/api.cpp
    src/pavement_worker.cpp
    src/async_jobs.cpp
    src/feature_query.cpp
    src/gdal_loader.cpp
    src/geometry_utils.cpp
    src/geos_utils.cpp
    src/navaid_index.cpp
    src/projection.cpp
    src/projected_cache.cpp
    src/registry.cpp
)

target_include_directories(t154_gis_native PRIVATE include)
target_link_libraries(t154_gis_native PRIVATE Threads::Threads)

target_compile_definitions(t154_gis_native PRIVATE NOMINMAX)

if(TARGET GDAL::GDAL)
    target_link_libraries(t154_gis_native PRIVATE GDAL::GDAL)
else()
    target_include_directories(t154_gis_native PRIVATE ${GDAL_INCLUDE_DIRS})
    target_link_libraries(t154_gis_native PRIVATE ${GDAL_LIBRARIES})
endif()

if(TARGET GEOS::geos_c)
    target_link_libraries(t154_gis_native PRIVATE GEOS::geos_c)
elseif(TARGET geos_c)
    target_link_libraries(t154_gis_native PRIVATE geos_c)
elseif(TARGET GEOS::GEOS)
    target_link_libraries(t154_gis_native PRIVATE GEOS::GEOS)
else()
    message(FATAL_ERROR "GEOS C API target was not found")
endif()

if(MSVC)
    target_compile_options(t154_gis_native PRIVATE /EHsc /utf-8)
else()
    target_compile_options(t154_gis_native PRIVATE -fPIC)
endif()

set_target_properties(t154_gis_native PROPERTIES
    PREFIX ""
    LIBRARY_OUTPUT_DIRECTORY "${T154_GIS_NATIVE_OUTPUT_DIR}"
    RUNTIME_OUTPUT_DIRECTORY "${T154_GIS_NATIVE_OUTPUT_DIR}"
)

foreach(cfg DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
    set_target_properties(t154_gis_native PROPERTIES
        LIBRARY_OUTPUT_DIRECTORY_${cfg} "${T154_GIS_NATIVE_OUTPUT_DIR}"
        RUNTIME_OUTPUT_DIRECTORY_${cfg} "${T154_GIS_NATIVE_OUTPUT_DIR}"
    )
endforeach()

if(WIN32)
    set_target_properties(t154_gis_native PROPERTIES
        OUTPUT_NAME "win64"
    )
    set(T154_GIS_VENDOR_DLLS "$<TARGET_RUNTIME_DLLS:t154_gis_native>")
    if(DEFINED VCPKG_INSTALLED_DIR AND DEFINED VCPKG_TARGET_TRIPLET)
        file(GLOB T154_GIS_VCPKG_DLLS
            "${VCPKG_INSTALLED_DIR}/${VCPKG_TARGET_TRIPLET}/bin/*.dll"
        )
        list(APPEND T154_GIS_VENDOR_DLLS ${T154_GIS_VCPKG_DLLS})
    endif()
    add_custom_command(TARGET t154_gis_native POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory "${T154_GIS_NATIVE_VENDOR_DIR}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different ${T154_GIS_VENDOR_DLLS} "${T154_GIS_NATIVE_VENDOR_DIR}"
        COMMAND_EXPAND_LISTS
    )
elseif(APPLE)
    set_target_properties(t154_gis_native PROPERTIES
        OUTPUT_NAME "mac"
        SUFFIX ".dylib"
    )
else()
    set_target_properties(t154_gis_native PROPERTIES
        OUTPUT_NAME "lin64"
        SUFFIX ".so"
    )
endif()

option(T154_GIS_NATIVE_BUILD_TESTS "Build t154_gis_native smoke tests" OFF)
if(T154_GIS_NATIVE_BUILD_TESTS)
    add_executable(t154_gis_native_smoke tests/t154_gis_native_smoke.cpp)
    target_include_directories(t154_gis_native_smoke PRIVATE include)
    target_link_libraries(t154_gis_native_smoke PRIVATE t154_gis_native)
endif()
