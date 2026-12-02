cmake_minimum_required(VERSION 3.22.1)
project(lyrebird_engine LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Self-contained calibration and galaxy layout headers from sha5b/M5Stack-Lyrebird
set(UPSTREAM_INCLUDE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/upstream")

add_library(lyrebird_engine SHARED
    lyrebird_core.cpp
    audio_engine.cpp
    lyrebird_ffi.cpp
)

target_include_directories(lyrebird_engine PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${UPSTREAM_INCLUDE_DIR}"
)

target_compile_options(lyrebird_engine PRIVATE
    -O3
    -Wall
    -Wno-unused-const-variable
)

find_library(log-lib log)
find_library(aaudio-lib aaudio)

target_link_libraries(lyrebird_engine
    ${log-lib}
    ${aaudio-lib}
    m
)
