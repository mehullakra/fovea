#include "ccore.h"
#include <mach/mach_time.h>
#include <mach/mach.h>
#include <os/lock.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

// ---------------------------------------------------------------- time
static double tick_scale(void) {
    static double s = 0;
    if (s == 0) { mach_timebase_info_data_t i; mach_timebase_info(&i); s = (double)i.numer / i.denom * 1e-9; }
    return s;
}
double fv_ticks_to_sec(uint64_t t) { return (double)t * tick_scale(); }
double fv_now(void) { return (double)mach_absolute_time() * tick_scale(); }

// ---------------------------------------------------------------- input queue
// Producers (HID / GameController / AppKit threads) and one consumer (render thread).
// The critical sections are a handful of instructions; os_unfair_lock donates priority,
// so a preempted producer can never stall the render thread for a scheduler quantum.
#define CAP 16384
static fv_event ring[CAP];
static uint32_t head = 0, tail = 0;
static os_unfair_lock ring_lock = OS_UNFAIR_LOCK_INIT;
static atomic_bool enabled = false;

void fv_input_enable(bool on) { atomic_store(&enabled, on); }
void fv_input_push(double t, float dx, float dy, int32_t kind, int32_t code) {
    if (!atomic_load_explicit(&enabled, memory_order_relaxed)) return;
    os_unfair_lock_lock(&ring_lock);
    if (head - tail < CAP) {
        fv_event *e = &ring[head & (CAP - 1)];
        e->t = t; e->dx = dx; e->dy = dy; e->kind = kind; e->code = code;
        head++;
    }
    os_unfair_lock_unlock(&ring_lock);
}
int fv_input_drain(fv_event *out, int max) {
    os_unfair_lock_lock(&ring_lock);
    int n = 0;
    while (tail != head && n < max) { out[n++] = ring[tail & (CAP - 1)]; tail++; }
    os_unfair_lock_unlock(&ring_lock);
    return n;
}
void fv_input_clear(void) {
    os_unfair_lock_lock(&ring_lock); tail = head; os_unfair_lock_unlock(&ring_lock);
}

// ---------------------------------------------------------------- threads
int fv_thread_boost(void) {
    // Setting an explicit policy opts the thread out of QoS, so it keeps a fixed
    // priority on the performance cores instead of decaying under sustained load.
    struct sched_param p; int pol;
    pthread_getschedparam(pthread_self(), &pol, &p);
    p.sched_priority = 45;
    return pthread_setschedparam(pthread_self(), SCHED_RR, &p);
}
void fv_sleep_until(double t) {
    const double spin = 0.00015;
    double now = fv_now();
    if (t - now > spin) mach_wait_until((uint64_t)((t - spin) / tick_scale()));
    while (fv_now() < t) {
#if defined(__aarch64__)
        __builtin_arm_yield();
#else
        __builtin_ia32_pause();
#endif
    }
}

// ---------------------------------------------------------------- audio mixer
typedef struct { float *data; int frames; } sample;
typedef struct { const float *data; int frames; double pos; float gl, gr, rate; } voice;
typedef struct { int slot; float gain, pan, rate; } cue;
#define VOICES 40
#define CUES 256
static _Atomic(sample *) samples[FV_SLOTS];
static voice voices[VOICES];
static cue cues[CUES];
static atomic_uint cue_head = 0, cue_tail = 0;
static os_unfair_lock cue_lock = OS_UNFAIR_LOCK_INIT;
static _Atomic float volume = 0.7f;

void fv_audio_set(int slot, const float *mono, int frames) {
    if (slot < 0 || slot >= FV_SLOTS) return;
    sample *s = malloc(sizeof(sample));
    s->data = malloc(sizeof(float) * (size_t)(frames + 2)); s->frames = frames;
    memcpy(s->data, mono, sizeof(float) * (size_t)frames);
    s->data[frames] = s->data[frames + 1] = 0;
    // The previous sample may still be sounding on the audio thread, so it is
    // intentionally not freed; sounds only change when the user edits settings.
    atomic_exchange(&samples[slot], s);
}
void fv_audio_volume(float v) { atomic_store(&volume, v); }
void fv_audio_play(int slot, float gain, float pan, float rate) {
    if (slot < 0 || slot >= FV_SLOTS) return;
    os_unfair_lock_lock(&cue_lock);
    unsigned h = atomic_load_explicit(&cue_head, memory_order_relaxed);
    if (h - atomic_load_explicit(&cue_tail, memory_order_acquire) < CUES) {
        cues[h % CUES] = (cue){slot, gain, pan, rate};
        atomic_store_explicit(&cue_head, h + 1, memory_order_release);
    }
    os_unfair_lock_unlock(&cue_lock);
}
void fv_audio_render(float *L, float *R, int n) {
    memset(L, 0, sizeof(float) * (size_t)n); memset(R, 0, sizeof(float) * (size_t)n);
    unsigned t = atomic_load_explicit(&cue_tail, memory_order_relaxed);
    unsigned h = atomic_load_explicit(&cue_head, memory_order_acquire);
    for (; t != h; t++) {
        cue c = cues[t % CUES];
        sample *s = atomic_load(&samples[c.slot]);
        if (!s || s->frames == 0) continue;
        int best = 0; double prog = -1;
        for (int i = 0; i < VOICES; i++) {
            if (!voices[i].data) { best = i; break; }
            double p = voices[i].pos / voices[i].frames;
            if (p > prog) { prog = p; best = i; }
        }
        float a = (c.pan * 0.5f + 0.5f) * (float)M_PI_2;
        voices[best] = (voice){s->data, s->frames, 0, c.gain * cosf(a) * 1.414f, c.gain * sinf(a) * 1.414f, c.rate};
    }
    atomic_store_explicit(&cue_tail, t, memory_order_release);
    float vol = atomic_load(&volume);
    for (int i = 0; i < VOICES; i++) {
        voice *v = &voices[i];
        if (!v->data) continue;
        for (int k = 0; k < n; k++) {
            int p = (int)v->pos;
            if (p >= v->frames) { v->data = NULL; break; }
            float f = (float)(v->pos - p), s = v->data[p] * (1 - f) + v->data[p + 1] * f;
            L[k] += s * v->gl * vol; R[k] += s * v->gr * vol;
            v->pos += v->rate;
        }
    }
    for (int k = 0; k < n; k++) { L[k] = tanhf(L[k]); R[k] = tanhf(R[k]); }
}
