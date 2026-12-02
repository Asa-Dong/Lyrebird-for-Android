#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(__GNUC__) || defined(__clang__)
#define LB_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#else
#define LB_EXPORT
#endif

typedef struct {
    float f0;           // Hz, current pitch
    float env;          // 0..1 envelope
    float gx;           // galaxy island anchor X (layout units)
    float gy;           // galaxy island anchor Y
    float gz;           // galaxy island anchor Z
    int32_t speciesIdx; // index in SPECIES[] or -1
    uint8_t tag;        // roster individual tag
    uint8_t pad[3];
} LbVoiceSnapshot;

LB_EXPORT int32_t lb_init(void);
LB_EXPORT int32_t lb_start(void);
LB_EXPORT void lb_stop(void);
LB_EXPORT void lb_destroy(void);

LB_EXPORT void lb_set_slot(int32_t slot);
LB_EXPORT int32_t lb_get_slot(void);
LB_EXPORT int32_t lb_get_slot_count(void);
LB_EXPORT int32_t lb_get_species_count(void);

LB_EXPORT const char* lb_get_label(void);
LB_EXPORT const char* lb_get_species_name(int32_t speciesIdx);
LB_EXPORT void lb_get_species_meta(int32_t speciesIdx, int32_t* outSyllables, int32_t* outSongs);

LB_EXPORT void lb_set_mode(int32_t mode); // 0 = chorus, 1 = solo
LB_EXPORT int32_t lb_get_mode(void);

LB_EXPORT void lb_set_enabled(int32_t on);
LB_EXPORT int32_t lb_get_enabled(void);

LB_EXPORT void lb_set_full_physics(int32_t on); // 0 = Pure (clean M5Stack), 1 = Full (Web physics)
LB_EXPORT int32_t lb_get_full_physics(void);

LB_EXPORT void lb_set_volume(float vol); // 0.0 .. 1.0
LB_EXPORT float lb_get_volume(void);

LB_EXPORT int32_t lb_get_roster_size(void);
LB_EXPORT int32_t lb_get_roster_species(int32_t* outSpecies, int32_t maxCount);
LB_EXPORT void lb_set_flock_size(int32_t count);
LB_EXPORT int32_t lb_get_flock_size(void);
LB_EXPORT int32_t lb_get_active_voices(void);
LB_EXPORT float lb_get_dsp_load(void);   // 0.0 .. 1.0+
LB_EXPORT float lb_get_last_level(void); // decaying peak
LB_EXPORT int32_t lb_get_sample_rate(void);

LB_EXPORT int32_t lb_snapshot(LbVoiceSnapshot* out, int32_t maxCount);

#ifdef __cplusplus
}
#endif

