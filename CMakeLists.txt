cmake_minimum_required(VERSION 3.15)
project(GoyBot)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_SOURCE_DIR}/bin")
foreach(OUTPUTCONFIG ${CMAKE_CONFIGURATION_TYPES})
    string(TOUPPER ${OUTPUTCONFIG} OUTPUTCONFIG)
    set(CMAKE_RUNTIME_OUTPUT_DIRECTORY_${OUTPUTCONFIG} "${CMAKE_SOURCE_DIR}/bin")
endforeach()

include(FetchContent)
FetchContent_Declare(
    json
    URL https://github.com/nlohmann/json/releases/download/v3.11.3/json.tar.xz
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
FetchContent_MakeAvailable(json)

set(OpenCV_DIR "C:/opencv/install" CACHE PATH "" FORCE)
set(dpp_DIR "C:/dpp/install/lib/cmake/dpp" CACHE PATH "" FORCE)

find_package(OpenCV REQUIRED PATHS "C:/opencv/install")
find_package(dpp REQUIRED PATHS "C:/dpp/install/lib/cmake/dpp" "C:/dpp/install/cmake" "C:/dpp/install/dpp/cmake")
find_package(Threads REQUIRED)

message(STATUS "OpenCV version:  ${OpenCV_VERSION}")
message(STATUS "OpenCV libs:     ${OpenCV_LIBS}")
message(STATUS "OpenCV includes: ${OpenCV_INCLUDE_DIRS}")
message(STATUS "DPP version:     ${dpp_VERSION}")

file(GLOB_RECURSE SRC_FILES CONFIGURE_DEPENDS src/*.cpp)
file(GLOB_RECURSE HDR_FILES CONFIGURE_DEPENDS include/*.h)

list(FILTER SRC_FILES EXCLUDE REGEX "${CMAKE_CURRENT_SOURCE_DIR}/(build|out|cmake-build)/.*")
list(FILTER HDR_FILES EXCLUDE REGEX "${CMAKE_CURRENT_SOURCE_DIR}/(build|out|cmake-build)/.*")

add_executable(GoyBot
    ${SRC_FILES}
    ${HDR_FILES}
    main.cpp
    "include/screen/capture.h")

set(BUILD_MODE "Debug" CACHE STRING "")
set_property(CACHE BUILD_MODE PROPERTY STRINGS Debug Release RelWithDebInfo MinSizeRel SoftBuild HardBuild DevBuild Profile)

set(VALID_MODES Debug Release RelWithDebInfo MinSizeRel SoftBuild HardBuild DevBuild Profile)
if(NOT BUILD_MODE IN_LIST VALID_MODES)
    message(FATAL_ERROR "Invalid BUILD_MODE '${BUILD_MODE}'. Valid: ${VALID_MODES}")
endif()

target_compile_options(GoyBot PRIVATE
    /W4
    /MP
    /EHsc
)

if(BUILD_MODE STREQUAL "Debug")
    message(STATUS "Build mode: Debug")
    target_compile_options(GoyBot PRIVATE /WX /Od /Zi /RTC1)
    target_compile_definitions(GoyBot PRIVATE DEBUG_BUILD)

elseif(BUILD_MODE STREQUAL "Release")
    message(STATUS "Build mode: Release")
    target_compile_options(GoyBot PRIVATE /O2 /GL /Oi)
    target_compile_definitions(GoyBot PRIVATE RELEASE_BUILD)
    target_link_options(GoyBot PRIVATE /LTCG)

elseif(BUILD_MODE STREQUAL "RelWithDebInfo")
    message(STATUS "Build mode: RelWithDebInfo")
    target_compile_options(GoyBot PRIVATE /O2 /Zi /Oi /GF)
    target_compile_definitions(GoyBot PRIVATE RELEASE_BUILD DEBUG_INFO)
    target_link_options(GoyBot PRIVATE /LTCG)

elseif(BUILD_MODE STREQUAL "SoftBuild")
    message(STATUS "Build mode: SoftBuild")
    target_compile_options(GoyBot PRIVATE /Od /Zi /W1)
    target_compile_definitions(GoyBot PRIVATE SOFT_BUILD)

elseif(BUILD_MODE STREQUAL "HardBuild")
    message(STATUS "Build mode: HardBuild")
    target_compile_options(GoyBot PRIVATE /O2 /GL /Oi /Ob3 /GF)
    target_compile_definitions(GoyBot PRIVATE HARD_BUILD)
    target_link_options(GoyBot PRIVATE /LTCG /OPT:REF /OPT:ICF)

elseif(BUILD_MODE STREQUAL "DevBuild")
    message(STATUS "Build mode: DevBuild")
    target_compile_options(GoyBot PRIVATE /Od /Zi)
    target_compile_definitions(GoyBot PRIVATE DEV_BUILD)

elseif(BUILD_MODE STREQUAL "Profile")
    message(STATUS "Build mode: Profile")
    target_compile_options(GoyBot PRIVATE /O2 /Zi)
    target_compile_definitions(GoyBot PRIVATE PROFILE_BUILD)
endif()

if(WIN32)
    message(STATUS "Windows system found")
    target_link_libraries(GoyBot PRIVATE
        Threads::Threads
        nlohmann_json::nlohmann_json
        ${OpenCV_LIBS}
        dpp::dpp
        User32
        Winmm
        Dbghelp
        ole32
        xaudio2
    )
elseif(UNIX)
    message(STATUS "UNIX system found")
    target_link_libraries(GoyBot PRIVATE
        Threads::Threads
        nlohmann_json::nlohmann_json
        ${OpenCV_LIBS}
        dpp::dpp
    )
else()
    message(WARNING "Unsupported system, things may not work properly")
endif()

target_include_directories(GoyBot PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/include"
    "${OpenCV_INCLUDE_DIRS}"
)

message(STATUS "CMake configuration complete")