// Lyrebird FULL Web-parity DSP + Chorus engine for Android
// 1:1 port of sha5b/Lyrebird's syrinx-processor.js (all physical paths enabled:
// noise, rough, fricative, formants, gammaScale, tractQ, two-voice tracheal
// coupling, and Fainstein-Goller-Mindlin respiration dynamics) + click-free
// de-click soft fade-out and lock-screen clock recovery.
// Corpus & calibration: CC BY-NC-SA 4.0.

#include "lyrebird_core.h"

#include "bird_data_full.h"
#include "calibration.h"
#include "galaxy_data.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <random>
#include <vector>

namespace lyrebird {

namespace {

constexpr int FILTER_UPDATE = 32;
constexpr int FILTER_MASK = FILTER_UPDATE - 1;
constexpr int MAX_CONTOUR = 16;
constexpr int FORMANT_MAX = 4;

constexpr float CALIBRATION_GAMMA = 24000.0f;
constexpr float PHI_AT_BETA_ONE = 0.17061f;
constexpr float DETUNE_TWO = 1.0040515f; // 2^(7/1200)
constexpr float DEFAULT_ATTACK = 0.008f;
constexpr float RELEASE_S = 0.006f;
constexpr float DECAY_TAU_DIVISOR = 2.5f;
constexpr float HOLD_FRACTION = 0.75f;
constexpr float SOURCE_GAIN = 0.35f;
constexpr float NOISE_GAIN = 2.0f * SOURCE_GAIN;
constexpr float NOISE_PS_FLOOR = 0.05f;
constexpr float ROUGH_LP_HZ = 140.0f;
constexpr float ROUGH_DEPTH = 0.12f;
constexpr float ROUGH_CLAMP_LO = 0.5f;
constexpr float ROUGH_CLAMP_HI = 1.5f;
constexpr float FORMANT_Q_MIN = 0.7f;
constexpr float FORMANT_Q_MAX = 40.0f;
constexpr float ODE_X0 = 1.0e-4f;
constexpr float SOUND_SPEED_CM_S = 34400.0f;

constexpr float FORCING_TAU_S = 0.005f;
constexpr float MINI_BREATH_DEPTH = 0.5f;
constexpr float MINI_BREATH_MIN_S = 0.012f;
constexpr float SILENCE_FRACTION = 0.05f;

constexpr float MIX_DRIVE = 1.28f;
constexpr float MIX_TRIM = 0.95f;

constexpr float TIMBRE_GAIN[3] = {1.0f, 1.25f, 1.75f};
constexpr float TIMBRE_Q[3] = {9.0f, 5.0f, 3.0f};

constexpr float PRESSURE_STEP_INV = 20.0f;
constexpr int BETA_SEG1 = 85;
constexpr int BETA_SEG2 = 145;

// Chorus constants
constexpr int BIRDS_PER_SPECIES = 4;
constexpr int BIRDS_PER_SPECIES_ALL = 2;
constexpr int ALL_BIRDS_SPECIES = 12;
constexpr int ALL_BIRDS_ROSTER = ALL_BIRDS_SPECIES * BIRDS_PER_SPECIES_ALL;
constexpr int ROSTER_MAX = ALL_BIRDS_ROSTER > BIRDS_PER_SPECIES ? ALL_BIRDS_ROSTER : BIRDS_PER_SPECIES;
constexpr float ROSTER_ROLL_CHANCE = 0.12f;
constexpr int SONG_PLAYERS = 6;
constexpr float SONGS_PER_MINUTE = 12.0f;
constexpr float SONGS_PER_MINUTE_ALL = 34.0f;
constexpr float ANSWER_CHANCE = 0.25f;
constexpr float TREMOR = 0.006f;
constexpr float GOLDEN = 0.6180339887498949f;

constexpr float kPi = 3.14159265358979323846f;

uint32_t nowMs() {
    using namespace std::chrono;
    static const auto kStart = steady_clock::now();
    return static_cast<uint32_t>(
        duration_cast<milliseconds>(steady_clock::now() - kStart).count());
}

std::mt19937& rngEngine() {
    static std::mt19937 gen([] {
        std::random_device rd;
        return rd();
    }());
    return gen;
}

float frand() {
    return static_cast<float>(rngEngine()() & 0xFFFFFFu) / 16777216.0f;
}

inline float fastTanh(float x) {
    if (x < -3.0f) return -1.0f;
    if (x > 3.0f) return 1.0f;
    float x2 = x * x;
    float num = x * (135135.0f + x2 * (17325.0f + x2 * (378.0f + x2)));
    float den = 135135.0f + x2 * (62370.0f + x2 * (3150.0f + 28.0f * x2));
    return num / den;
}

struct Xorshift32 {
    uint32_t state = 0x9e3779b9u;
    bool enabled = false;

    void seed(uint32_t stream) {
        uint32_t s = stream * 2654435761u + 1u;
        if (s == 0u) s = 0x9e3779b9u;
        state = s;
        enabled = true;
        for (int i = 0; i < 8; i++) next();
    }

    inline float next() {
        uint32_t s = state;
        s ^= s << 13;
        s ^= s >> 17;
        s ^= s << 5;
        state = s;
        return static_cast<float>(s) * (2.0f / 4294967296.0f) - 1.0f;
    }
};

struct Biquad {
    float b0 = 1.0f, b1 = 0.0f, b2 = 0.0f, a1 = 0.0f, a2 = 0.0f;
    float x1 = 0.0f, x2 = 0.0f, y1 = 0.0f, y2 = 0.0f;

    void setBandpass(float freq, float q, float sr) {
        float f = std::min(std::max(freq, 40.0f), sr * 0.45f);
        float w0 = 2.0f * kPi * f / sr;
        float alpha = std::sin(w0) / (2.0f * std::max(q, 0.3f));
        float a0 = 1.0f + alpha;
        b0 = alpha / a0;
        b1 = 0.0f;
        b2 = -alpha / a0;
        a1 = -2.0f * std::cos(w0) / a0;
        a2 = (1.0f - alpha) / a0;
    }

    inline float process(float x) {
        float y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        x2 = x1;
        x1 = x;
        y2 = y1;
        y1 = y;
        return y;
    }

    void reset() { x1 = x2 = y1 = y2 = 0.0f; }
};

struct SyrinxVoicing {
    float pitchMul = 1.0f;
    float durScale = 1.0f;
    float levelScale = 1.0f;
    float amScale = 1.0f;
    float vibScale = 1.0f;
    float harmonicScale = 1.0f;
    float gain = 1.0f;
    float pan = 0.0f;
    uint8_t tag = 0;
    int32_t speciesIdx = -1;
};

struct Voice {
    bool active = false;
    bool killing = false;
    float killGain = 1.0f;

    const FullSyllableData* syl = nullptr;
    float dur = 0.1f;
    float level = 0.8f;
    float harmonic = 0.0f;
    float am = 0.0f;
    float amDepth = 0.5f;
    float vibRate = 0.0f;
    float vibDepth = 0.0f;
    float tractQ = 9.0f;
    float timbreGain = 1.0f;
    float noise = 0.0f;
    float rough = 0.0f;
    bool hold = false;
    bool twoVoices = false;
    bool fricative = false;

    float gain = 1.0f;
    float panL = 0.7071f;
    float panR = 0.7071f;
    uint8_t tag = 0;
    int32_t speciesIdx = -1;

    uint8_t nContour = 0;
    float contT[MAX_CONTOUR] = {};
    float contLog[MAX_CONTOUR] = {};

    int32_t pos = 0;
    int32_t durSamples = 0;
    int32_t envN = 0;

    float f0 = 440.0f;
    float env = 0.0f;

    // Primary oscillator
    float gamma = CALIBRATION_GAMMA;
    int oversample = 16;
    float dt = 1.0f / (44100.0f * 16.0f);
    float x[2] = {ODE_X0, ODE_X0};
    float y[2] = {0.0f, 0.0f};

    // Tract + harmonic + formant filters (per side)
    Biquad tract[2];
    Biquad tractHarm[2];
    uint8_t nFormants = 0;
    float formantGain[FORMANT_MAX] = {};
    Biquad formantFilters[2][FORMANT_MAX];
    Biquad noiseFormantFilters[2][FORMANT_MAX];

    // Turbulence & roughness
    Xorshift32 noiseRng[2];
    Xorshift32 roughRng[2];
    float roughLp[2] = {0.0f, 0.0f};
    float roughCoeff = 0.0f;
    float roughScale = 1.0f;

    float srcHpX[2] = {0.0f, 0.0f}, srcHpY[2] = {0.0f, 0.0f};
    float noiseHpX[2] = {0.0f, 0.0f}, noiseHpY[2] = {0.0f, 0.0f};
    float dcX = 0.0f, dcY = 0.0f, lpY = 0.0f;

    // Respiration precomputed buffers
    bool hasResp = false;
    std::vector<float> respPs;
    std::vector<float> respDrive;

    // Coupled two-voice trachea state
    bool hasCoupled = false;
    uint8_t nContourB = 0;
    float contBT[MAX_CONTOUR] = {};
    float contBLog[MAX_CONTOUR] = {};
    float coupledLevel = 0.0f;
    float coupledRefl = 0.0f;
    float coupledBetaInj = 0.0f;
    float gammaB = CALIBRATION_GAMMA;
    int oversampleB = 16;
    float dtB = 1.0f / (44100.0f * 16.0f);
    float piDelay = 2.0f;
    int piRingLen = 4;
    std::vector<float> piRing;
};

struct Individual {
    uint16_t species = 0;
    uint8_t tag = 0;
    float pitchCents = 0.0f;
    float durScale = 1.0f;
    float levelScale = 1.0f;
    float amScale = 1.0f;
    float vibScale = 1.0f;
    float harmonicScale = 1.0f;
    float pan = 0.0f;
};

struct SongPlayer {
    bool active = false;
    uint8_t songIdx = 0;
    uint8_t pos = 0;
    uint32_t nextAt = 0;
    Individual bird;
    float gain = 1.0f;
};

std::mutex s_mutex;

float s_sr = 44100.0f;
float s_invSr = 1.0f / 44100.0f;
float s_dcCoeff = 0.0f;
float s_lpCoeff = 0.0f;
float s_f0LogBase = 0.0f;
float s_f0InvLogR = 0.0f;
uint32_t s_streamCounter = 0;

Voice s_voices[kMaxVoices];
std::atomic<float> s_lastLevel{0.0f};
std::atomic<int> s_activeVoiceCount{0};
float s_smoothVol = 0.80f;

int s_slot = 0; // 0 = ALL BIRDS
int s_mode = 0; // 0 = chorus, 1 = solo
int s_flockSize = ALL_BIRDS_SPECIES; // 2..ALL_BIRDS_SPECIES
bool s_enabled = true;
bool s_fullPhysics = false; // false = Pure/clean M5Stack timbre, true = Full Web physics
Individual s_roster[ROSTER_MAX];
int s_rosterN = 0;
SongPlayer s_players[SONG_PLAYERS];
uint32_t s_ambientUntil = 0;
bool s_ambientImmediate = true;
uint32_t s_soloGapUntil = 0;
bool s_soloWasBusy = false;

float gammaForContour(const ContourPoint* pts, int n) {
    float logSum = 0.0f;
    for (int i = 0; i < n; i++) {
        logSum += std::log(std::max(80.0f, pts[i].hz));
    }
    float reference = std::exp(logSum / static_cast<float>(std::max(1, n)));
    return std::min(150000.0f, std::max(1200.0f, reference / PHI_AT_BETA_ONE));
}

int oversampleForGamma(float gamma) {
    int n = static_cast<int>(std::ceil(gamma / (0.06f * s_sr)));
    return n < 16 ? 16 : (n > 64 ? 64 : n);
}

inline float clampBeta(float beta) {
    return std::min(CAL_BETA_MAX, std::max(CAL_BETA_MIN, beta));
}

inline int pressureRow(float pressure, float& frac) {
    float p = pressure * PRESSURE_STEP_INV;
    int pi = static_cast<int>(p);
    if (pi < 0) pi = 0;
    else if (pi > CAL_PRESSURE_GRID_LEN - 2) pi = CAL_PRESSURE_GRID_LEN - 2;
    float f = p - static_cast<float>(pi);
    frac = f < 0.0f ? 0.0f : (f > 1.0f ? 1.0f : f);
    return pi;
}

inline float betaForF0(float targetF0, float pressure, float gamma) {
    float f0 = targetF0 * (CALIBRATION_GAMMA / gamma);
    float pFrac;
    int pi = pressureRow(pressure, pFrac);

    float clamped = std::min(std::max(f0, CAL_INV_F0_GRID[0]),
                             CAL_INV_F0_GRID[CAL_INV_F0_GRID_LEN - 1]);
    int lo = static_cast<int>((std::log(clamped) - s_f0LogBase) * s_f0InvLogR);
    if (lo < 0) lo = 0;
    else if (lo > CAL_INV_F0_GRID_LEN - 2) lo = CAL_INV_F0_GRID_LEN - 2;
    if (lo < CAL_INV_F0_GRID_LEN - 2 && CAL_INV_F0_GRID[lo + 1] <= clamped) lo++;
    else if (lo > 0 && CAL_INV_F0_GRID[lo] > clamped) lo--;
    int hi = lo + 1;

    float fSpan = CAL_INV_F0_GRID[hi] - CAL_INV_F0_GRID[lo];
    if (fSpan == 0.0f) fSpan = 1.0f;
    float fFrac = (clamped - CAL_INV_F0_GRID[lo]) / fSpan;

    const float* rowA = CAL_INV_BETA[pi];
    const float* rowB = CAL_INV_BETA[pi + 1];
    float a = rowA[lo] + (rowA[hi] - rowA[lo]) * fFrac;
    float b = rowB[lo] + (rowB[hi] - rowB[lo]) * fFrac;
    float beta = a + (b - a) * pFrac;
    if (beta <= 0.0f) {
        beta = f0 / (PHI_AT_BETA_ONE * CALIBRATION_GAMMA);
        beta = beta * beta;
    }
    return clampBeta(beta);
}

inline float ampPP(float alpha, float beta, float pressure) {
    float pFrac;
    int pi = pressureRow(pressure, pFrac);

    int bi;
    if (beta < 1.0f) bi = static_cast<int>((beta - 0.15f) * 100.0f);
    else if (beta < 4.0f) bi = BETA_SEG1 + static_cast<int>((beta - 1.0f) * 20.0f);
    else bi = BETA_SEG2 + static_cast<int>((beta - 4.0f) * 5.0f);
    if (bi < 0) bi = 0;
    else if (bi > CAL_BETA_GRID_LEN - 2) bi = CAL_BETA_GRID_LEN - 2;

    float bSpan = CAL_BETA_GRID[bi + 1] - CAL_BETA_GRID[bi];
    if (bSpan == 0.0f) bSpan = 1.0f;
    float bFrac = (beta - CAL_BETA_GRID[bi]) / bSpan;
    if (bFrac < 0.0f) bFrac = 0.0f;
    else if (bFrac > 1.0f) bFrac = 1.0f;

    const float* rowA = CAL_AMP_PP[pi];
    const float* rowB = CAL_AMP_PP[pi + 1];
    float a = rowA[bi] + (rowA[bi + 1] - rowA[bi]) * bFrac;
    float b = rowB[bi] + (rowB[bi + 1] - rowB[bi]) * bFrac;
    float amp = a + (b - a) * pFrac;
    return amp > 0.05f ? amp : 0.5f + 3.4f * alpha + 0.62f * beta;
}

inline float contourHzAt(const float* ts, const float* logs, int n, float u) {
    if (n <= 0) return 440.0f;
    if (u <= ts[0]) return std::exp(logs[0]);
    if (u >= ts[n - 1]) return std::exp(logs[n - 1]);
    for (int i = 0; i < n - 1; i++) {
        if (u <= ts[i + 1]) {
            float frac = (u - ts[i]) / std::max(1e-6f, ts[i + 1] - ts[i]);
            return std::exp(logs[i] + (logs[i + 1] - logs[i]) * frac);
        }
    }
    return std::exp(logs[n - 1]);
}

inline float envelopeAt(float attackParam, bool hold, int32_t sampleIndex, int32_t n) {
    if (n <= 1 || sampleIndex >= n) return 0.0f;
    float dur = static_cast<float>(n) * s_invSr;
    float t = static_cast<float>(sampleIndex) * s_invSr;
    float atk = attackParam > 0.0f ? attackParam : DEFAULT_ATTACK;
    atk = std::min(std::max(atk, s_invSr), 0.9f * dur);
    float tau = std::max(1e-4f, dur / DECAY_TAU_DIVISOR);

    float env;
    if (t < atk) {
        env = t / atk;
    } else if (hold) {
        float knee = HOLD_FRACTION * dur;
        env = t > knee ? std::exp(-(t - knee) / tau) : 1.0f;
    } else {
        env = std::exp(-(t - atk) / tau);
    }

    int32_t rel = static_cast<int32_t>(std::lround(RELEASE_S * s_sr));
    if (rel > 1 && rel < n && sampleIndex >= n - rel) {
        float r = 1.0f - static_cast<float>(sampleIndex - (n - rel)) / static_cast<float>(rel - 1);
        env *= std::max(0.0f, r);
    }
    return env;
}

float percentileOf(const std::vector<float>& sorted, float q) {
    size_t n = sorted.size();
    if (n == 0) return 0.0f;
    float pos = static_cast<float>(n - 1) * (q / 100.0f);
    size_t lo = static_cast<size_t>(std::floor(pos));
    size_t hi = std::min(lo + 1, n - 1);
    float frac = pos - static_cast<float>(lo);
    return sorted[lo] + (sorted[hi] - sorted[lo]) * frac;
}

void computeRespiration(Voice& v, const RespirationData& r) {
    int n = v.envN;
    if (n < 2) {
        v.hasResp = false;
        return;
    }
    const float dt = s_invSr;
    std::vector<float> m(n);
    float peakM = 0.0f;
    for (int i = 0; i < n; i++) {
        m[i] = envelopeAt(v.syl->attack, v.hold, i, n);
        if (m[i] > peakM) peakM = m[i];
    }

    // Mini-breaths in interior silences
    if (peakM > 0.0f) {
        float threshold = SILENCE_FRACTION * peakM;
        int minLen = static_cast<int>(MINI_BREATH_MIN_S * s_sr);
        int i = 0;
        while (i < n) {
            if (m[i] < threshold) {
                int j = i;
                while (j < n && m[j] < threshold) j++;
                int len = j - i;
                if (i > 0 && j < n && len >= minLen) {
                    for (int k = 0; k < len; k++) {
                        m[i + k] = -MINI_BREATH_DEPTH *
                                   std::sin(kPi * static_cast<float>(k + 1) / static_cast<float>(len + 1));
                    }
                }
                i = j;
            } else {
                i++;
            }
        }
    }

    // Critically damped 2nd-order filter, tau = 5 ms
    std::vector<float> f(n);
    const float tau2 = FORCING_TAU_S * FORCING_TAU_S;
    float x1 = 0.0f, x2 = 0.0f;
    for (int i = 0; i < n; i++) {
        float dx1 = x2;
        float dx2 = (m[i] - x1) / tau2 - (2.0f * x2) / FORCING_TAU_S;
        x1 += dx1 * dt;
        x2 += dx2 * dt;
        f[i] = x1;
    }

    // P10/P90 normalisation
    std::vector<float> ordered = f;
    std::sort(ordered.begin(), ordered.end());
    float lo = percentileOf(ordered, 10.0f);
    float hi = percentileOf(ordered, 90.0f);
    float span = hi - lo;
    if (span < 1e-9f) {
        std::fill(f.begin(), f.end(), 0.0f);
    } else {
        for (int i = 0; i < n; i++) f[i] = (f[i] - lo) / span;
    }

    // Two-state respiratory ODE
    const float alphaO = r.alphaI / r.alphaRel;
    std::vector<float> p(n);
    float x = 0.0f, pp = 0.0f;
    float peakP = 0.0f;
    for (int i = 0; i < n; i++) {
        float a = r.alphaI - (r.alphaI - alphaO) * (pp > 0.0f ? 1.0f : 0.0f);
        float rest = (1.0f + x * x) * x;
        float ff = r.forcing * f[i];
        float dx = (-rest - pp + ff) / r.tauX;
        float dp = (-rest - (1.0f + a) * pp + ff) / r.tauP;
        x += dx * dt;
        pp += dp * dt;
        if (!(std::fabs(x) < 1e6f && std::fabs(pp) < 1e6f)) {
            x = 0.0f;
            pp = 0.0f;
        }
        p[i] = pp;
        if (pp > peakP) peakP = pp;
    }

    float ps0 = std::min(1.4f, std::max(0.0f, v.level * v.timbreGain));
    float scale = peakP > 1e-9f ? (ps0 / peakP) : 0.0f;
    v.respPs.resize(n);
    v.respDrive.resize(n);
    for (int i = 0; i < n; i++) {
        float ps = std::min(1.4f, std::max(0.0f, p[i] * scale));
        v.respPs[i] = ps;
        v.respDrive[i] = ps0 > 0.0f ? std::sqrt(ps / ps0) : 0.0f;
    }
    v.hasResp = true;
}

inline float roughFactor(Voice& v, int side) {
    if (!v.roughRng[side].enabled) return 1.0f;
    float c = v.roughCoeff;
    v.roughLp[side] = (1.0f - c) * v.roughRng[side].next() + c * v.roughLp[side];
    float f = 1.0f + ROUGH_DEPTH * v.rough * v.roughLp[side] * v.roughScale;
    return std::min(ROUGH_CLAMP_HI, std::max(ROUGH_CLAMP_LO, f));
}

inline float stepOsc(Voice& v, int index, float alpha, float beta, float amp,
                     float pressure, float drive, float g, float dt, int oversample,
                     bool splitFricative, float& outNoiseHp) {
    float g2 = g * g;
    float x = v.x[index];
    float y = v.y[index];
    float aG2 = alpha * g2;
    float bG2 = beta * g2;
    for (int s = 0; s < oversample; s++) {
        float x2 = x * x;
        float dy = -aG2 - bG2 * x - g2 * x2 * x - g * x2 * y + g2 * x2 - g * x * y;
        x += y * dt;
        y += dy * dt;
    }
    if (!(std::fabs(x) < 1e6f && std::fabs(y) < 1e12f)) {
        x = ODE_X0;
        y = 0.0f;
    }
    v.x[index] = x;
    v.y[index] = y;

    float source = (y / g) * SOURCE_GAIN / amp;
    float noiseSrc = 0.0f;
    if (v.noiseRng[index].enabled) {
        float flow = std::max(pressure - NOISE_PS_FLOOR, 0.0f);
        noiseSrc = v.noise * NOISE_GAIN * flow * v.noiseRng[index].next();
        if (!splitFricative) source += noiseSrc;
    }

    source *= drive;
    float hp = source - v.srcHpX[index] + s_dcCoeff * v.srcHpY[index];
    v.srcHpX[index] = source;
    v.srcHpY[index] = hp;

    if (splitFricative) {
        noiseSrc *= drive;
        float nhp = noiseSrc - v.noiseHpX[index] + s_dcCoeff * v.noiseHpY[index];
        v.noiseHpX[index] = noiseSrc;
        v.noiseHpY[index] = nhp;
        outNoiseHp = nhp;
    } else {
        outNoiseHp = 0.0f;
    }
    return hp;
}

inline float filterSide(Voice& v, int index, float source, bool splitFricative, float noiseHp) {
    float filtered = v.tract[index].process(source);
    if (v.harmonic > 0.0f) {
        filtered += v.harmonic * 0.5f * v.tractHarm[index].process(source);
    }
    if (v.nFormants > 0) {
        float fSum = 0.0f;
        float gSum = 1.0f;
        for (int k = 0; k < v.nFormants; k++) {
            float fg = v.formantGain[k];
            fSum += fg * v.formantFilters[index][k].process(source);
            gSum += fg * 0.6f;
        }
        if (splitFricative) {
            for (int k = 0; k < v.nFormants; k++) {
                fSum += v.formantGain[k] * v.noiseFormantFilters[index][k].process(noiseHp);
            }
        }
        filtered = (filtered + fSum) / std::max(1.0f, gSum);
    }
    return filtered;
}

bool syrinxNoteLocked(const FullSpeciesData* species, uint8_t syllableIdx, const SyrinxVoicing& voicing) {
    if (!species || syllableIdx >= species->nSyllables) return false;
    Voice* freeVoice = nullptr;
    for (auto& v : s_voices) {
        if (!v.active) {
            freeVoice = &v;
            break;
        }
    }
    if (!freeVoice) {
        float lowestGain = 2.0f;
        for (auto& v : s_voices) {
            if (v.killing && v.killGain < lowestGain) {
                lowestGain = v.killGain;
                freeVoice = &v;
            }
        }
    }
    if (!freeVoice) return false;

    const FullSyllableData* syl = &ALL_SYLLABLES[species->sylOffset + syllableIdx];
    Voice& v = *freeVoice;
    v.killing = false;
    v.killGain = 1.0f;
    v.syl = syl;

    const bool full = s_fullPhysics;

    v.dur = std::max(0.02f, syl->dur * voicing.durScale);
    v.level = std::min(full ? 1.35f : 1.0f, syl->level * voicing.levelScale);
    v.harmonic = std::min(1.0f, syl->harmonic * voicing.harmonicScale);
    v.am = syl->am * voicing.amScale;
    v.amDepth = syl->amDepth;
    v.vibRate = syl->vibRate * voicing.vibScale;
    v.vibDepth = syl->vibDepth;

    uint8_t timbre = syl->timbre < 3 ? syl->timbre : 0;
    v.timbreGain = TIMBRE_GAIN[timbre];
    v.tractQ = (full && syl->tractQ > 0.0f)
                   ? std::min(std::max(syl->tractQ, FORMANT_Q_MIN), FORMANT_Q_MAX)
                   : TIMBRE_Q[timbre];

    v.hold = syl->hold != 0;
    v.twoVoices = syl->two != 0;
    v.noise = full ? std::min(1.0f, std::max(0.0f, syl->noise)) : 0.0f;
    v.rough = full ? std::min(1.0f, std::max(0.0f, syl->rough)) : 0.0f;
    v.fricative = full && (syl->fricative != 0) && (v.noise > 0.0f);

    v.gain = voicing.gain;
    v.tag = voicing.tag;
    v.speciesIdx = voicing.speciesIdx;

    float panAngle = (std::min(1.0f, std::max(-1.0f, voicing.pan)) + 1.0f) * (kPi * 0.25f);
    v.panL = std::cos(panAngle);
    v.panR = std::sin(panAngle);

    float logPitch = std::log(voicing.pitchMul);
    v.nContour = syl->nContour > MAX_CONTOUR ? MAX_CONTOUR : syl->nContour;
    const ContourPoint* cpts = &ALL_CONTOURS[syl->contourOffset];
    for (int i = 0; i < v.nContour; i++) {
        v.contT[i] = cpts[i].t;
        v.contLog[i] = std::log(std::max(1.0f, cpts[i].hz)) + logPitch;
    }

    float gScale = (full && syl->gammaScale > 0.0f) ? syl->gammaScale : 1.0f;
    v.gamma = std::min(150000.0f, std::max(1200.0f, gammaForContour(cpts, v.nContour) * voicing.pitchMul * gScale));
    v.oversample = oversampleForGamma(v.gamma);
    v.dt = 1.0f / (s_sr * static_cast<float>(v.oversample));

    v.pos = 0;
    v.durSamples = static_cast<int32_t>(std::ceil((v.dur + 0.02f) * s_sr));
    v.envN = std::max<int32_t>(2, static_cast<int32_t>(std::lround(v.dur * s_sr)));
    v.env = 0.0f;

    v.x[0] = v.x[1] = ODE_X0;
    v.y[0] = v.y[1] = 0.0f;
    v.srcHpX[0] = v.srcHpX[1] = v.srcHpY[0] = v.srcHpY[1] = 0.0f;
    v.noiseHpX[0] = v.noiseHpX[1] = v.noiseHpY[0] = v.noiseHpY[1] = 0.0f;
    v.dcX = v.dcY = v.lpY = 0.0f;
    v.tract[0].reset();
    v.tract[1].reset();
    v.tractHarm[0].reset();
    v.tractHarm[1].reset();

    // Formants (fixed in Hz per note)
    v.nFormants = full ? (syl->nFormants > FORMANT_MAX ? FORMANT_MAX : syl->nFormants) : 0;
    if (v.nFormants > 0) {
        const FormantData* fmts = &ALL_FORMANTS[syl->formantOffset];
        for (int k = 0; k < v.nFormants; k++) {
            v.formantGain[k] = fmts[k].gain;
            for (int side = 0; side < 2; side++) {
                v.formantFilters[side][k].reset();
                v.formantFilters[side][k].setBandpass(fmts[k].hz, fmts[k].q, s_sr);
                v.noiseFormantFilters[side][k].reset();
                v.noiseFormantFilters[side][k].setBandpass(fmts[k].hz, fmts[k].q, s_sr);
            }
        }
    }

    // Turbulence & roughness streams
    uint32_t stream = s_streamCounter++;
    v.roughCoeff = std::exp(-2.0f * kPi * ROUGH_LP_HZ / s_sr);
    v.roughScale = std::sqrt(3.0f) * std::sqrt((1.0f + v.roughCoeff) / (1.0f - v.roughCoeff));
    for (int side = 0; side < 2; side++) {
        uint32_t s = side == 0 ? stream : (stream + 1024u);
        v.noiseRng[side].enabled = false;
        v.roughRng[side].enabled = false;
        if (v.noise > 0.0f) v.noiseRng[side].seed(s * 4u + 1u);
        if (v.rough > 0.0f) v.roughRng[side].seed(s * 4u + 2u);
        v.roughLp[side] = 0.0f;
    }

    // Respiration dynamics
    v.hasResp = false;
    if (full && syl->respIdx >= 0) {
        computeRespiration(v, ALL_RESPIRATIONS[syl->respIdx]);
    }

    // Coupled two-voice trachea
    v.hasCoupled = false;
    if (full && syl->voicesIdx >= 0) {
        const CoupledVoiceData& cv = ALL_COUPLED_VOICES[syl->voicesIdx];
        v.hasCoupled = true;
        v.nContourB = cv.nContour > MAX_CONTOUR ? MAX_CONTOUR : cv.nContour;
        const ContourPoint* cb = &ALL_CONTOURS[cv.contourOffset];
        for (int i = 0; i < v.nContourB; i++) {
            v.contBT[i] = cb[i].t;
            v.contBLog[i] = std::log(std::max(1.0f, cb[i].hz)) + logPitch;
        }
        v.gammaB = std::min(150000.0f, std::max(1200.0f, cv.gamma * voicing.pitchMul));
        v.oversampleB = oversampleForGamma(v.gammaB);
        v.dtB = 1.0f / (s_sr * static_cast<float>(v.oversampleB));
        v.coupledLevel = cv.level;
        v.coupledRefl = cv.refl;
        v.coupledBetaInj = cv.betaInj;
        v.piDelay = (2.0f * cv.tracheaCm * s_sr) / SOUND_SPEED_CM_S;
        v.piRingLen = static_cast<int>(std::floor(v.piDelay)) + 2;
        v.piRing.assign(static_cast<size_t>(v.piRingLen), 0.0f);
    }

    v.f0 = contourHzAt(v.contT, v.contLog, v.nContour, 0.0f);
    v.active = true;
    return true;
}

void syrinxPanicLocked() {
    for (auto& v : s_voices) {
        v.active = false;
        v.killing = false;
        v.killGain = 1.0f;
    }
    s_activeVoiceCount.store(0, std::memory_order_relaxed);
}

void syrinxSoftPanicLocked() {
    for (auto& v : s_voices) {
        if (v.active) v.killing = true;
    }
}

int activeVoicesLocked() {
    int n = 0;
    for (const auto& v : s_voices) {
        if (v.active && !v.killing) n++;
    }
    return n;
}

float spread(int index, float phase) {
    float x = (index + 1) * GOLDEN + phase;
    return (x - std::floor(x)) * 2.0f - 1.0f;
}

uint32_t fnv1a(int speciesIdx, int index) {
    uint32_t h = 0x811c9dc5u;
    char buf[24];
    std::snprintf(buf, sizeof(buf), "%d#%d", speciesIdx, index);
    for (const char* p = buf; *p; p++) {
        h ^= static_cast<uint8_t>(*p);
        h *= 0x01000193u;
    }
    return h;
}

float mulberry32(uint32_t& a) {
    a += 0x6d2b79f5u;
    uint32_t t = (a ^ (a >> 15)) * (1u | a);
    t = (t + ((t ^ (t >> 7)) * (61u | t))) ^ t;
    return static_cast<float>((t ^ (t >> 14))) / 4294967296.0f;
}

void makeIndividual(Individual& b, int speciesIdx, int index, int tag) {
    uint32_t state = fnv1a(speciesIdx, index);
    b.species = static_cast<uint16_t>(speciesIdx);
    b.tag = static_cast<uint8_t>(tag);
    b.pitchCents = spread(index, 0.0f) * 90.0f;
    b.vibScale = 1.0f + spread(index, 0.37f) * 0.18f;
    b.durScale = 1.0f + (mulberry32(state) * 2.0f - 1.0f) * 0.09f;
    b.levelScale = 1.0f + (mulberry32(state) * 2.0f - 1.0f) * 0.12f;
    b.amScale = 1.0f + (mulberry32(state) * 2.0f - 1.0f) * 0.10f;
    b.harmonicScale = 1.0f + (mulberry32(state) * 2.0f - 1.0f) * 0.22f;
    b.pan = spread(tag, 0.23f) * 0.65f;
}

void reseedRosterLocked() {
    s_rosterN = 0;
    if (s_slot == 0) {
        int want = std::clamp(s_flockSize, 2, ALL_BIRDS_SPECIES);
        int n = FULL_SPECIES_COUNT < want ? FULL_SPECIES_COUNT : want;
        for (int k = 0; k < n; k++) {
            int sp = static_cast<int>(frand() * FULL_SPECIES_COUNT) % FULL_SPECIES_COUNT;
            for (int i = 0; i < BIRDS_PER_SPECIES_ALL; i++) {
                makeIndividual(s_roster[s_rosterN], sp, i, s_rosterN);
                s_rosterN++;
            }
        }
    } else {
        for (int i = 0; i < BIRDS_PER_SPECIES; i++) {
            makeIndividual(s_roster[s_rosterN], s_slot - 1, i, s_rosterN);
            s_rosterN++;
        }
    }
}

void startSongLocked(uint8_t songIdx, const Individual& bird, float gain, uint32_t delayMs) {
    for (auto& p : s_players) {
        if (p.active) continue;
        p.active = true;
        p.songIdx = songIdx;
        p.pos = 0;
        p.bird = bird;
        p.gain = gain;
        p.nextAt = nowMs() + delayMs;
        return;
    }
}

int conspecificLocked(int rosterIdx) {
    uint16_t sp = s_roster[rosterIdx].species;
    int candidates[ROSTER_MAX];
    int n = 0;
    for (int i = 0; i < s_rosterN; i++) {
        if (i != rosterIdx && s_roster[i].species == sp) candidates[n++] = i;
    }
    if (!n) return -1;
    return candidates[static_cast<int>(frand() * n) % n];
}

void rollRosterLocked() {
    if (s_slot != 0 || s_rosterN < BIRDS_PER_SPECIES_ALL) return;
    int pair = static_cast<int>(frand() * (s_rosterN / BIRDS_PER_SPECIES_ALL));
    int base = pair * BIRDS_PER_SPECIES_ALL;
    for (auto& p : s_players) {
        if (p.active && p.bird.tag >= base && p.bird.tag < base + BIRDS_PER_SPECIES_ALL) return;
    }
    int sp = static_cast<int>(frand() * FULL_SPECIES_COUNT) % FULL_SPECIES_COUNT;
    for (int i = 0; i < BIRDS_PER_SPECIES_ALL; i++) {
        makeIndividual(s_roster[base + i], sp, i, base + i);
    }
}

void scheduleSongLocked(uint32_t atMs) {
    if (!s_rosterN) return;
    if (s_slot == 0 && frand() < ROSTER_ROLL_CHANCE) rollRosterLocked();
    uint32_t now = nowMs();
    uint32_t delay = static_cast<int32_t>(atMs - now) > 0 ? (atMs - now) : 0;

    int birdIdx = static_cast<int>(frand() * s_rosterN) % s_rosterN;
    const FullSpeciesData* sp = &FULL_SPECIES[s_roster[birdIdx].species];
    if (!sp->nSongs) return;
    uint8_t song = static_cast<uint8_t>(frand() * sp->nSongs);
    startSongLocked(song, s_roster[birdIdx], 0.45f + frand() * 0.5f, delay);

    if (frand() < ANSWER_CHANCE) {
        int rival = conspecificLocked(birdIdx);
        if (rival >= 0) {
            const FullSpeciesData* rsp = &FULL_SPECIES[s_roster[rival].species];
            uint8_t answer = static_cast<uint8_t>(frand() * rsp->nSongs);
            startSongLocked(answer, s_roster[rival], 0.6f,
                            delay + 400 + static_cast<uint32_t>(frand() * 900.0f));
        }
    }
}

void pumpPlayersLocked() {
    uint32_t now = nowMs();
    for (auto& p : s_players) {
        if (!p.active || static_cast<int32_t>(now - p.nextAt) < 0) continue;
        const FullSpeciesData* sp = &FULL_SPECIES[p.bird.species];
        if (p.songIdx >= sp->nSongs) {
            p.active = false;
            continue;
        }
        const FullSongData& song = ALL_SONGS[sp->songOffset + p.songIdx];
        const uint8_t* seq = &ALL_SONG_SYLL_IDX[song.syllIdxOffset];
        const float* gaps = &ALL_SONG_GAPS[song.gapOffset];

        while (p.pos < song.n && static_cast<int32_t>(now - p.nextAt) > 250) {
            const FullSyllableData& skipped = ALL_SYLLABLES[sp->sylOffset + seq[p.pos]];
            float gap = p.pos < song.n - 1 ? gaps[p.pos] : 0.0f;
            p.nextAt += static_cast<uint32_t>(skipped.dur * p.bird.durScale * 1000.0f) +
                        static_cast<uint32_t>(gap * 1000.0f);
            p.pos++;
        }
        if (p.pos >= song.n) {
            p.active = false;
            continue;
        }
        const FullSyllableData& syl = ALL_SYLLABLES[sp->sylOffset + seq[p.pos]];
        SyrinxVoicing v;
        float wobble1 = 1.0f + (frand() * 2.0f - 1.0f) * TREMOR;
        float wobble2 = 1.0f + (frand() * 2.0f - 1.0f) * TREMOR;
        v.pitchMul = std::pow(2.0f, p.bird.pitchCents / 1200.0f) * wobble1;
        v.durScale = p.bird.durScale * wobble2;
        v.levelScale = p.bird.levelScale;
        v.amScale = p.bird.amScale;
        v.vibScale = p.bird.vibScale;
        v.harmonicScale = p.bird.harmonicScale;
        v.gain = p.gain;
        v.pan = p.bird.pan;
        v.tag = p.bird.tag;
        v.speciesIdx = static_cast<int32_t>(p.bird.species);
        syrinxNoteLocked(sp, seq[p.pos], v);

        float gap = p.pos < song.n - 1 ? gaps[p.pos] : 0.0f;
        p.nextAt += static_cast<uint32_t>(syl.dur * v.durScale * 1000.0f) +
                    static_cast<uint32_t>(gap * 1000.0f);
        p.pos++;
        if (p.pos >= song.n) p.active = false;
    }
}

void restartLocked() {
    syrinxSoftPanicLocked();
    for (auto& p : s_players) p.active = false;
    s_soloWasBusy = false;
    s_ambientImmediate = true;
    uint32_t now = nowMs();
    s_ambientUntil = now + 40;
    s_soloGapUntil = now + 40;
}

void updateSampleRateLocked(float sampleRate) {
    if (sampleRate < 8000.0f) sampleRate = 44100.0f;
    s_sr = sampleRate;
    s_invSr = 1.0f / sampleRate;
    s_dcCoeff = std::exp(-2.0f * kPi * 180.0f / s_sr);
    s_lpCoeff = 1.0f - std::exp(-2.0f * kPi * 12000.0f / s_sr);
    s_f0LogBase = std::log(CAL_INV_F0_GRID[0]);
    s_f0InvLogR = 1.0f / std::log(CAL_INV_F0_GRID[1] / CAL_INV_F0_GRID[0]);
}

} // namespace

void coreInit(float sampleRate) {
    std::lock_guard<std::mutex> lock(s_mutex);
    updateSampleRateLocked(sampleRate);
    syrinxPanicLocked();
    for (auto& p : s_players) p.active = false;
    s_slot = 0;
    s_mode = 0;
    s_enabled = true;
    reseedRosterLocked();
    s_ambientImmediate = true;
    s_ambientUntil = nowMs() + 40;
    s_soloGapUntil = nowMs() + 40;
}

void coreSetSampleRate(float sampleRate) {
    std::lock_guard<std::mutex> lock(s_mutex);
    if (std::fabs(sampleRate - s_sr) > 1.0f) {
        updateSampleRateLocked(sampleRate);
        restartLocked();
    }
}

void coreResumeClock() {
    std::lock_guard<std::mutex> lock(s_mutex);
    syrinxPanicLocked();
    for (auto& p : s_players) p.active = false;
    s_soloWasBusy = false;
    s_ambientImmediate = true;
    s_smoothVol = 0.0f;
    uint32_t now = nowMs();
    s_ambientUntil = now + 40;
    s_soloGapUntil = now + 40;
}

void coreTick() {
    std::lock_guard<std::mutex> lock(s_mutex);
    if (!s_enabled) return;
    bool all = (s_slot == 0);
    if (all || s_mode == 0) {
        float rate = all ? SONGS_PER_MINUTE_ALL : SONGS_PER_MINUTE;
        uint32_t now = nowMs();
        if (s_ambientImmediate) {
            s_ambientImmediate = false;
            s_ambientUntil = now + 40;
            scheduleSongLocked(s_ambientUntil);
        } else if (static_cast<int32_t>(now - s_ambientUntil) > 2500) {
            s_ambientUntil = now + 40;
            scheduleSongLocked(s_ambientUntil);
        }
        uint32_t horizon = now + 500;
        while (static_cast<int32_t>(s_ambientUntil - horizon) < 0) {
            float draw = 1.0f - frand();
            if (draw < 1e-6f) draw = 1e-6f;
            s_ambientUntil += static_cast<uint32_t>(-std::log(draw) * 60000.0f / rate);
            scheduleSongLocked(s_ambientUntil);
        }
    } else {
        bool busy = false;
        for (const auto& p : s_players) busy |= p.active;
        busy = busy || activeVoicesLocked() > 0;
        uint32_t now = nowMs();
        if (busy) {
            s_soloWasBusy = true;
        } else if (s_soloWasBusy) {
            s_soloWasBusy = false;
            s_soloGapUntil = now + 700;
        } else if (static_cast<int32_t>(now - s_soloGapUntil) >= 0) {
            const FullSpeciesData* sp = &FULL_SPECIES[s_slot - 1];
            if (sp->nSongs && s_rosterN) {
                startSongLocked(static_cast<uint8_t>(frand() * sp->nSongs), s_roster[0], 0.8f, 0);
                s_soloWasBusy = true;
            }
        }
    }
    pumpPlayersLocked();
}

void coreRenderStereo(float* outInterleaved, int frames, float volume) {
    std::memset(outInterleaved, 0, static_cast<size_t>(frames) * 2 * sizeof(float));

    std::lock_guard<std::mutex> lock(s_mutex);
    float peak = 0.0f;
    int activeCount = 0;
    const float killStep = 1.0f / std::max(1.0f, 0.018f * s_sr);

    for (int vi = 0; vi < kMaxVoices; vi++) {
        Voice& v = s_voices[vi];
        if (!v.active || !v.syl) continue;
        if (!v.killing) activeCount++;

        const float invDur = 1.0f / v.dur;

        for (int i = 0; i < frames; i++) {
            int32_t idx = v.pos++;
            if (idx >= v.durSamples) {
                v.active = false;
                v.killing = false;
                break;
            }

            float t = static_cast<float>(idx) * s_invSr;
            float u = std::min(1.0f, t * invDur);

            float f0 = contourHzAt(v.contT, v.contLog, v.nContour, u);
            if (v.vibRate > 0.0f && v.vibDepth > 0.0f) {
                f0 *= 1.0f + v.vibDepth * std::sin(2.0f * kPi * v.vibRate * t);
            }

            float env, pressure, drive;
            if (v.hasResp) {
                env = 1.0f;
                if (idx < v.envN) {
                    pressure = v.respPs[static_cast<size_t>(idx)];
                    drive = v.respDrive[static_cast<size_t>(idx)];
                } else {
                    pressure = 0.0f;
                    drive = 0.0f;
                }
                if (v.am > 0.0f && v.amDepth > 0.0f) {
                    pressure *= 1.0f - v.amDepth * (0.5f - 0.5f * std::cos(2.0f * kPi * v.am * t));
                }
                pressure = std::min(1.4f, std::max(0.0f, pressure));
            } else {
                env = envelopeAt(v.syl->attack, v.hold, idx, v.envN);
                float psEnv = env;
                if (v.am > 0.0f && v.amDepth > 0.0f) {
                    psEnv *= 1.0f - v.amDepth * (0.5f - 0.5f * std::cos(2.0f * kPi * v.am * t));
                }
                pressure = std::min(1.4f, std::max(0.0f, v.level * psEnv * v.timbreGain));
                drive = 1.0f;
            }

            v.f0 = f0;
            v.env = v.hasResp ? drive : env;
            float alpha = 0.05f + 0.4f * pressure;

            float f0b = v.hasCoupled ? contourHzAt(v.contBT, v.contBLog, v.nContourB, u) : 0.0f;

            if ((idx & FILTER_MASK) == 0) {
                v.tract[0].setBandpass(f0, v.tractQ, s_sr);
                if (v.hasCoupled) v.tract[1].setBandpass(f0b, v.tractQ, s_sr);
                else if (v.twoVoices) v.tract[1].setBandpass(f0 * DETUNE_TWO, v.tractQ, s_sr);
                if (v.harmonic > 0.0f) {
                    v.tractHarm[0].setBandpass(f0 * 2.0f, v.tractQ, s_sr);
                    if (v.hasCoupled) v.tractHarm[1].setBandpass(f0b * 2.0f, v.tractQ, s_sr);
                    else if (v.twoVoices) v.tractHarm[1].setBandpass(f0 * 2.0f * DETUNE_TWO, v.tractQ, s_sr);
                }
            }

            float betaClean = betaForF0(f0, pressure, v.gamma);
            float ampA = ampPP(alpha, betaClean, pressure);
            float sample = 0.0f;

            if (v.hasCoupled) {
                float pressureB = std::min(1.4f, std::max(0.0f, pressure * v.coupledLevel));
                float gpos = static_cast<float>(idx) - v.piDelay;
                float delayed = 0.0f;
                if (gpos >= 0.0f && v.piRingLen > 0) {
                    int i0 = static_cast<int>(std::floor(gpos));
                    float frac = gpos - static_cast<float>(i0);
                    delayed = v.piRing[static_cast<size_t>(i0 % v.piRingLen)] * (1.0f - frac) +
                              v.piRing[static_cast<size_t>((i0 + 1) % v.piRingLen)] * frac;
                }
                float pi = v.coupledBetaInj *
                               (std::sqrt(pressure) * (v.y[0] / v.gamma) +
                                std::sqrt(pressureB) * (v.y[1] / v.gammaB)) -
                           v.coupledRefl * delayed;
                pi = std::clamp(pi, -1.5f, 1.5f);
                v.piRing[static_cast<size_t>(idx % v.piRingLen)] = pi;
                float alphaB = 0.05f + 0.4f * pressureB;

                float betaA = clampBeta(betaClean * roughFactor(v, 0));
                float noiseHpA = 0.0f;
                float sourceA = stepOsc(v, 0, alpha - 0.4f * pi, betaA, ampA, pressure, drive,
                                        v.gamma, v.dt, v.oversample, v.fricative, noiseHpA);
                sample = filterSide(v, 0, sourceA, v.fricative, noiseHpA);

                if (v.coupledLevel > 0.0f) {
                    float betaCleanB = betaForF0(f0b, pressureB, v.gammaB);
                    float ampB = ampPP(alphaB, betaCleanB, pressureB);
                    float betaB = clampBeta(betaCleanB * roughFactor(v, 1));
                    float noiseHpB = 0.0f;
                    float sourceB = stepOsc(v, 1, alphaB - 0.4f * pi, betaB, ampB, pressureB, drive,
                                            v.gammaB, v.dtB, v.oversampleB, v.fricative, noiseHpB);
                    float filteredB = filterSide(v, 1, sourceB, v.fricative, noiseHpB);
                    sample = 0.5f * sample + 0.5f * filteredB;
                }
            } else {
                float betaA = clampBeta(betaClean * roughFactor(v, 0));
                float noiseHpA = 0.0f;
                float sourceA = stepOsc(v, 0, alpha, betaA, ampA, pressure, drive,
                                        v.gamma, v.dt, v.oversample, v.fricative, noiseHpA);
                sample = filterSide(v, 0, sourceA, v.fricative, noiseHpA);

                if (v.twoVoices) {
                    float betaCleanB = betaForF0(f0 * DETUNE_TWO, pressure, v.gamma);
                    float ampB = ampPP(alpha, betaCleanB, pressure);
                    float betaB = clampBeta(betaCleanB * roughFactor(v, 1));
                    float noiseHpB = 0.0f;
                    float sourceB = stepOsc(v, 1, alpha, betaB, ampB, pressure, drive,
                                            v.gamma, v.dt, v.oversample, v.fricative, noiseHpB);
                    float filteredB = filterSide(v, 1, sourceB, v.fricative, noiseHpB);
                    sample = 0.5f * sample + 0.5f * filteredB;
                }
            }

            float hp = sample - v.dcX + s_dcCoeff * v.dcY;
            v.dcX = sample;
            v.dcY = hp;
            v.lpY += s_lpCoeff * (hp - v.lpY);

            float value = v.lpY * v.gain * env;
            if (v.killing) {
                v.killGain -= killStep;
                if (v.killGain <= 0.0f) {
                    v.killGain = 0.0f;
                    v.active = false;
                    v.killing = false;
                    break;
                }
                value *= v.killGain;
            }
            outInterleaved[i * 2] += value * v.panL;
            outInterleaved[i * 2 + 1] += value * v.panR;
            float av = std::fabs(value);
            if (av > peak) peak = av;
        }
    }

    const float targetVol = std::clamp(volume, 0.0f, 1.0f);
    const float volAlpha = 1.0f - std::exp(-1.0f / std::max(1.0f, 0.012f * s_sr));
    for (int i = 0; i < frames; i++) {
        s_smoothVol += (targetVol - s_smoothVol) * volAlpha;
        outInterleaved[i * 2] = fastTanh(outInterleaved[i * 2] * MIX_DRIVE) * MIX_TRIM * s_smoothVol;
        outInterleaved[i * 2 + 1] = fastTanh(outInterleaved[i * 2 + 1] * MIX_DRIVE) * MIX_TRIM * s_smoothVol;
    }

    float prevLevel = s_lastLevel.load(std::memory_order_relaxed);
    s_lastLevel.store(std::max(prevLevel * 0.9f, peak), std::memory_order_relaxed);
    s_activeVoiceCount.store(activeCount, std::memory_order_relaxed);
}

void corePanic() {
    std::lock_guard<std::mutex> lock(s_mutex);
    syrinxPanicLocked();
}

void coreSetSlot(int slot) {
    std::lock_guard<std::mutex> lock(s_mutex);
    int n = FULL_SPECIES_COUNT + 1;
    s_slot = ((slot % n) + n) % n;
    restartLocked();
    reseedRosterLocked();
}

int coreGetSlot() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_slot;
}

int coreGetSlotCount() { return FULL_SPECIES_COUNT + 1; }
int coreGetSpeciesCount() { return FULL_SPECIES_COUNT; }

const char* coreGetLabel() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_slot == 0 ? "ALL BIRDS" : FULL_SPECIES[s_slot - 1].common;
}

const char* coreGetSpeciesName(int speciesIdx) {
    if (speciesIdx < 0 || speciesIdx >= FULL_SPECIES_COUNT) return "";
    return FULL_SPECIES[speciesIdx].common;
}

void coreGetSpeciesMeta(int speciesIdx, int* outSyllables, int* outSongs) {
    if (speciesIdx < 0 || speciesIdx >= FULL_SPECIES_COUNT) {
        if (outSyllables) *outSyllables = 0;
        if (outSongs) *outSongs = 0;
        return;
    }
    if (outSyllables) *outSyllables = FULL_SPECIES[speciesIdx].nSyllables;
    if (outSongs) *outSongs = FULL_SPECIES[speciesIdx].nSongs;
}

void coreSetMode(int mode) {
    std::lock_guard<std::mutex> lock(s_mutex);
    int clamped = mode == 1 ? 1 : 0;
    if (clamped == s_mode || s_slot == 0) return;
    s_mode = clamped;
    restartLocked();
}

int coreGetMode() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_mode;
}

void coreSetEnabled(bool on) {
    std::lock_guard<std::mutex> lock(s_mutex);
    s_enabled = on;
    if (!on) {
        syrinxSoftPanicLocked();
        for (auto& p : s_players) p.active = false;
    } else {
        restartLocked();
    }
}

bool coreGetEnabled() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_enabled;
}

void coreSetFullPhysics(bool on) {
    std::lock_guard<std::mutex> lock(s_mutex);
    if (s_fullPhysics == on) return;
    s_fullPhysics = on;
    restartLocked();
}

bool coreGetFullPhysics() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_fullPhysics;
}

int coreGetRosterSize() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_rosterN;
}

int coreGetRosterSpecies(int32_t* outSpecies, int maxCount) {
    if (!outSpecies || maxCount <= 0) return 0;
    std::lock_guard<std::mutex> lock(s_mutex);
    int n = 0;
    for (int i = 0; i < s_rosterN && n < maxCount; i++) {
        int32_t sp = static_cast<int32_t>(s_roster[i].species);
        bool seen = false;
        for (int j = 0; j < n; j++) {
            if (outSpecies[j] == sp) {
                seen = true;
                break;
            }
        }
        if (!seen) outSpecies[n++] = sp;
    }
    return n;
}

void coreSetFlockSize(int count) {
    std::lock_guard<std::mutex> lock(s_mutex);
    int clamped = std::clamp(count, 2, ALL_BIRDS_SPECIES);
    s_flockSize = clamped;
    if (s_slot == 0) {
        restartLocked();
        reseedRosterLocked();
    }
}

int coreGetFlockSize() {
    std::lock_guard<std::mutex> lock(s_mutex);
    return s_flockSize;
}

int coreGetActiveVoices() {
    return s_activeVoiceCount.load(std::memory_order_relaxed);
}

float coreGetLastLevel() {
    return s_lastLevel.load(std::memory_order_relaxed);
}

int coreSnapshot(LbVoiceSnapshot* out, int maxCount) {
    if (!out || maxCount <= 0) return 0;
    std::lock_guard<std::mutex> lock(s_mutex);
    int n = 0;
    constexpr size_t kIslandLen = sizeof(GALAXY_ISLAND) / sizeof(GALAXY_ISLAND[0]);
    for (const auto& v : s_voices) {
        if (n >= maxCount) break;
        if (!v.active || v.killing) continue;
        LbVoiceSnapshot& dst = out[n++];
        dst.f0 = v.f0;
        dst.env = v.env;
        dst.tag = v.tag;
        dst.speciesIdx = v.speciesIdx;
        if (v.speciesIdx >= 0 && static_cast<size_t>(v.speciesIdx + 1) < kIslandLen) {
            const GalaxyPoint& pt = GALAXY[GALAXY_ISLAND[v.speciesIdx]];
            dst.gx = static_cast<float>(pt.x) * GALAXY_SCALE;
            dst.gy = static_cast<float>(pt.y) * GALAXY_SCALE;
            dst.gz = static_cast<float>(pt.z) * GALAXY_SCALE;
        } else {
            dst.gx = dst.gy = dst.gz = 0.0f;
        }
    }
    return n;
}

} // namespace lyrebird
