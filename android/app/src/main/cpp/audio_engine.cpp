// Android AAudio real-time audio backend for Lyrebird

#include "lyrebird_core.h"

#include <aaudio/AAudio.h>
#include <android/log.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <mutex>
#include <thread>

#define LOG_TAG "LyrebirdAudio"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace lyrebird {

namespace {

std::mutex s_streamMutex;
AAudioStream* s_stream = nullptr;
std::atomic<float> s_volume{0.80f};
std::atomic<float> s_dspLoad{0.0f};
std::atomic<int> s_sampleRate{44100};
std::atomic<bool> s_running{false};

aaudio_data_callback_result_t onAudioData(
    AAudioStream* stream,
    void* /*userData*/,
    void* audioData,
    int32_t numFrames) {

    auto t0 = std::chrono::steady_clock::now();

    // Advance Poisson chorus scheduler inside audio callback so timing stays tight
    coreTick();

    float* out = static_cast<float*>(audioData);
    coreRenderStereo(out, numFrames, s_volume.load(std::memory_order_relaxed));

    auto t1 = std::chrono::steady_clock::now();
    float elapsedSec = std::chrono::duration<float>(t1 - t0).count();
    int sr = AAudioStream_getSampleRate(stream);
    if (sr > 0 && numFrames > 0) {
        float budgetSec = static_cast<float>(numFrames) / static_cast<float>(sr);
        float instLoad = elapsedSec / budgetSec;
        float prev = s_dspLoad.load(std::memory_order_relaxed);
        s_dspLoad.store(prev * 0.85f + instLoad * 0.15f, std::memory_order_relaxed);
    }

    return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

void onAudioError(AAudioStream* /*stream*/, void* /*userData*/, aaudio_result_t error) {
    LOGE("AAudio error callback: %s (%d)", AAudio_convertResultToText(error), error);
    if (error == AAUDIO_ERROR_DISCONNECTED && s_running.load(std::memory_order_relaxed)) {
        // Restart on a separate thread as required by AAudio docs
        std::thread([] {
            audioStop();
            audioStart();
        }).detach();
    }
}

} // namespace

bool audioStart() {
    std::lock_guard<std::mutex> lock(s_streamMutex);
    if (s_stream != nullptr) {
        aaudio_stream_state_t st = AAudioStream_getState(s_stream);
        if (st == AAUDIO_STREAM_STATE_STARTED || st == AAUDIO_STREAM_STATE_STARTING) {
            return true;
        }
        // Stream was disconnected/stopped by OS (e.g. screen lock); tear down & recreate
        AAudioStream_close(s_stream);
        s_stream = nullptr;
    }

    AAudioStreamBuilder* builder = nullptr;
    aaudio_result_t result = AAudio_createStreamBuilder(&builder);
    if (result != AAUDIO_OK || builder == nullptr) {
        LOGE("Failed to create AAudioStreamBuilder: %d", result);
        return false;
    }

    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_FLOAT);
    AAudioStreamBuilder_setChannelCount(builder, 2);
    AAudioStreamBuilder_setSampleRate(builder, 44100);
    AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_NONE);
    AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
#if __ANDROID_API__ >= 28
    AAudioStreamBuilder_setUsage(builder, AAUDIO_USAGE_MEDIA);
    AAudioStreamBuilder_setContentType(builder, AAUDIO_CONTENT_TYPE_MUSIC);
#endif
    AAudioStreamBuilder_setDataCallback(builder, onAudioData, nullptr);
    AAudioStreamBuilder_setErrorCallback(builder, onAudioError, nullptr);

    AAudioStream* stream = nullptr;
    result = AAudioStreamBuilder_openStream(builder, &stream);
    AAudioStreamBuilder_delete(builder);

    if (result != AAUDIO_OK || stream == nullptr) {
        LOGE("Failed to open AAudio stream: %s (%d)", AAudio_convertResultToText(result), result);
        return false;
    }

    int32_t actualSr = AAudioStream_getSampleRate(stream);
    if (actualSr <= 0) actualSr = 44100;
    s_sampleRate.store(actualSr, std::memory_order_relaxed);
    coreSetSampleRate(static_cast<float>(actualSr));
    coreResumeClock();

    // Generous buffer (at least 4x burst / 1024 frames) for glitch-free synthesis
    int32_t burst = AAudioStream_getFramesPerBurst(stream);
    if (burst > 0) {
        int32_t want = std::max(burst * 4, 1024);
        int32_t cap = AAudioStream_getBufferCapacityInFrames(stream);
        if (cap > 0 && want > cap) want = cap;
        AAudioStream_setBufferSizeInFrames(stream, want);
    }

    result = AAudioStream_requestStart(stream);
    if (result != AAUDIO_OK) {
        LOGE("Failed to start AAudio stream: %s (%d)", AAudio_convertResultToText(result), result);
        AAudioStream_close(stream);
        return false;
    }

    s_stream = stream;
    s_running.store(true, std::memory_order_relaxed);
    LOGI("AAudio stream started: %d Hz, burst=%d", actualSr, burst);
    return true;
}

void audioStop() {
    std::lock_guard<std::mutex> lock(s_streamMutex);
    s_running.store(false, std::memory_order_relaxed);
    if (s_stream != nullptr) {
        AAudioStream_requestStop(s_stream);
        AAudioStream_close(s_stream);
        s_stream = nullptr;
        s_dspLoad.store(0.0f, std::memory_order_relaxed);
        LOGI("AAudio stream stopped");
    }
}

void audioSetVolume(float vol) {
    s_volume.store(std::clamp(vol, 0.0f, 1.0f), std::memory_order_relaxed);
}

float audioGetVolume() {
    return s_volume.load(std::memory_order_relaxed);
}

float audioGetDspLoad() {
    return s_dspLoad.load(std::memory_order_relaxed);
}

int audioGetSampleRate() {
    return s_sampleRate.load(std::memory_order_relaxed);
}

} // namespace lyrebird

