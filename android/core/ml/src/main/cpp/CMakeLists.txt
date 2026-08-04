cmake_minimum_required(VERSION 3.31.6)
project(animekit_pdq LANGUAGES CXX)

set(PDQ_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../../../../../ios/ThirdParty/PDQ")

add_library(
    animekit_pdq
    SHARED
    pdq_jni.cpp
    "${PDQ_ROOT}/pdq/cpp/downscaling/downscaling.cpp"
    "${PDQ_ROOT}/pdq/cpp/hashing/torben.cpp"
    "${PDQ_ROOT}/pdq/cpp/hashing/pdqhashing.cpp"
)

target_include_directories(animekit_pdq PRIVATE "${PDQ_ROOT}")
target_compile_features(animekit_pdq PRIVATE cxx_std_17)
target_compile_options(animekit_pdq PRIVATE -Wall -Wextra -Werror)
