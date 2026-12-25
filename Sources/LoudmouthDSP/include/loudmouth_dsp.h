// The part of Loudmouth that runs on Core Audio's real-time thread.
// Plain C: no allocation, no locks and no Swift runtime after lm_dsp_create.

#ifndef LOUDMOUTH_DSP_H
#define LOUDMOUTH_DSP_H

#include <stdbool.h>
#include <stdint.h>

#if defined(__APPLE__)
#include <CoreAudio/CoreAudio.h>
#include <dispatch/dispatch.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif

#if defined(__clang__)
#pragma clang assume_nonnull begin
#else
#define _Nullable
#endif

#define LM_BANDS 10

typedef struct lm_dsp lm_dsp;

typedef struct {
    float gain;             // 0 is silent, 1 is unchanged, 4 is the loudest boost
    bool eq_on;
    float bands[LM_BANDS];  // dB, -12 to 12
    bool boost;             // raises the quiet parts, before the gain
} lm_params;

typedef struct {
    float peak;        // loudest output sample since the last read
    float reduction;   // lowest limiter gain since the last read, 1 when idle
    bool heard;        // a sample that was not zero has arrived since creation
    uint64_t frames;   // frames processed since creation
} lm_stats;

// Centre frequencies of the bands, in Hz.
extern const float lm_band_hz[LM_BANDS];

// NULL when the sample rate is out of range or memory is short.
lm_dsp *_Nullable lm_dsp_create(double sample_rate, const lm_params *initial);
void lm_dsp_destroy(lm_dsp *_Nullable dsp);

// One control thread at a time. The audio thread picks the change up on its next buffer.
void lm_dsp_set(lm_dsp *dsp, const lm_params *params);
lm_stats lm_dsp_read_stats(lm_dsp *dsp);
uint64_t lm_dsp_frames(lm_dsp *dsp);

// The automatic preamp for a curve of LM_BANDS values, in dB, zero or below. It evens out the
// loudness, not the peaks, which are the limiter's work.
float lm_preamp_db(const float *bands, double sample_rate);

// Audio thread. Strides are in samples. in_r may equal in_l. out_r may be NULL for mono.
void lm_dsp_process(lm_dsp *dsp,
                    const float *in_l, const float *in_r, uint32_t in_stride,
                    float *out_l, float *_Nullable out_r, uint32_t out_stride_l, uint32_t out_stride_r,
                    uint32_t frames);

// Audio thread. Notes the level of a sound that is not played, for a meter.
void lm_dsp_listen(lm_dsp *dsp, const float *in_l, const float *in_r, uint32_t in_stride, uint32_t frames);

#if defined(__APPLE__)
typedef struct lm_io lm_io;

// Connects a DSP to a device that holds a tap. `left` and `right` are output channels counted
// from 0 over all buffers, and are equal on a mono device. With `play` false the tap is read but
// nothing is played. `heard` runs once on `queue`, when the first sound arrives.
//
// `silent` runs after `patience` seconds without a single sample from the start, or after one
// second once there has been sound. While the silence lasts it runs again each time its length doubles.
lm_io *_Nullable lm_io_create(lm_dsp *dsp, uint32_t left, uint32_t right, bool play, double rate, double patience,
                              dispatch_queue_t queue, dispatch_block_t heard, dispatch_block_t silent);
bool lm_io_has_heard(lm_io *io);
bool lm_io_is_silent(lm_io *io);
void lm_io_destroy(lm_io *_Nullable io);
OSStatus lm_io_attach(lm_io *io, AudioObjectID device, AudioDeviceIOProcID _Nullable *_Nonnull proc);

// Turns every input stream but the last off for this callback. Without it, a headset's
// microphone would open and Bluetooth headphones would drop to call quality.
OSStatus lm_io_use_only_tap(AudioObjectID device, AudioDeviceIOProcID proc);

typedef struct {
    double cpu_seconds;
    uint64_t memory_bytes;
    uint64_t wakeups;
} lm_usage;

lm_usage lm_own_usage(void);
#endif

#if defined(__clang__)
#pragma clang assume_nonnull end
#endif

#ifdef __cplusplus
}
#endif

#endif
