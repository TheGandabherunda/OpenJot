#include <jni.h>
#include <string>
#include <vector>
#include <atomic>
#include <algorithm>
#include <chrono>
#include <fstream>
#include <mutex>
#include <ctime>
#include <cstring>
#include <cstdio>
#include <dlfcn.h>
#include <unistd.h>
#include <sys/stat.h>
#include <android/log.h>
#include "llama.cpp/include/llama.h"
#include "llama.cpp/ggml/include/ggml-backend.h"
#include "llama.cpp/ggml/include/ggml-cpu.h"
#include <vulkan/vulkan.h>


#define LOG_TAG "LlamaJNI"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

static llama_model* g_model = nullptr;
static llama_context* g_ctx = nullptr;
static const llama_vocab* g_vocab = nullptr;
static llama_sampler* g_sampler = nullptr;
static ggml_threadpool* g_threadpool = nullptr;
static ggml_threadpool* g_threadpool_batch = nullptr;
static std::atomic<bool> g_stop_flag{false};
static int g_n_past = 0;  // Track the number of tokens already in KV cache
static std::vector<llama_token> g_cached_tokens;
static std::string g_backend_dir;
static std::once_flag g_backend_once;
static std::mutex g_llama_mutex;

typedef struct ggml_threadpool* (*ggml_threadpool_new_fn_t)(struct ggml_threadpool_params*);
typedef void (*ggml_threadpool_free_fn_t)(struct ggml_threadpool*);

static bool llama_abort_cb(void* /* user_data */) {
    return g_stop_flag.load(std::memory_order_relaxed);
}

static void android_llama_log_cb(ggml_log_level level, const char* text, void* /* user_data */) {
    if (!text) return;
    if (level == GGML_LOG_LEVEL_ERROR) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", text);
    } else if (level == GGML_LOG_LEVEL_WARN ||
               (level == GGML_LOG_LEVEL_INFO &&
                (std::strstr(text, "load_backend") != nullptr ||
                 std::strstr(text, "repack") != nullptr ||
                 std::strstr(text, "buffer size") != nullptr ||
                 std::strstr(text, "n_ctx") != nullptr))) {
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "%s", text);
    }
}

static uint64_t readMemAvailableBytes() {
    std::ifstream in("/proc/meminfo");
    std::string key;
    uint64_t kb = 0;
    std::string unit;
    while (in >> key >> kb >> unit) {
        if (key == "MemAvailable:") {
            return kb * 1024ULL;
        }
    }
    return 0;
}

static uint64_t getFileSizeBytes(const char* path) {
    struct stat st{};
    if (path && stat(path, &st) == 0 && st.st_size > 0) {
        return static_cast<uint64_t>(st.st_size);
    }
    return 0;
}

static std::vector<int> detectFastCpuCores() {
    struct CoreFreq {
        int cpu;
        long max_khz;
    };
    std::vector<CoreFreq> cores;
    long min_khz = -1;
    long max_khz = -1;
    const int limit = std::min(GGML_MAX_N_THREADS, 32);
    for (int i = 0; i < limit; i++) {
        char path[128];
        std::snprintf(path, sizeof(path),
                      "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_max_freq", i);
        std::ifstream f(path);
        long freq = 0;
        if (f >> freq && freq > 0) {
            cores.push_back({i, freq});
            if (min_khz < 0 || freq < min_khz) min_khz = freq;
            if (freq > max_khz) max_khz = freq;
        }
    }
    std::vector<int> fast;
    if (max_khz > min_khz && min_khz > 0) {
        for (const auto& c : cores) {
            if (c.max_khz > min_khz) {
                fast.push_back(c.cpu);
            }
        }
    }
    LOGI("CPU topology: total=%zu fast=%zu min_khz=%ld max_khz=%ld",
         cores.size(), fast.size(), min_khz, max_khz);
    return fast;
}

static void controlThreadpoolLocked(bool resume) {
    ggml_backend_dev_t cpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU);
    ggml_backend_reg_t cpu_reg = cpu_dev ? ggml_backend_dev_backend_reg(cpu_dev) : nullptr;
    if (!cpu_reg) return;
    typedef void (*tp_ctl_fn_t)(struct ggml_threadpool*);
    auto fn = reinterpret_cast<tp_ctl_fn_t>(
        ggml_backend_reg_get_proc_address(
            cpu_reg,
            resume ? "ggml_threadpool_resume" : "ggml_threadpool_pause"));
    if (!fn) return;
    if (g_threadpool) fn(g_threadpool);
    if (g_threadpool_batch && g_threadpool_batch != g_threadpool) {
        fn(g_threadpool_batch);
    }
}

static void freeThreadpoolsLocked() {
    if (g_ctx) {
        llama_detach_threadpool(g_ctx);
    }
    ggml_backend_dev_t cpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU);
    ggml_backend_reg_t cpu_reg = cpu_dev ? ggml_backend_dev_backend_reg(cpu_dev) : nullptr;
    auto free_fn = cpu_reg
        ? reinterpret_cast<ggml_threadpool_free_fn_t>(
              ggml_backend_reg_get_proc_address(cpu_reg, "ggml_threadpool_free"))
        : nullptr;
    if (free_fn) {
        if (g_threadpool_batch && g_threadpool_batch != g_threadpool) {
            free_fn(g_threadpool_batch);
        }
        if (g_threadpool) {
            free_fn(g_threadpool);
        }
    }
    g_threadpool = nullptr;
    g_threadpool_batch = nullptr;
}

static void ensureBackendsInitialized() {
    std::call_once(g_backend_once, []() {
        llama_log_set(android_llama_log_cb, nullptr);
        if (!g_backend_dir.empty()) {
            LOGI("Loading ggml backends from: %s", g_backend_dir.c_str());
            ggml_backend_load_all_from_path(g_backend_dir.c_str());
        }
        if (ggml_backend_dev_count() == 0) {
            Dl_info info{};
            if (dladdr((void*)&ensureBackendsInitialized, &info) && info.dli_fname) {
                std::string path(info.dli_fname);
                auto slash = path.find_last_of('/');
                if (slash != std::string::npos) {
                    std::string so_dir = path.substr(0, slash);
                    LOGI("Fallback loading ggml backends from: %s", so_dir.c_str());
                    ggml_backend_load_all_from_path(so_dir.c_str());
                }
            }
        }
        if (ggml_backend_dev_count() == 0) {
            ggml_backend_load_all();
        }
        llama_backend_init();
        for (size_t i = 0; i < ggml_backend_dev_count(); i++) {
            ggml_backend_dev_t dev = ggml_backend_dev_get(i);
            LOGI("Registered backend[%zu]: %s (%s)", i,
                 ggml_backend_dev_name(dev),
                 ggml_backend_dev_description(dev));
        }
    });
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeSetBackendDir(
    JNIEnv* env, jobject /* thiz */, jstring dir) {
    if (!dir) return;
    const char* cdir = env->GetStringUTFChars(dir, nullptr);
    if (cdir) {
        g_backend_dir = cdir;
        env->ReleaseStringUTFChars(dir, cdir);
    }
}

// Helper function to validate UTF-8 strings
static bool isValidUTF8(const char* str, size_t len) {
    if (!str) return false;
    
    const unsigned char* bytes = reinterpret_cast<const unsigned char*>(str);
    size_t i = 0;
    
    while (i < len) {
        unsigned char c = bytes[i];
        
        // ASCII character (0xxxxxxx)
        if ((c & 0x80) == 0) {
            i++;
            continue;
        }
        
        // Multi-byte sequence start (110xxxxx, 1110xxxx, or 11110xxx)
        int num_bytes = 0;
        if ((c & 0xE0) == 0xC0) {
            num_bytes = 2; // 110xxxxx
        } else if ((c & 0xF0) == 0xE0) {
            num_bytes = 3; // 1110xxxx
        } else if ((c & 0xF8) == 0xF0) {
            num_bytes = 4; // 11110xxx
        } else {
            // Invalid first byte
            return false;
        }
        
        // Check if we have enough bytes left
        if (i + num_bytes > len) {
            return false;
        }
        
        // Check continuation bytes (10xxxxxx)
        for (int j = 1; j < num_bytes; j++) {
            if ((bytes[i + j] & 0xC0) != 0x80) {
                return false;
            }
        }
        
        // Check for overlong encodings and invalid code points
        if (num_bytes == 2) {
            // Overlong encoding of ASCII character
            if ((c & 0x1E) == 0) return false;
        } else if (num_bytes == 3) {
            // Invalid surrogate halves (U+D800-U+DFFF)
            if (c == 0xED && (bytes[i + 1] & 0x20) == 0x20) return false;
            // Overlong encoding
            if (c == 0xE0 && (bytes[i + 1] & 0x20) == 0) return false;
        } else if (num_bytes == 4) {
            // Out of Unicode range (> U+10FFFF)
            if (c > 0xF4) return false;
            // Overlong encoding
            if (c == 0xF0 && (bytes[i + 1] & 0x30) == 0) return false;
            // Invalid code points (> U+10FFFF)
            if (c == 0xF4 && bytes[i + 1] > 0x8F) return false;
        }
        
        i += num_bytes;
    }
    
    return true;
}

// Helper function to sanitize UTF-8 strings
static std::string sanitizeUTF8(const char* str, size_t len) {
    if (!str || len == 0) return "";
    
    // First try to validate as-is
    if (isValidUTF8(str, len)) {
        return std::string(str, len);
    }
    
    // If invalid, create a sanitized version
    std::string result;
    result.reserve(len);
    
    const unsigned char* bytes = reinterpret_cast<const unsigned char*>(str);
    size_t i = 0;
    
    while (i < len) {
        unsigned char c = bytes[i];
        
        // ASCII character (0xxxxxxx)
        if ((c & 0x80) == 0) {
            result += c;
            i++;
            continue;
        }
        
        // Multi-byte sequence start
        int num_bytes = 0;
        if ((c & 0xE0) == 0xC0) {
            num_bytes = 2;
        } else if ((c & 0xF0) == 0xE0) {
            num_bytes = 3;
        } else if ((c & 0xF8) == 0xF0) {
            num_bytes = 4;
        } else {
            // Invalid first byte, replace with replacement character
            result += "\xEF\xBF\xBD"; // 
            i++;
            continue;
        }
        
        // Check if we have enough bytes left
        if (i + num_bytes > len) {
            result += "\xEF\xBF\xBD"; // 
            break;
        }
        
        // Extract the sequence
        std::string seq(reinterpret_cast<const char*>(bytes + i), num_bytes);
        
        // Validate the sequence
        if (isValidUTF8(seq.c_str(), num_bytes)) {
            result += seq;
        } else {
            // Invalid sequence, replace with replacement character
            result += "\xEF\xBF\xBD"; // 
        }
        
        i += num_bytes;
    }
    
    return result;
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeDetectGpu(
        JNIEnv* env, jobject /* this */, jlongArray outStats) {

    // Zero out output array as safe default (-1 = unknown)
    jlong defaults[2] = {-1L, -1L};
    env->SetLongArrayRegion(outStats, 0, 2, defaults);

    // Minimal instance — no extensions, no validation layers (crash risk on some devices)
    VkApplicationInfo appInfo{};
    appInfo.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    appInfo.apiVersion = VK_API_VERSION_1_0;

    VkInstanceCreateInfo createInfo{};
    createInfo.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    createInfo.pApplicationInfo = &appInfo;
    createInfo.enabledExtensionCount = 0;
    createInfo.ppEnabledExtensionNames = nullptr;
    createInfo.enabledLayerCount = 0;
    createInfo.ppEnabledLayerNames = nullptr;

    VkInstance instance = VK_NULL_HANDLE;
    if (vkCreateInstance(&createInfo, nullptr, &instance) != VK_SUCCESS) {
        LOGI("nativeDetectGpu: vkCreateInstance failed — no Vulkan");
        return nullptr;
    }

    // Enumerate physical devices
    uint32_t deviceCount = 0;
    vkEnumeratePhysicalDevices(instance, &deviceCount, nullptr);
    if (deviceCount == 0) {
        LOGI("nativeDetectGpu: no physical devices found");
        vkDestroyInstance(instance, nullptr);
        return nullptr;
    }

    std::vector<VkPhysicalDevice> devices(deviceCount);
    vkEnumeratePhysicalDevices(instance, &deviceCount, devices.data());

    // Select device with the largest device-local memory heap
    VkPhysicalDevice bestDevice = VK_NULL_HANDLE;
    VkDeviceSize bestHeapSize = 0;

    for (auto& dev : devices) {
        VkPhysicalDeviceMemoryProperties memProps{};
        vkGetPhysicalDeviceMemoryProperties(dev, &memProps);
        for (uint32_t i = 0; i < memProps.memoryHeapCount; i++) {
            if ((memProps.memoryHeaps[i].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) &&
                memProps.memoryHeaps[i].size > bestHeapSize) {
                bestHeapSize = memProps.memoryHeaps[i].size;
                bestDevice = dev;
            }
        }
    }

    if (bestDevice == VK_NULL_HANDLE) {
        LOGI("nativeDetectGpu: no device-local memory found");
        vkDestroyInstance(instance, nullptr);
        return nullptr;
    }

    // Check for compute queue support
    uint32_t queueFamilyCount = 0;
    vkGetPhysicalDeviceQueueFamilyProperties(bestDevice, &queueFamilyCount, nullptr);
    std::vector<VkQueueFamilyProperties> queueFamilies(queueFamilyCount);
    vkGetPhysicalDeviceQueueFamilyProperties(bestDevice, &queueFamilyCount, queueFamilies.data());

    bool hasComputeQueue = false;
    for (auto& qf : queueFamilies) {
        if (qf.queueFlags & VK_QUEUE_COMPUTE_BIT) {
            hasComputeQueue = true;
            break;
        }
    }

    if (!hasComputeQueue) {
        LOGI("nativeDetectGpu: no compute queue — GPU not usable for inference");
        vkDestroyInstance(instance, nullptr);
        return nullptr;
    }

    // Read device properties
    VkPhysicalDeviceProperties props{};
    vkGetPhysicalDeviceProperties(bestDevice, &props);

    // Populate outStats
    jlong stats[2];
    stats[0] = static_cast<jlong>(props.apiVersion);
    stats[1] = static_cast<jlong>(bestHeapSize);
    env->SetLongArrayRegion(outStats, 0, 2, stats);

    LOGI("nativeDetectGpu: GPU='%s' apiVersion=%u heapSize=%llu hasCompute=%d",
         props.deviceName,
         props.apiVersion,
         (unsigned long long)bestHeapSize,
         hasComputeQueue ? 1 : 0);

    vkDestroyInstance(instance, nullptr);
    return env->NewStringUTF(props.deviceName);
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeLoadModel(
    JNIEnv* env, jobject thiz,
    jstring path, jlong n_threads, jlong ctx_size, jlong n_gpu_layers,
    jobject progress_callback) {
    
    std::lock_guard<std::mutex> lock(g_llama_mutex);
    ensureBackendsInitialized();

    freeThreadpoolsLocked();
    if (g_sampler) {
        llama_sampler_free(g_sampler);
        g_sampler = nullptr;
    }
    if (g_ctx) {
        llama_free(g_ctx);
        g_ctx = nullptr;
    }
    if (g_model) {
        llama_model_free(g_model);
        g_model = nullptr;
    }
    g_vocab = nullptr;
    g_n_past = 0;
    g_cached_tokens.clear();

    const char* model_path = env->GetStringUTFChars(path, nullptr);
    const uint64_t model_bytes = getFileSizeBytes(model_path);
    const uint64_t avail_bytes = readMemAvailableBytes();
    const uint64_t headroom_bytes = 768ULL * 1024ULL * 1024ULL;
    // Repack (ggml_gemm_q4_K_8x8 i8mm kernel) speeds up prompt prefill 4x-6x;
    // keep a 768 MB buffer covering GGML compute buffers (~520 MB) and KV cache
    // so medium models never trigger Android ZRAM swap thrashing.
    const bool allow_repack = (model_bytes > 0 && avail_bytes > model_bytes + headroom_bytes);
    LOGI("Loading model: %s (size=%lluMB, avail=%lluMB, repack=%d)",
         model_path,
         (unsigned long long)(model_bytes / (1024ULL * 1024ULL)),
         (unsigned long long)(avail_bytes / (1024ULL * 1024ULL)),
         allow_repack ? 1 : 0);

    const auto load_t0 = std::chrono::steady_clock::now();
    llama_model_params model_params = llama_model_default_params();
    model_params.n_gpu_layers = static_cast<int32_t>(n_gpu_layers);
    model_params.use_mmap = true;
    model_params.use_extra_bufts = allow_repack;
    
    // Load model
    g_model = llama_model_load_from_file(model_path, model_params);
    env->ReleaseStringUTFChars(path, model_path);
    
    if (!g_model) {
        LOGE("Failed to load model");
        jclass exception = env->FindClass("java/lang/RuntimeException");
        env->ThrowNew(exception, "Failed to load model");
        return;
    }

    const std::vector<int> all_fast = detectFastCpuCores();
    // On asymmetric 4-3-1 / 4-2-2 SoCs (e.g. LITTLE + Gold + Prime X-core),
    // sustained multi-second decode on the single highest-clock Prime core
    // spikes CPU temperature >85C. Prefer the Gold tier when >= 2 mid-fast
    // cores exist, falling back to all_fast on symmetric 2+6 chips.
    std::vector<int> cool_fast;
    {
        long top_khz = -1;
        for (int cpu : all_fast) {
            char path[128];
            std::snprintf(path, sizeof(path),
                          "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_max_freq", cpu);
            std::ifstream f(path);
            long freq = 0;
            if ((f >> freq) && freq > top_khz) top_khz = freq;
        }
        for (int cpu : all_fast) {
            char path[128];
            std::snprintf(path, sizeof(path),
                          "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_max_freq", cpu);
            std::ifstream f(path);
            long freq = 0;
            if ((f >> freq) && freq > 0 && freq < top_khz) {
                cool_fast.push_back(cpu);
            }
        }
    }
    const std::vector<int>& decode_cores =
        (cool_fast.size() >= 2) ? cool_fast : all_fast;

    long online_cores = sysconf(_SC_NPROCESSORS_ONLN);
    int32_t decode_threads = static_cast<int32_t>(std::max<long>(1, n_threads));
    int32_t batch_threads = decode_threads;
    if (decode_cores.size() >= 2) {
        decode_threads = std::min<int32_t>(
            std::max<int32_t>(2, decode_threads),
            static_cast<int32_t>(decode_cores.size()));
        batch_threads = decode_threads;
    } else if (online_cores > decode_threads) {
        batch_threads = static_cast<int32_t>(std::min<long>(4, online_cores));
    }

    llama_context_params ctx_params = llama_context_default_params();
    ctx_params.n_ctx = static_cast<uint32_t>(ctx_size);
    ctx_params.n_batch = 512;
    ctx_params.n_ubatch = 512;
    ctx_params.n_threads = decode_threads;
    ctx_params.n_threads_batch = batch_threads;
    ctx_params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED;
    ctx_params.type_k = GGML_TYPE_Q8_0;
    ctx_params.type_v = GGML_TYPE_Q8_0;
    ctx_params.no_perf = true;
    ctx_params.abort_callback = llama_abort_cb;
    ctx_params.abort_callback_data = nullptr;

    g_ctx = llama_init_from_model(g_model, ctx_params);
    if (!g_ctx) {
        LOGI("Retrying context init without Q8_0 KV / forced FlashAttention");
        ctx_params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;
        ctx_params.type_k = GGML_TYPE_F16;
        ctx_params.type_v = GGML_TYPE_F16;
        g_ctx = llama_init_from_model(g_model, ctx_params);
    }
    if (!g_ctx) {
        llama_model_free(g_model);
        g_model = nullptr;
        jclass exception = env->FindClass("java/lang/RuntimeException");
        env->ThrowNew(exception, "Failed to create context");
        return;
    }

    // Attach core-pinned threadpool tuned for mobile thermals: keep worker
    // threads paused between turns, use NORMAL scheduler priority so Android
    // EAS/thermal DVFS regulates clocks cleanly, and keep poll low (2) to
    // avoid tight busy-spin heating at barriers.
    ggml_backend_dev_t cpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU);
    ggml_backend_reg_t cpu_reg = cpu_dev ? ggml_backend_dev_backend_reg(cpu_dev) : nullptr;
    auto new_tp_fn = cpu_reg
        ? reinterpret_cast<ggml_threadpool_new_fn_t>(
              ggml_backend_reg_get_proc_address(cpu_reg, "ggml_threadpool_new"))
        : nullptr;
    if (new_tp_fn) {
        struct ggml_threadpool_params tpp{};
        if (decode_cores.size() >= 2) {
            for (int cpu : decode_cores) {
                if (cpu >= 0 && cpu < GGML_MAX_N_THREADS) {
                    tpp.cpumask[cpu] = true;
                }
            }
            tpp.strict_cpu = true;
        }
        tpp.n_threads = decode_threads;
        tpp.prio = GGML_SCHED_PRIO_NORMAL;
        tpp.poll = 2;
        tpp.paused = true;
        g_threadpool = new_tp_fn(&tpp);

        if (batch_threads != decode_threads) {
            tpp.n_threads = batch_threads;
            g_threadpool_batch = new_tp_fn(&tpp);
        } else {
            g_threadpool_batch = g_threadpool;
        }
        if (g_threadpool) {
            llama_attach_threadpool(g_ctx, g_threadpool, g_threadpool_batch);
        }
    }

    const auto load_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - load_t0).count();

    // Get vocab for tokenization
    g_vocab = llama_model_get_vocab(g_model);
    LOGI("Vocab initialized: %p (decode_threads=%d, batch_threads=%d, pinned=%s, load=%lldms)",
         (void*)g_vocab, decode_threads, batch_threads,
         (g_threadpool && decode_cores.size() >= 2) ? "gold-cores" : "default",
         (long long)load_ms);
    
    if (!g_vocab) {
        llama_free(g_ctx);
        llama_model_free(g_model);
        g_ctx = nullptr;
        g_model = nullptr;
        jclass exception = env->FindClass("java/lang/RuntimeException");
        env->ThrowNew(exception, "Failed to get vocab from model");
        return;
    }
    
    // Reset KV cache position counter for new model
    g_n_past = 0;
    g_cached_tokens.clear();

    // Report progress completion
    if (progress_callback) {
        jclass callbackClass = env->GetObjectClass(progress_callback);
        jmethodID invokeMethod = env->GetMethodID(callbackClass, "invoke", "(Ljava/lang/Object;)Ljava/lang/Object;");
        
        // Create Double object for 1.0
        jclass doubleClass = env->FindClass("java/lang/Double");
        jmethodID doubleConstructor = env->GetMethodID(doubleClass, "<init>", "(D)V");
        jobject doubleObj = env->NewObject(doubleClass, doubleConstructor, 1.0);
        
        env->CallObjectMethod(progress_callback, invokeMethod, doubleObj);
        env->DeleteLocalRef(doubleObj);
        env->DeleteLocalRef(callbackClass);
    }

    LOGI("Model loaded successfully");
}

static const char* kStopMarkers[] = {
    "<|im_end|>",
    "<|endoftext|>",
    "<|im_start|>",
    "<|eot_id|>",
    "<|start_header_id|>",
    "<end_of_turn>",
};
static constexpr size_t kNumStopMarkers = sizeof(kStopMarkers) / sizeof(kStopMarkers[0]);

static size_t partialStopSuffixLen(const std::string& text) {
    size_t max_hold = 0;
    for (size_t m = 0; m < kNumStopMarkers; m++) {
        const char* marker = kStopMarkers[m];
        size_t mlen = std::strlen(marker);
        size_t max_k = std::min(text.size(), mlen - 1);
        for (size_t k = max_k; k > max_hold; k--) {
            if (text.compare(text.size() - k, k, marker, k) == 0) {
                max_hold = k;
                break;
            }
        }
    }
    return max_hold;
}

static size_t partialUtf8SuffixLen(const std::string& text) {
    const size_t n = text.size();
    for (size_t back = 1; back <= 3 && back <= n; back++) {
        const unsigned char b = static_cast<unsigned char>(text[n - back]);
        if ((b & 0x80) == 0) return 0; // Ended on ASCII
        if ((b & 0xC0) == 0xC0) {      // Found UTF-8 leading byte
            size_t expected = 0;
            if ((b & 0xE0) == 0xC0) expected = 2;
            else if ((b & 0xF0) == 0xE0) expected = 3;
            else if ((b & 0xF8) == 0xF0) expected = 4;
            return (expected > back) ? back : 0;
        }
    }
    return 0;
}

static std::vector<jchar> utf8ToUtf16(const std::string& utf8) {
    std::vector<jchar> out;
    out.reserve(utf8.size());
    const unsigned char* bytes = reinterpret_cast<const unsigned char*>(utf8.data());
    const size_t len = utf8.size();
    size_t i = 0;
    while (i < len) {
        uint32_t cp = 0xFFFD;
        unsigned char c = bytes[i];
        if ((c & 0x80) == 0) {
            cp = c;
            i += 1;
        } else if ((c & 0xE0) == 0xC0 && i + 1 < len) {
            cp = ((c & 0x1F) << 6) | (bytes[i + 1] & 0x3F);
            i += 2;
        } else if ((c & 0xF0) == 0xE0 && i + 2 < len) {
            cp = ((c & 0x0F) << 12) | ((bytes[i + 1] & 0x3F) << 6) | (bytes[i + 2] & 0x3F);
            i += 3;
        } else if ((c & 0xF8) == 0xF0 && i + 3 < len) {
            cp = ((c & 0x07) << 18) | ((bytes[i + 1] & 0x3F) << 12) |
                 ((bytes[i + 2] & 0x3F) << 6) | (bytes[i + 3] & 0x3F);
            i += 4;
        } else {
            i += 1;
        }
        if (cp <= 0xFFFF) {
            out.push_back(static_cast<jchar>(cp));
        } else {
            cp -= 0x10000;
            out.push_back(static_cast<jchar>(0xD800 + (cp >> 10)));
            out.push_back(static_cast<jchar>(0xDC00 + (cp & 0x3FF)));
        }
    }
    return out;
}

static bool findEarliestStopMarker(const std::string& text, size_t* out_pos) {
    size_t best = std::string::npos;
    for (size_t m = 0; m < kNumStopMarkers; m++) {
        size_t pos = text.find(kStopMarkers[m]);
        if (pos != std::string::npos && pos < best) {
            best = pos;
        }
    }
    if (best != std::string::npos) {
        *out_pos = best;
        return true;
    }
    return false;
}

static void resetKvCacheLocked(llama_memory_t mem) {
    if (mem) {
        llama_memory_seq_rm(mem, 0, 0, -1);
    }
    g_n_past = 0;
    g_cached_tokens.clear();
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeGenerate(
    JNIEnv* env, jobject thiz,
    jstring prompt, jlong max_tokens,
    jdouble temperature, jdouble top_p, jlong top_k, jdouble min_p, jdouble typical_p,
    jdouble repeat_penalty, jdouble frequency_penalty, jdouble presence_penalty, jlong repeat_last_n,
    jlong mirostat, jdouble mirostat_tau, jdouble mirostat_eta,
    jlong seed, jboolean penalize_newline,
    jboolean reuse_prefix, jboolean preserve_cache,
    jstring grammar,
    jobject token_callback) {

    std::lock_guard<std::mutex> lock(g_llama_mutex);

    if (!g_model || !g_ctx || !g_vocab) {
        jclass exception = env->FindClass("java/lang/IllegalStateException");
        env->ThrowNew(exception, "Model not loaded");
        return;
    }

    const char* prompt_str = env->GetStringUTFChars(prompt, nullptr);
    g_stop_flag = false;

    std::string grammar_str;
    if (grammar != nullptr) {
        const char* grammar_chars = env->GetStringUTFChars(grammar, nullptr);
        if (grammar_chars != nullptr) {
            grammar_str = grammar_chars;
            env->ReleaseStringUTFChars(grammar, grammar_chars);
        }
    }

    const int prompt_len = static_cast<int>(strlen(prompt_str));
    std::string sanitized_prompt = sanitizeUTF8(prompt_str, prompt_len);
    env->ReleaseStringUTFChars(prompt, prompt_str);

    const char* sanitized_cstr = sanitized_prompt.c_str();
    const int sanitized_len = static_cast<int>(sanitized_prompt.length());

    const int n_prompt_tokens = -llama_tokenize(g_vocab, sanitized_cstr, sanitized_len, nullptr, 0, true, true);
    if (n_prompt_tokens <= 0) {
        jclass exception = env->FindClass("java/lang/RuntimeException");
        char error_msg[256];
        snprintf(error_msg, sizeof(error_msg), "Failed to tokenize prompt (got %d tokens)", n_prompt_tokens);
        env->ThrowNew(exception, error_msg);
        return;
    }

    std::vector<llama_token> tokens(n_prompt_tokens);
    const int actual_tokens = llama_tokenize(g_vocab, sanitized_cstr, sanitized_len, tokens.data(), tokens.size(), true, true);
    if (actual_tokens < 0) {
        jclass exception = env->FindClass("java/lang/RuntimeException");
        env->ThrowNew(exception, "Failed to tokenize prompt");
        return;
    }
    tokens.resize(actual_tokens);

    const int n_ctx = static_cast<int>(llama_n_ctx(g_ctx));
    llama_memory_t mem = llama_get_memory(g_ctx);

    // Snapshot foreground KV cache if this is a preemptible background job.
    std::vector<uint8_t> saved_state;
    std::vector<llama_token> saved_tokens;
    int saved_n_past = 0;
    size_t saved_bytes = 0;
    bool has_saved_state = false;

    if (preserve_cache && !g_cached_tokens.empty()) {
        size_t state_size = llama_state_seq_get_size(g_ctx, 0);
        if (state_size > 0) {
            saved_state.resize(state_size);
            saved_bytes = llama_state_seq_get_data(g_ctx, saved_state.data(), saved_state.size(), 0);
            if (saved_bytes > 0) {
                saved_tokens = g_cached_tokens;
                saved_n_past = g_n_past;
                has_saved_state = true;
            } else {
                saved_state.clear();
            }
        }
    }

    struct SeqStateRestorer {
        bool active;
        llama_context* ctx;
        llama_memory_t mem;
        std::vector<uint8_t>& state;
        size_t bytes;
        std::vector<llama_token>& tokens;
        int n_past;
        ~SeqStateRestorer() {
            if (!active || !ctx) return;
            if (mem) llama_memory_seq_rm(mem, 0, 0, -1);
            size_t restored = (bytes > 0) ? llama_state_seq_set_data(ctx, state.data(), bytes, 0) : 0;
            if (restored > 0) {
                g_cached_tokens = std::move(tokens);
                g_n_past = n_past;
            } else {
                g_cached_tokens.clear();
                g_n_past = 0;
            }
        }
    } restorer{preserve_cache != 0 && has_saved_state, g_ctx, mem, saved_state, saved_bytes, saved_tokens, saved_n_past};

    // Trim oversized prompts safely within n_ctx.
    if (static_cast<int>(tokens.size()) > n_ctx) {
        const int keep = std::max(1, n_ctx - std::max<int>(64, static_cast<int>(max_tokens)));
        if (static_cast<int>(tokens.size()) > keep) {
            tokens.erase(tokens.begin(), tokens.end() - keep);
        }
        resetKvCacheLocked(mem);
    }

    // Longest-common-prefix KV cache reuse.
    size_t common_len = 0;
    if (reuse_prefix && !preserve_cache && !g_cached_tokens.empty() && mem) {
        const size_t limit = std::min(g_cached_tokens.size(), tokens.size());
        while (common_len < limit && g_cached_tokens[common_len] == tokens[common_len]) {
            common_len++;
        }
        if (common_len > static_cast<size_t>(std::max(0, g_n_past))) {
            common_len = static_cast<size_t>(std::max(0, g_n_past));
        }
        // Keep at least one un-cached trailing token when generating so logits are produced.
        if (common_len == tokens.size() && max_tokens > 0 && common_len > 0) {
            common_len--;
        }
        if (common_len > 0 && common_len < g_cached_tokens.size()) {
            if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(common_len), -1)) {
                LOGI("Partial KV trim unsupported by architecture; resetting KV cache");
                resetKvCacheLocked(mem);
                common_len = 0;
            } else {
                g_cached_tokens.resize(common_len);
                g_n_past = static_cast<int>(common_len);
            }
        } else if (common_len == 0) {
            resetKvCacheLocked(mem);
        } else {
            // Exact match (e.g., warmup hit or already cached prefix).
            g_cached_tokens.resize(common_len);
            g_n_past = static_cast<int>(common_len);
        }
    } else {
        resetKvCacheLocked(mem);
    }

    const size_t to_eval = tokens.size() - common_len;
    LOGI("Prefill: total=%zu cached=%zu to_eval=%zu max_tokens=%lld",
         tokens.size(), common_len, to_eval, (long long)max_tokens);

    struct ThreadpoolPauseGuard {
        ThreadpoolPauseGuard() { controlThreadpoolLocked(true); }
        ~ThreadpoolPauseGuard() { controlThreadpoolLocked(false); }
    } tp_guard;

    const auto prefill_t0 = std::chrono::steady_clock::now();
    const int max_batch_size = std::max(1, std::min<int>(512, static_cast<int>(llama_n_batch(g_ctx))));
    llama_batch batch = llama_batch_init(max_batch_size, 0, 1);

    size_t tokens_processed = common_len;
    while (tokens_processed < tokens.size()) {
        if (g_stop_flag.load(std::memory_order_relaxed)) {
            llama_batch_free(batch);
            return;
        }
        batch.n_tokens = 0;
        const size_t remaining = tokens.size() - tokens_processed;
        const int batch_size = static_cast<int>(std::min<size_t>(remaining, static_cast<size_t>(max_batch_size)));

        for (int i = 0; i < batch_size; i++) {
            batch.token[batch.n_tokens] = tokens[tokens_processed + i];
            batch.pos[batch.n_tokens] = g_n_past + i;
            batch.n_seq_id[batch.n_tokens] = 1;
            batch.seq_id[batch.n_tokens][0] = 0;
            batch.logits[batch.n_tokens] = (tokens_processed + i == tokens.size() - 1) && (max_tokens > 0);
            batch.n_tokens++;
        }

        const int decode_result = llama_decode(g_ctx, batch);
        if (decode_result != 0) {
            // Remove any partial ubatches from [g_n_past, -1) so KV stays consistent.
            if (mem && !llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(g_n_past), -1)) {
                resetKvCacheLocked(mem);
            }
            llama_batch_free(batch);
            if (decode_result == 2 || g_stop_flag.load(std::memory_order_relaxed)) {
                LOGI("Prefill aborted cleanly");
                return;
            }
            LOGE("DECODE FAILED! Result code: %d", decode_result);
            jclass exception = env->FindClass("java/lang/RuntimeException");
            env->ThrowNew(exception, "Failed to decode prompt");
            return;
        }

        g_cached_tokens.insert(
            g_cached_tokens.end(),
            tokens.begin() + tokens_processed,
            tokens.begin() + tokens_processed + batch_size);
        g_n_past += batch_size;
        tokens_processed += batch_size;
    }

    const auto prefill_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - prefill_t0).count();

    if (max_tokens <= 0 || g_stop_flag.load(std::memory_order_relaxed)) {
        LOGI("Warmup/Prefill done: eval=%zu tok in %lldms", to_eval, (long long)prefill_ms);
        llama_batch_free(batch);
        return;
    }

    if (g_sampler) {
        llama_sampler_free(g_sampler);
        g_sampler = nullptr;
    }

    uint32_t sampler_seed = (seed >= 0) ? static_cast<uint32_t>(seed) : static_cast<uint32_t>(time(nullptr));

    llama_sampler_chain_params sparams = llama_sampler_chain_default_params();
    sparams.no_perf = true;
    g_sampler = llama_sampler_chain_init(sparams);

    if (repeat_penalty != 1.0f || frequency_penalty != 0.0f || presence_penalty != 0.0f) {
        llama_sampler_chain_add(g_sampler, llama_sampler_init_penalties(
            repeat_last_n,
            repeat_penalty,
            frequency_penalty,
            presence_penalty
        ));
    }

    if (!grammar_str.empty()) {
        llama_sampler* grammar_sampler =
            llama_sampler_init_grammar(g_vocab, grammar_str.c_str(), "root");
        if (grammar_sampler != nullptr) {
            llama_sampler_chain_add(g_sampler, grammar_sampler);
        } else {
            LOGE("Failed to parse GBNF grammar; continuing unconstrained");
        }
    }

    if (temperature <= 0.0f) {
        llama_sampler_chain_add(g_sampler, llama_sampler_init_greedy());
    } else {
        llama_sampler_chain_add(g_sampler, llama_sampler_init_temp(temperature));

        if (mirostat == 1) {
            llama_sampler_chain_add(g_sampler, llama_sampler_init_mirostat(
                llama_vocab_n_tokens(g_vocab),
                sampler_seed,
                mirostat_tau,
                mirostat_eta,
                100
            ));
        } else if (mirostat == 2) {
            llama_sampler_chain_add(g_sampler, llama_sampler_init_mirostat_v2(
                sampler_seed,
                mirostat_tau,
                mirostat_eta
            ));
        } else {
            if (min_p > 0.0f && min_p < 1.0f) {
                llama_sampler_chain_add(g_sampler, llama_sampler_init_min_p(min_p, 1));
            }
            if (typical_p < 1.0f) {
                llama_sampler_chain_add(g_sampler, llama_sampler_init_typical(typical_p, 1));
            }
            if (top_k > 0) {
                llama_sampler_chain_add(g_sampler, llama_sampler_init_top_k(top_k));
            }
            if (top_p < 1.0f) {
                llama_sampler_chain_add(g_sampler, llama_sampler_init_top_p(top_p, 1));
            }
        }

        llama_sampler_chain_add(g_sampler, llama_sampler_init_dist(sampler_seed));
    }

    jclass callbackClass = env->GetObjectClass(token_callback);
    jmethodID invokeMethod = env->GetMethodID(callbackClass, "invoke", "(Ljava/lang/Object;)Ljava/lang/Object;");

    auto emitPiece = [&](const std::string& text) {
        if (text.empty()) return;
        const std::string clean = sanitizeUTF8(text.data(), text.size());
        const std::vector<jchar> utf16 = utf8ToUtf16(clean);
        jstring token_str = env->NewString(utf16.data(), static_cast<jsize>(utf16.size()));
        env->CallObjectMethod(token_callback, invokeMethod, token_str);
        env->DeleteLocalRef(token_str);
    };

    std::string pending;
    bool hit_stop = false;
    int gen_count = 0;
    const auto gen_t0 = std::chrono::steady_clock::now();

    for (int i = 0; i < max_tokens && !g_stop_flag.load(std::memory_order_relaxed); i++) {
        llama_token new_token_id = llama_sampler_sample(g_sampler, g_ctx, -1);

        if (llama_vocab_is_eog(g_vocab, new_token_id)) {
            break;
        }
        gen_count++;

        char buffer[512];
        int32_t length = llama_token_to_piece(g_vocab, new_token_id, buffer, sizeof(buffer), 0, true);
        std::string piece;
        if (length > 0) {
            piece.assign(buffer, static_cast<size_t>(length));
        } else if (length < 0) {
            std::vector<char> large_buf(-length);
            int32_t length2 = llama_token_to_piece(g_vocab, new_token_id, large_buf.data(), large_buf.size(), 0, true);
            if (length2 > 0) {
                piece.assign(large_buf.data(), static_cast<size_t>(length2));
            }
        }

        if (!piece.empty()) {
            pending += piece;
            size_t stop_pos = 0;
            if (findEarliestStopMarker(pending, &stop_pos)) {
                emitPiece(pending.substr(0, stop_pos));
                pending.clear();
                hit_stop = true;
                break;
            }
            const size_t hold = std::max(partialStopSuffixLen(pending), partialUtf8SuffixLen(pending));
            if (pending.size() > hold) {
                emitPiece(pending.substr(0, pending.size() - hold));
                pending.erase(0, pending.size() - hold);
            }
        }

        if (g_n_past >= n_ctx || g_stop_flag.load(std::memory_order_relaxed)) {
            break;
        }

        batch.n_tokens = 0;
        batch.token[0] = new_token_id;
        batch.pos[0] = g_n_past;
        batch.n_seq_id[0] = 1;
        batch.seq_id[0][0] = 0;
        batch.logits[0] = true;
        batch.n_tokens = 1;

        const int step_res = llama_decode(g_ctx, batch);
        if (step_res != 0) {
            if (mem && !llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(g_n_past), -1)) {
                resetKvCacheLocked(mem);
            }
            break;
        }
        g_cached_tokens.push_back(new_token_id);
        g_n_past++;
    }

    if (!hit_stop && !g_stop_flag.load(std::memory_order_relaxed) && !pending.empty()) {
        emitPiece(pending);
    }

    const auto gen_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - gen_t0).count();
    const double tok_s = (gen_ms > 0) ? (gen_count * 1000.0 / static_cast<double>(gen_ms)) : 0.0;
    LOGI("Stats: prefill=%zu tok (%lldms) | gen=%d tok (%lldms, %.2f tok/s)",
         to_eval, (long long)prefill_ms, gen_count, (long long)gen_ms, tok_s);

    llama_batch_free(batch);
    env->DeleteLocalRef(callbackClass);
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeStop(
    JNIEnv* env, jobject thiz) {
    g_stop_flag = true;
    // When stopping generation, we just set the flag - KV cache management handled by llama.cpp
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeFreeModel(
    JNIEnv* env, jobject thiz) {
    
    std::lock_guard<std::mutex> lock(g_llama_mutex);
    freeThreadpoolsLocked();
    if (g_sampler) {
        llama_sampler_free(g_sampler);
        g_sampler = nullptr;
    }
    if (g_ctx) {
        llama_free(g_ctx);
        g_ctx = nullptr;
    }
    if (g_model) {
        llama_model_free(g_model);
        g_model = nullptr;
    }
    g_vocab = nullptr;
    g_n_past = 0;  // Reset position counter
    g_cached_tokens.clear();
    
    LOGI("Model freed");
}

extern "C" JNIEXPORT jint JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeGetTokensUsed(
    JNIEnv* env, jobject thiz) {
    return g_n_past;
}

extern "C" JNIEXPORT jint JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeGetContextSize(
    JNIEnv* env, jobject thiz) {
    return g_ctx ? llama_n_ctx(g_ctx) : 0;
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeClearContext(
    JNIEnv* env, jobject thiz) {
    std::lock_guard<std::mutex> lock(g_llama_mutex);
    if (!g_ctx) {
        LOGE("Cannot clear context: context is null");
        return;
    }
    
    resetKvCacheLocked(llama_get_memory(g_ctx));
    LOGI("Context cleared, g_n_past reset to 0");
}

extern "C" JNIEXPORT void JNICALL
Java_com_write4me_llama_1flutter_1android_LlamaFlutterAndroidPlugin_nativeSetSystemPromptLength(
    JNIEnv* env, jobject thiz, jint length) {
    // Currently not used but available for future smart context management
    LOGI("System prompt length set to: %d tokens (currently unused)", length);
}