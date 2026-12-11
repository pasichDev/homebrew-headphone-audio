#include "AudioProcessing.h"
#include <assert.h>
#include <math.h>
#include <string.h>

static void Put(uint8_t *out, int32_t x) {
    out[0] = (uint8_t)x;
    out[1] = (uint8_t)((uint32_t)x >> 8);
    out[2] = (uint8_t)((uint32_t)x >> 16);
}

static int32_t Get(const uint8_t *p) {
    int32_t x = p[0] | (p[1] << 8) | (p[2] << 16);
    return x >= 0x800000 ? x - 0x1000000 : x;
}

static double GainResponse(double frequency, double gain) {
    HAEqualizer eq;
    HAEQInitialize(&eq, 48000);
    HAEQSetBand(&eq, (HAEQBand){1000, gain, 1});
    double inputEnergy = 0, outputEnergy = 0;
    uint8_t pcm[6 * 48] = {0};
    for (unsigned chunk = 0; chunk < 250; chunk++) {
        for (unsigned i = 0; i < 48; i++) {
            double phase = 2 * acos(-1.0) * (48 * chunk + i) * frequency / 48000;
            int32_t sample = (int32_t)lrint(500000 * sin(phase));
            Put(pcm + 6*i, sample);
            if (chunk >= 50) inputEnergy += (double)sample * sample;
        }
        HAEQProcess(&eq, pcm, 48);
        for (unsigned i = 0; i < 48; i++) {
            assert(Get(pcm + 6*i + 3) == 0);
            int32_t sample = Get(pcm + 6*i);
            if (chunk >= 50) outputEnergy += (double)sample * sample;
        }
    }
    return 10 * log10(outputEnergy / inputEnergy);
}

int main(void) {
    HAEqualizer eq;
    HAEQInitialize(&eq, 48000);
    uint8_t original[] = {0xff,0xff,0x7f,0,0,0x80,1,0,0,0xff,0xff,0xff};
    uint8_t pcm[sizeof(original)];
    memcpy(pcm, original, sizeof(pcm));
    HAEQProcess(&eq, pcm, sizeof(pcm)/6);
    assert(memcmp(original, pcm, sizeof(pcm)) == 0);
    HAPCMGain gain = {.current = 1, .target = 1};
    HAApplyGain(&gain, pcm, sizeof(pcm)/6);
    assert(memcmp(original, pcm, sizeof(pcm)) == 0);
    HASetGain(&gain, 0.5, 0);
    HAApplyGain(&gain, pcm, sizeof(pcm)/6);
    assert(Get(pcm) == 4194304 && Get(pcm + 3) == -4194304);
    HASetGain(&gain, 0, 480);
    HAApplyGain(&gain, pcm, sizeof(pcm)/6);
    for (size_t i = 0; i < sizeof(pcm); i++) assert(pcm[i] == 0);
    HASetGain(&gain, 1.5, 2);
    HASetGain(&gain, NAN, 0);
    for (size_t i = 0; i < sizeof(pcm); i += 3) Put(pcm + i, 1000);
    HAApplyGain(&gain, pcm, sizeof(pcm)/6);
    assert(Get(pcm) == 500 && Get(pcm + 3) == 500 && Get(pcm + 6) == 1000 && Get(pcm + 9) == 1000);

    HAEQBand invalid = HAEQNormalizeBand((HAEQBand){NAN, INFINITY, -1});
    assert(invalid.frequencyHz == 1000 && invalid.gainDB == 0 && invalid.q == 1);
    HAEQBand capped = HAEQNormalizeBand((HAEQBand){20000, -14, 0.01});
    assert(capped.frequencyHz == 16000 && capped.gainDB == -12 && capped.q == 0.25);
    assert(fabs(GainResponse(1000, -9) + 9) < 0.05);
    assert(fabs(GainResponse(1000, 9)) < 0.05); // boosted peak with automatic headroom
    assert(GainResponse(100, 9) < -8.5);

    assert(HACaptureFramesToTrim(48000, 480, 15000, false) == 0);
    assert(HACaptureFramesToTrim(48000, 480, 19201, false) == 19201-4800);
    assert(HACaptureFramesToTrim(48000, 480, 7680, true) == 0);
    assert(HACaptureFramesToTrim(48000, 480, 7681, true) == 7681-1920);
    assert(HACaptureFramesToTrim(48000, 4096, 8192, true) == 0);
    assert(HACaptureFramesToTrim(48000, 4096, 8193, true) == 8193-4096);
    assert(HACaptureFramesToTrim(NAN, 512, 10000, true) == 0);
}
