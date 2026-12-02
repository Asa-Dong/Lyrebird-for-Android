#include "lyrebird_api.h"
#include "lyrebird_core.h"

#include <atomic>
#include <jni.h>

namespace {
std::atomic<bool> s_initialized{false};
}

extern "C" {

LB_EXPORT int32_t lb_init(void) {
    bool expected = false;
    if (s_initialized.compare_exchange_strong(expected, true)) {
        lyrebird::coreInit(44100.0f);
    }
    return 1;
}

LB_EXPORT int32_t lb_start(void) {
    lb_init();
    return lyrebird::audioStart() ? 1 : 0;
}

LB_EXPORT void lb_stop(void) {
    lyrebird::audioStop();
}

LB_EXPORT void lb_destroy(void) {
    lyrebird::coreSetEnabled(false);
    lyrebird::audioStop();
    lyrebird::corePanic();
}

JNIEXPORT void JNICALL
Java_gallery_variable_lyrebird_lyrebird_1android_LyrebirdPlaybackService_nativeStopAudio(
    JNIEnv*, jclass) {
    lyrebird::coreSetEnabled(false);
    lyrebird::audioStop();
    lyrebird::corePanic();
}

LB_EXPORT void lb_set_slot(int32_t slot) {
    lyrebird::coreSetSlot(slot);
}

LB_EXPORT int32_t lb_get_slot(void) {
    return lyrebird::coreGetSlot();
}

LB_EXPORT int32_t lb_get_slot_count(void) {
    return lyrebird::coreGetSlotCount();
}

LB_EXPORT int32_t lb_get_species_count(void) {
    return lyrebird::coreGetSpeciesCount();
}

LB_EXPORT const char* lb_get_label(void) {
    return lyrebird::coreGetLabel();
}

LB_EXPORT const char* lb_get_species_name(int32_t speciesIdx) {
    return lyrebird::coreGetSpeciesName(speciesIdx);
}

LB_EXPORT void lb_get_species_meta(int32_t speciesIdx, int32_t* outSyllables, int32_t* outSongs) {
    int syl = 0, songs = 0;
    lyrebird::coreGetSpeciesMeta(speciesIdx, &syl, &songs);
    if (outSyllables) *outSyllables = syl;
    if (outSongs) *outSongs = songs;
}

LB_EXPORT void lb_set_mode(int32_t mode) {
    lyrebird::coreSetMode(mode);
}

LB_EXPORT int32_t lb_get_mode(void) {
    return lyrebird::coreGetMode();
}

LB_EXPORT void lb_set_enabled(int32_t on) {
    lyrebird::coreSetEnabled(on != 0);
}

LB_EXPORT int32_t lb_get_enabled(void) {
    return lyrebird::coreGetEnabled() ? 1 : 0;
}

LB_EXPORT void lb_set_full_physics(int32_t on) {
    lyrebird::coreSetFullPhysics(on != 0);
}

LB_EXPORT int32_t lb_get_full_physics(void) {
    return lyrebird::coreGetFullPhysics() ? 1 : 0;
}

LB_EXPORT void lb_set_volume(float vol) {
    lyrebird::audioSetVolume(vol);
}

LB_EXPORT float lb_get_volume(void) {
    return lyrebird::audioGetVolume();
}

LB_EXPORT int32_t lb_get_roster_size(void) {
    return lyrebird::coreGetRosterSize();
}

LB_EXPORT int32_t lb_get_roster_species(int32_t* outSpecies, int32_t maxCount) {
    return lyrebird::coreGetRosterSpecies(outSpecies, maxCount);
}

LB_EXPORT void lb_set_flock_size(int32_t count) {
    lyrebird::coreSetFlockSize(count);
}

LB_EXPORT int32_t lb_get_flock_size(void) {
    return lyrebird::coreGetFlockSize();
}

LB_EXPORT int32_t lb_get_active_voices(void) {
    return lyrebird::coreGetActiveVoices();
}

LB_EXPORT float lb_get_dsp_load(void) {
    return lyrebird::audioGetDspLoad();
}

LB_EXPORT float lb_get_last_level(void) {
    return lyrebird::coreGetLastLevel();
}

LB_EXPORT int32_t lb_get_sample_rate(void) {
    return lyrebird::audioGetSampleRate();
}

LB_EXPORT int32_t lb_snapshot(LbVoiceSnapshot* out, int32_t maxCount) {
    return lyrebird::coreSnapshot(out, maxCount);
}

} // extern "C"

