#if defined(__APPLE__)

#include "loudmouth_dsp.h"

#include <fenv.h>
#include <libproc.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <unistd.h>

#if defined(__x86_64__)
#define NO_DENORMALS FE_DFL_DISABLE_SSE_DENORMS_ENV
#else
#define NO_DENORMALS FE_DFL_DISABLE_DENORMS_ENV
#endif

struct lm_io {
    lm_dsp *dsp;
    uint32_t left, right;
    bool play;
    atomic_bool told;    // there has been sound
    uint64_t silence;    // frames since the last sound
    uint64_t report_at;  // length of silence that is worth a word
    uint64_t second;
    atomic_bool silent;
    dispatch_source_t heard, went_silent;
};

static float *channel(AudioBufferList *list, uint32_t wanted, uint32_t *stride) {
    for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
        AudioBuffer *b = &list->mBuffers[i];
        if (wanted < b->mNumberChannels) {
            *stride = b->mNumberChannels;
            return b->mData ? (float *)b->mData + wanted : NULL;
        }
        wanted -= b->mNumberChannels;
    }
    return NULL;
}

static uint32_t frames_in(const AudioBuffer *b) {
    if (!b->mData || !b->mNumberChannels) return 0;
    return b->mDataByteSize / (uint32_t)(b->mNumberChannels * sizeof(float));
}

static void silence(AudioBufferList *list) {
    for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
        if (list->mBuffers[i].mData) memset(list->mBuffers[i].mData, 0, list->mBuffers[i].mDataByteSize);
    }
}

static OSStatus io_proc(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *input,
                        const AudioTimeStamp *input_time, AudioBufferList *output,
                        const AudioTimeStamp *output_time, void *client) {
    (void)device; (void)now; (void)input_time; (void)output_time;
    lm_io *io = client;
    silence(output);
    if (input->mNumberBuffers == 0) return noErr;

    // The device's own inputs come first and the tap comes last.
    const AudioBuffer *tap = &input->mBuffers[input->mNumberBuffers - 1];
    uint32_t frames = frames_in(tap);
    for (UInt32 i = 0; i < output->mNumberBuffers; i++) {
        uint32_t room = frames_in(&output->mBuffers[i]);
        if (output->mBuffers[i].mData && room < frames) frames = room;
    }
    uint32_t stride_l = 1, stride_r = 1;
    float *out_l = channel(output, io->left, &stride_l);
    float *out_r = io->right == io->left ? NULL : channel(output, io->right, &stride_r);
    if (!out_l || frames == 0) return noErr;

    const float *in = tap->mData;
    uint32_t channels = tap->mNumberChannels;

    bool silent = true;
    for (uint32_t i = 0; i < frames * channels && silent; i++) silent = in[i] == 0;
    if (!silent) {
        io->silence = 0;
        io->report_at = io->second;
        atomic_store_explicit(&io->silent, false, memory_order_relaxed);
        if (!atomic_load_explicit(&io->told, memory_order_relaxed)) {
            atomic_store_explicit(&io->told, true, memory_order_relaxed);
            dispatch_source_merge_data(io->heard, 1);  // once in the life of the tap
        }
    } else {
        io->silence += frames;
        if (io->silence >= io->report_at) {
            io->report_at = io->silence * 2;
            atomic_store_explicit(&io->silent, true, memory_order_relaxed);
            dispatch_source_merge_data(io->went_silent, 1);
        }
    }
    if (io->play) {
        // Fading tails reach numbers so small that Intel processors slow down on them.
        fenv_t before;
        fegetenv(&before);
        fesetenv(NO_DENORMALS);
        lm_dsp_process(io->dsp, in, channels > 1 ? in + 1 : in, channels,
                       out_l, out_r, stride_l, stride_r, frames);
        fesetenv(&before);
    } else {
        lm_dsp_listen(io->dsp, in, channels > 1 ? in + 1 : in, channels, frames);
    }
    return noErr;
}

static dispatch_source_t signal_to(dispatch_queue_t queue, dispatch_block_t handler) {
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR, 0, 0, queue);
    if (!source) return NULL;
    dispatch_source_set_event_handler(source, handler);
    dispatch_resume(source);
    return source;
}

static void end_signal(dispatch_source_t source) {
    if (!source) return;
    dispatch_source_cancel(source);
    dispatch_release(source);
}

lm_io *lm_io_create(lm_dsp *dsp, uint32_t left, uint32_t right, bool play, double rate, double patience,
                    dispatch_queue_t queue, dispatch_block_t heard, dispatch_block_t silent) {
    lm_io *io = calloc(1, sizeof(lm_io));
    if (!io) return NULL;
    io->dsp = dsp;
    io->left = left;
    io->right = right;
    io->play = play;
    io->second = (uint64_t)rate;
    io->report_at = (uint64_t)(rate * patience);
    io->heard = signal_to(queue, heard);
    io->went_silent = signal_to(queue, silent);
    if (!io->heard || !io->went_silent) {
        lm_io_destroy(io);
        return NULL;
    }
    return io;
}

void lm_io_destroy(lm_io *io) {
    if (!io) return;
    end_signal(io->heard);
    end_signal(io->went_silent);
    free(io);
}

bool lm_io_has_heard(lm_io *io) { return atomic_load_explicit(&io->told, memory_order_relaxed); }
bool lm_io_is_silent(lm_io *io) { return atomic_load_explicit(&io->silent, memory_order_relaxed); }

OSStatus lm_io_attach(lm_io *io, AudioObjectID device, AudioDeviceIOProcID *proc) {
    return AudioDeviceCreateIOProcID(device, io_proc, io, proc);
}

OSStatus lm_io_use_only_tap(AudioObjectID device, AudioDeviceIOProcID proc) {
    AudioObjectPropertyAddress streams = {
        kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    OSStatus status = AudioObjectGetPropertyDataSize(device, &streams, 0, NULL, &size);
    if (status != noErr) return status;
    UInt32 count = size / sizeof(AudioStreamID);
    if (count < 2) return noErr;

    size = (UInt32)(offsetof(AudioHardwareIOProcStreamUsage, mStreamIsOn) + count * sizeof(UInt32));
    AudioHardwareIOProcStreamUsage *usage = calloc(1, size);
    if (!usage) return kAudioHardwareUnspecifiedError;
    usage->mIOProc = (void *)proc;
    usage->mNumberStreams = count;
    usage->mStreamIsOn[count - 1] = 1;
    AudioObjectPropertyAddress address = {
        kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain};
    status = AudioObjectSetPropertyData(device, &address, 0, NULL, size, usage);
    free(usage);
    return status;
}

lm_usage lm_own_usage(void) {
    lm_usage u = {0, 0, 0};
    struct rusage r;
    if (getrusage(RUSAGE_SELF, &r) == 0) {
        u.cpu_seconds = (double)(r.ru_utime.tv_sec + r.ru_stime.tv_sec)
            + (double)(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6;
    }
    struct rusage_info_v4 info;
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&info) == 0) {
        u.memory_bytes = info.ri_phys_footprint;
        u.wakeups = info.ri_interrupt_wkups + info.ri_pkg_idle_wkups;
    }
    return u;
}

#else
typedef int lm_io_is_mac_only;
#endif
