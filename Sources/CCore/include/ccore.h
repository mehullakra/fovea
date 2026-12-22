#ifndef CCORE_H
#define CCORE_H
#include <stdint.h>
#include <stdbool.h>

// ---------------------------------------------------------------- input queue
enum { FV_MOVE = 0, FV_FIRE_DOWN = 1, FV_FIRE_UP = 2, FV_KEY_DOWN = 3, FV_KEY_UP = 4 };
typedef struct {
    double t;        // seconds, same clock as CACurrentMediaTime
    float dx, dy;    // raw counts, +x right, +y up
    int32_t kind;
    int32_t code;
} fv_event;

void fv_input_enable(bool on);          // when off, pushes are dropped
void fv_input_push(double t, float dx, float dy, int32_t kind, int32_t code);
int  fv_input_drain(fv_event *out, int max);
void fv_input_clear(void);
double fv_now(void);
double fv_ticks_to_sec(uint64_t ticks);

// ---------------------------------------------------------------- threads
int  fv_thread_boost(void);             // fixed high priority, opted out of QoS decay
void fv_sleep_until(double t);          // mach_wait_until, then a short spin

// ---------------------------------------------------------------- audio mixer
#define FV_SLOTS 32
void fv_audio_set(int slot, const float *mono, int frames);
void fv_audio_play(int slot, float gain, float pan, float rate);
void fv_audio_volume(float v);
void fv_audio_render(float *left, float *right, int frames);
#endif
