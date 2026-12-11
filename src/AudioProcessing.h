#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    double frequencyHz;
    double gainDB;
    double q;
} HAEQBand;

typedef struct {
    bool available;
    uint64_t packetsSent;
    uint64_t blockedWrites;
    uint64_t writeFailures;
    uint64_t droppedFrames;
    double queuedMs;
} HAMediaHealth;

// A stereo peaking filter. A positive peak includes equal preamp attenuation for headroom.
typedef struct {
    double b0, b1, b2, a1, a2;
    double z1[2], z2[2];
    bool bypass;
} HAEQFilter;

typedef struct {
    HAEQBand band;
    HAEQFilter current, previous;
    unsigned transitionLeft, transitionLength;
    double rate;
} HAEqualizer;

HAEQBand HAEQDefaultBand(void);
HAEQBand HAEQNormalizeBand(HAEQBand band);
void HAEQInitialize(HAEqualizer *eq, double sampleRate);
void HAEQSetBand(HAEqualizer *eq, HAEQBand band);
void HAEQProcess(HAEqualizer *eq, uint8_t *stereoS24LE, size_t frames);

typedef struct {
    double current, target;
    size_t remaining;
} HAPCMGain;

void HASetGain(HAPCMGain *gain, double target, size_t transitionFrames);
void HAApplyGain(HAPCMGain *gain, uint8_t *stereoS24LE, size_t frames);

// The live capture consumer trims old audio only after a queue overrun.
size_t HACaptureFramesToTrim(double rate, size_t arrivalChunk, size_t queued, bool videoMode);
