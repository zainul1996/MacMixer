#include "Render.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct MMRender {
    _Atomic float target;
    _Atomic float peak;
    _Atomic unsigned callbacks;
    _Atomic bool failed;
    float current;
    float step;
};

MMRender *mm_create(float gain, double rate) {
    MMRender *r = calloc(1, sizeof(*r));
    if (r) {
        r->current = gain;
        r->target = gain;
        r->step = 1.0f / (float)(rate * 0.008);
    }
    return r;
}

void mm_gain(MMRender *r, float gain) { atomic_store_explicit(&r->target, gain, memory_order_relaxed); }
void mm_destroy(MMRender *r) { free(r); }
bool mm_failed(MMRender *r) { return r->failed; }
unsigned mm_callbacks(MMRender *r) { return r->callbacks; }
float mm_peak(MMRender *r) { return atomic_exchange_explicit(&r->peak, 0, memory_order_relaxed); }

// The aggregate must have exactly one input (the stereo tap) and one mono/stereo output.
// Never try to guess which buffer belongs to a tap on an unfamiliar route.
OSStatus mm_process(AudioObjectID device, const AudioTimeStamp *now,
                    const AudioBufferList *input, const AudioTimeStamp *inputTime,
                    AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    MMRender *r = context;
    if (input->mNumberBuffers != 1 || output->mNumberBuffers != 1) goto invalid;
    const AudioBuffer *src = &input->mBuffers[0];
    AudioBuffer *dst = &output->mBuffers[0];
    unsigned channels = dst->mNumberChannels;
    if (!src->mData || !dst->mData || src->mNumberChannels != 2 ||
        (channels != 1 && channels != 2) || src->mDataByteSize % 8) goto invalid;
    unsigned frames = src->mDataByteSize / 8;
    if (!frames || frames * channels * sizeof(float) != dst->mDataByteSize) goto invalid;
    const float *in = src->mData;
    float *out = dst->mData;
    float target = atomic_load_explicit(&r->target, memory_order_relaxed);
    float gain = r->current, peak = 0;
    for (unsigned i = 0; i < frames; ++i) {
        gain += fminf(r->step, fmaxf(-r->step, target - gain));
        float left = in[2*i], right = in[2*i+1];
        peak = fmaxf(peak, fmaxf(fabsf(left), fabsf(right)));
        if (channels == 1) out[i] = (left + right) * 0.5f * gain;
        else {
            out[2*i] = left * gain;
            out[2*i+1] = right * gain;
        }
    }
    r->current = gain;
    if (peak > atomic_load_explicit(&r->peak, memory_order_relaxed))
        atomic_store_explicit(&r->peak, peak, memory_order_relaxed);
    atomic_fetch_add_explicit(&r->callbacks, 1, memory_order_relaxed);
    return noErr;
invalid:
    for (unsigned i = 0; i < output->mNumberBuffers; ++i) {
        AudioBuffer *buffer = &output->mBuffers[i];
        if (buffer->mData) memset(buffer->mData, 0, buffer->mDataByteSize);
    }
    atomic_store_explicit(&r->failed, true, memory_order_relaxed);
    return noErr;
}
