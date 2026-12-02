#pragma once

#include <stdint.h>
#include "lyrebird_api.h"

namespace lyrebird {

constexpr int kMaxVoices = 12;

void coreInit(float sampleRate);
void coreSetSampleRate(float sampleRate);
void coreResumeClock();
void coreTick();
void coreRenderStereo(float* outInterleaved, int frames, float volume);
void corePanic();

void coreSetSlot(int slot);
int coreGetSlot();
int coreGetSlotCount();
int coreGetSpeciesCount();
const char* coreGetLabel();
const char* coreGetSpeciesName(int speciesIdx);
void coreGetSpeciesMeta(int speciesIdx, int* outSyllables, int* outSongs);

void coreSetMode(int mode);
int coreGetMode();

void coreSetEnabled(bool on);
bool coreGetEnabled();

void coreSetFullPhysics(bool on);
bool coreGetFullPhysics();

int coreGetRosterSize();
int coreGetRosterSpecies(int32_t* outSpecies, int maxCount);
void coreSetFlockSize(int count);
int coreGetFlockSize();
int coreGetActiveVoices();
float coreGetLastLevel();
int coreSnapshot(LbVoiceSnapshot* out, int maxCount);

// Audio engine lifecycle (AAudio)
bool audioStart();
void audioStop();
void audioSetVolume(float vol);
float audioGetVolume();
float audioGetDspLoad();
int audioGetSampleRate();

} // namespace lyrebird

