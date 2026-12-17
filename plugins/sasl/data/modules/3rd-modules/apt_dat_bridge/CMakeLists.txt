cmake_minimum_required(VERSION 3.20)

project(apt_dat_bridge LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Threads REQUIRED)

add_library(apt_dat_bridge SHARED
    apt_dat_bridge.cpp
)

target_link_libraries(apt_dat_bridge PRIVATE Threads::Threads)

if(MSVC)
    target_compile_options(apt_dat_bridge PRIVATE /EHsc /utf-8)
else()
    target_compile_options(apt_dat_bridge PRIVATE -fPIC -pthread)
endif()

set_target_properties(apt_dat_bridge PROPERTIES
    PREFIX ""
    LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)

foreach(cfg DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
    set_target_properties(apt_dat_bridge PROPERTIES
        LIBRARY_OUTPUT_DIRECTORY_${cfg} "${CMAKE_CURRENT_SOURCE_DIR}"
        RUNTIME_OUTPUT_DIRECTORY_${cfg} "${CMAKE_CURRENT_SOURCE_DIR}"
    )
endforeach()

if(WIN32)
    set_target_properties(apt_dat_bridge PROPERTIES
        OUTPUT_NAME "win64"
    )
elseif(APPLE)
    set_target_properties(apt_dat_bridge PROPERTIES
        OUTPUT_NAME "mac"
        SUFFIX ".dylib"
    )
else()
    set_target_properties(apt_dat_bridge PROPERTIES
        OUTPUT_NAME "lin64"
        SUFFIX ".so"
    )
endif()
