cmake_minimum_required(VERSION 3.16)
project(radarsim_cpp VERSION 0.1.0 LANGUAGES CXX)

# RadarSim C++ port: the radar side (waveform design, signal processor, tracker, scheduler,
# controller) checked block by block against golden vectors exported from MATLAB.
#   cmake -S cpp -B build -G Ninja && cmake --build build && ctest --test-dir build
# See docs/cpp_port.md.

option(RADARSIM_SINGLE "Single precision signal processing (embedded targets)" OFF)
option(RADARSIM_BUILD_TESTS "Build the GoogleTest suite (fetches GoogleTest if not installed)" ON)
set(RADARSIM_GOLDEN_DIR "${CMAKE_CURRENT_SOURCE_DIR}/test/golden/campus" CACHE PATH
    "Golden vectors from tools/export_golden.m")

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

add_library(radarsim
    src/cfar.cpp
    src/config.cpp
    src/controller.cpp
    src/fft.cpp
    src/frontend.cpp
    src/npy.cpp
    src/scheduler.cpp
    src/signal_processor.cpp
    src/tracker.cpp
    src/waveform.cpp)
target_include_directories(radarsim PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
if(RADARSIM_SINGLE)
    target_compile_definitions(radarsim PUBLIC RADARSIM_SINGLE)
endif()
if(MSVC)
    target_compile_options(radarsim PRIVATE /W4)
else()
    target_compile_options(radarsim PRIVATE -Wall -Wextra -Wpedantic -Wshadow)
endif()

# MinGW: link the C++ runtime statically, so another toolchain's libstdc++ DLL on the PATH
# (Git for Windows ships one) cannot be picked up at run time
if(MINGW)
    set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -static")
endif()

add_executable(radarsim_replay apps/radarsim_replay.cpp)
target_link_libraries(radarsim_replay PRIVATE radarsim)

if(RADARSIM_BUILD_TESTS)
    enable_testing()
    find_package(GTest QUIET)
    if(NOT GTest_FOUND)
        include(FetchContent)
        FetchContent_Declare(googletest
            URL https://github.com/google/googletest/archive/refs/tags/v1.14.0.zip
            DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
        set(gtest_force_shared_crt ON CACHE BOOL "" FORCE)
        set(INSTALL_GTEST OFF CACHE BOOL "" FORCE)
        FetchContent_MakeAvailable(googletest)
    endif()
    add_executable(radarsim_tests
        test/test_config.cpp
        test/test_fft.cpp
        test/test_waveform.cpp
        test/test_signal_processor.cpp
        test/test_tracker.cpp)
    target_link_libraries(radarsim_tests PRIVATE radarsim GTest::gtest_main)
    target_compile_definitions(radarsim_tests PRIVATE RADARSIM_GOLDEN_DIR="${RADARSIM_GOLDEN_DIR}")
    include(GoogleTest)
    gtest_discover_tests(radarsim_tests DISCOVERY_TIMEOUT 60)
endif()
