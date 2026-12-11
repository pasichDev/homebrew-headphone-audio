#include "AudioProcessing.h"
#include <math.h>

HAEQBand HAEQDefaultBand(void) { return (HAEQBand){1000, 0, 1}; }

static double Bounded(double value, double low, double high, double fallback) {
    return isfinite(value) ? fmax(low, fmin(high, value)) : fallback;
}

HAEQBand HAEQNormalizeBand(HAEQBand band) {
    return (HAEQBand){
        band.frequencyHz > 0 ? Bounded(band.frequencyHz, 40, 16000, 1000) : 1000,
        Bounded(band.gainDB, -12, 12, 0),
        band.q > 0 ? Bounded(band.q, 0.25, 8, 1) : 1
    };
}

void HAEQInitialize(HAEqualizer *eq, double sampleRate) {
    *eq = (HAEqualizer){.band = HAEQDefaultBand(), .current.bypass = true, .rate = sampleRate};
}

void HAEQSetBand(HAEqualizer *eq, HAEQBand band) {
    band = HAEQNormalizeBand(band);
    if (eq->band.frequencyHz == band.frequencyHz && eq->band.gainDB == band.gainDB && eq->band.q == band.q) return;
    eq->band = band;
    eq->previous = eq->current;
    eq->current = (HAEQFilter){.bypass = true};
    if (!isfinite(eq->rate) || eq->rate < 8000 || eq->rate > 384000) {
        eq->transitionLeft = 0;
        return;
    }
    if (band.gainDB != 0) {
        // RBJ peaking EQ, normalized by a0. Keep the center below Nyquist.
        double omega = 2 * acos(-1.0) * fmin(band.frequencyHz, 0.45 * eq->rate) / eq->rate;
        double amplitude = pow(10, band.gainDB / 40);
        double alpha = sin(omega) / (2 * band.q);
        double a0 = 1 + alpha / amplitude;
        double trim = band.gainDB > 0 ? 1 / (amplitude * amplitude) : 1;
        eq->current = (HAEQFilter){
            .b0 = trim * (1 + alpha * amplitude) / a0,
            .b1 = trim * (-2 * cos(omega)) / a0,
            .b2 = trim * (1 - alpha * amplitude) / a0,
            .a1 = -2 * cos(omega) / a0,
            .a2 = (1 - alpha / amplitude) / a0
        };
    }
    eq->transitionLength = (unsigned)(0.005 * eq->rate);
    eq->transitionLeft = eq->transitionLength;
}

static double Filter(HAEQFilter *f, unsigned channel, double sample) {
    if (f->bypass) return sample;
    double out = f->b0 * sample + f->z1[channel];
    f->z1[channel] = f->b1 * sample - f->a1 * out + f->z2[channel];
    f->z2[channel] = f->b2 * sample - f->a2 * out;
    // Avoid subnormal filter states after a long stretch of digital silence.
    if (fabs(f->z1[channel]) < 1e-20) f->z1[channel] = 0;
    if (fabs(f->z2[channel]) < 1e-20) f->z2[channel] = 0;
    return out;
}

void HAEQProcess(HAEqualizer *eq, uint8_t *stereoS24LE, size_t frames) {
    if (eq->current.bypass && eq->transitionLeft == 0) return;
    for (size_t i = 0; i < frames; i++) {
        double oldMix = eq->transitionLeft ? (double)eq->transitionLeft / eq->transitionLength : 0;
        for (unsigned ch = 0; ch < 2; ch++) {
            uint8_t *p = stereoS24LE + 6 * i + 3 * ch;
            int32_t raw = (int32_t)(p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16));
            if (raw & 0x800000) raw -= 0x1000000;
            double value = Filter(&eq->current, ch, raw);
            if (eq->transitionLeft) value += oldMix * (Filter(&eq->previous, ch, raw) - value);
            int32_t code = (int32_t)lrint(fmax(-8388608.0, fmin(8388607.0, value)));
            p[0] = (uint8_t)code;
            p[1] = (uint8_t)((uint32_t)code >> 8);
            p[2] = (uint8_t)((uint32_t)code >> 16);
        }
        if (eq->transitionLeft) eq->transitionLeft--;
    }
}

size_t HACaptureFramesToTrim(double rate, size_t arrivalChunk, size_t queued, bool videoMode) {
    if (!isfinite(rate) || rate < 8000 || rate > 384000) return 0;
    size_t chunk = arrivalChunk < (size_t)(rate * 0.1) ? arrivalChunk : (size_t)(rate * 0.1);
    size_t limit = (size_t)(rate * (videoMode ? 0.16 : 0.40));
    size_t keep = (size_t)(rate * (videoMode ? 0.04 : 0.10));
    if (videoMode) {
        if (2 * chunk > limit) limit = 2 * chunk;
        if (chunk > keep) keep = chunk;
    }
    return queued > limit ? queued - keep : 0;
}
