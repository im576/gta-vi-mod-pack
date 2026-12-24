cmake_minimum_required(VERSION 3.24)
project(__MOD_STEM___native LANGUAGES CXX)

# modkit configures this with MinGW-w64 and the VISE SDK on CMAKE_PREFIX_PATH.
find_package(VISE 0.1 CONFIG REQUIRED)

add_library(__MOD_STEM__ MODULE plugin.cpp)
target_link_libraries(__MOD_STEM__ PRIVATE vise::sdk_cpp)
target_compile_features(__MOD_STEM__ PRIVATE cxx_std_20)
set_target_properties(__MOD_STEM__ PROPERTIES PREFIX "" SUFFIX ".asi")
