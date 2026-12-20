cmake_minimum_required(VERSION 3.22.1)

project(llama_jni)

# Set C++17
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Android 15 16KB page size compliance
set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -Wl,-z,max-page-size=16384")
set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -Wl,-z,max-page-size=16384")

# ARM64 optimizations: do not lock -march here so GGML_CPU_ALL_VARIANTS can
# build tuned targets (dotprod, fp16, i8mm, sve2, sme) selected at runtime.
# Override RelWithDebInfo/Debug flags cleanly so -O3 -DNDEBUG wins everywhere.
if(ANDROID_ABI STREQUAL "arm64-v8a")
    foreach(cfg "" "_RELEASE" "_RELWITHDEBINFO" "_DEBUG")
        if(DEFINED CMAKE_C_FLAGS${cfg})
            string(REPLACE "-O2" "-O3" CMAKE_C_FLAGS${cfg} "${CMAKE_C_FLAGS${cfg}}")
            string(REPLACE "-O0" "-O3" CMAKE_C_FLAGS${cfg} "${CMAKE_C_FLAGS${cfg}}")
        endif()
        if(DEFINED CMAKE_CXX_FLAGS${cfg})
            string(REPLACE "-O2" "-O3" CMAKE_CXX_FLAGS${cfg} "${CMAKE_CXX_FLAGS${cfg}}")
            string(REPLACE "-O0" "-O3" CMAKE_CXX_FLAGS${cfg} "${CMAKE_CXX_FLAGS${cfg}}")
        endif()
    endforeach()
    set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -O3 -DNDEBUG")
    set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -O3 -DNDEBUG")
    add_compile_options(-O3 -DNDEBUG)
endif()

# llama.cpp options
set(GGML_CPU_AARCH64 ON CACHE BOOL "Enable ARM64 support")
set(GGML_CPU_REPACK ON CACHE BOOL "Enable runtime weight repacking")
set(GGML_OPENMP OFF CACHE BOOL "Disable OpenMP so ggml threadpool controls big-core affinity")
set(GGML_BACKEND_DL ON CACHE BOOL "Build dynamically-loaded CPU variants")
set(GGML_CPU_ALL_VARIANTS ON CACHE BOOL "Build all ARM64 CPU feature variants")
set(GGML_CPU_KLEIDIAI OFF CACHE BOOL "Keep offline build without FetchContent")
set(GGML_VULKAN OFF CACHE BOOL "Enable Vulkan GPU backend")
set(GGML_STATIC OFF CACHE BOOL "Build as shared library")
set(BUILD_SHARED_LIBS ON CACHE BOOL "Build shared libraries")

# Disable unused features
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "Disable tests")
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "Disable examples")
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "Disable server")

# Add llama.cpp
add_subdirectory(src/main/cpp/llama.cpp)

# JNI wrapper library - simplified without common library
add_library(llama_jni SHARED
    src/main/cpp/jni_wrapper.cpp
)

find_library(VULKAN_LIB vulkan)

target_link_libraries(llama_jni
    llama
    android
    log
    dl
    ${VULKAN_LIB}
)

target_include_directories(llama_jni PRIVATE
    src/main/cpp/llama.cpp/include
    src/main/cpp/llama.cpp/ggml/include
)
