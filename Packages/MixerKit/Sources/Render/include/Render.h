#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>
#pragma clang assume_nonnull begin
typedef struct MMRender MMRender;
MMRender * _Nullable mm_create(float gain, double rate);
void mm_gain(MMRender *render, float gain);
void mm_destroy(MMRender *render);
bool mm_failed(MMRender *render);
unsigned mm_callbacks(MMRender *render);
float mm_peak(MMRender *render);
OSStatus mm_process(AudioObjectID device, const AudioTimeStamp *now,
                    const AudioBufferList *input, const AudioTimeStamp *inputTime,
                    AudioBufferList *output, const AudioTimeStamp *outputTime, void * _Nullable context);
#pragma clang assume_nonnull end
