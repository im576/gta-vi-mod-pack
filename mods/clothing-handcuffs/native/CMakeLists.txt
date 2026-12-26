cmake_minimum_required(VERSION 3.24)
project(clothing_handcuffs_native LANGUAGES CXX)

# modkit configures this with MinGW-w64 and the VISE SDK on CMAKE_PREFIX_PATH.
find_package(VISE 0.1 CONFIG REQUIRED)

add_library(clothing_handcuffs MODULE plugin.cpp)
target_link_libraries(clothing_handcuffs PRIVATE vise::sdk_cpp)
target_compile_features(clothing_handcuffs PRIVATE cxx_std_20)
set_target_properties(clothing_handcuffs PROPERTIES PREFIX "" SUFFIX ".asi")
