#include "loudmouth_dsp.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define CEILING 0.999f
#define COEF_STEP 16  // frames between two steps of the EQ towards its new curve
#define TWO_PI 6.283185307179586

const float lm_band_hz[LM_BANDS] = {32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};

// Doubles: at 192 kHz a 32 Hz band is too fine for floats.
typedef struct { double b0, b1, b2, a1, a2; } coefs;
typedef struct { double z1, z2; } memory;

typedef struct {
    float gain;
    float preamp;
    bool eq_on;
    bool boost;
    coefs eq[LM_BANDS];
} target;

// Peak limiter with a short look-ahead. The lowest gain needed inside the window is held,
// released slowly, then averaged over the same window. Every value in that average is at or
// below what the delayed sample needs, so the output cannot pass the ceiling.
typedef struct {
    uint32_t size;
    uint32_t at;
    float *left, *right;       // delay lines
    float *need_value;         // sliding minimum, kept in rising order
    uint64_t *need_time;
    uint32_t need_head, need_count;
    float *held;               // values being averaged
    double held_sum;
    float env;
    float release;
    uint64_t now;
} limiter;

struct lm_dsp {
    double rate;

    // Triple buffer: the control thread fills `writing`, the audio thread owns `reading`,
    // and `shared` holds the third slot plus a flag that says it is new.
    target slots[3];
    atomic_uint shared;
    unsigned writing, reading;

    float gain;
    float preamp;
    float smooth;
    float coef_smooth;
    coefs eq[LM_BANDS];
    memory mem[LM_BANDS][2];
    bool eq_running;
    uint32_t coef_wait;

    // Boost follows the level and lifts what is below it.
    bool boost_running;
    float level;               // mean square
    float level_up, level_down;
    float boost, boost_to;
    float boost_up;
    uint32_t boost_wait;

    uint32_t quiet;
    bool resting;
    limiter lim;

    _Atomic float peak;
    _Atomic float reduction;
    atomic_bool heard;
    atomic_ullong frames;
};

#define FRESH 4u

static const coefs unity = {1, 0, 0, 0, 0};

static coefs peaking(double hz, double db, double rate) {
    if (db == 0 || hz >= rate * 0.45) return unity;
    const double q = 1.41;
    double a = pow(10, db / 40);
    double w = TWO_PI * hz / rate;
    double alpha = sin(w) / (2 * q);
    double c = cos(w);
    double a0 = 1 + alpha / a;
    coefs r = {
        (1 + alpha * a) / a0, -2 * c / a0, (1 - alpha * a) / a0,
        -2 * c / a0, (1 - alpha / a) / a0,
    };
    return r;
}

static double magnitude_squared(coefs k, double w) {
    double c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w);
    double nr = k.b0 + k.b1 * c1 + k.b2 * c2, ni = k.b1 * s1 + k.b2 * s2;
    double dr = 1 + k.a1 * c1 + k.a2 * c2, di = k.a1 * s1 + k.a2 * s2;
    return (nr * nr + ni * ni) / (dr * dr + di * di);
}

static float clamp(float v, float low, float high) {
    if (!(v >= low)) return low;  // also catches NaN
    return v > high ? high : v;
}

// Keeps the loudness of music about the same, so a preset changes the tone and not the volume.
// Lowering by the highest band instead would never touch the limiter, but it made every preset
// several dB quieter than no EQ at all.
float lm_preamp_db(const float *bands, double rate) {
    coefs k[LM_BANDS];
    for (int i = 0; i < LM_BANDS; i++) k[i] = peaking(lm_band_hz[i], clamp(bands[i], -12, 12), rate);
    double sum = 0, total = 0;
    const int steps = 240;
    double high = fmin(20000, rate * 0.49);
    for (int s = 0; s <= steps; s++) {
        double hz = 20 * pow(high / 20, (double)s / steps);
        double m = 1;
        for (int i = 0; i < LM_BANDS; i++) m *= magnitude_squared(k[i], TWO_PI * hz / rate);
        // Music has about the same energy in each octave up to a few kHz, and deep bass is hardly heard.
        double weight = 1 / (1 + pow(60 / hz, 4)) / (1 + pow(hz / 4000, 2));
        sum += weight * m;
        total += weight;
    }
    return (float)fmin(0, -10 * log10(sum / total));
}

static void fill(target *t, const lm_params *p, double rate) {
    t->gain = clamp(p->gain, 0, 4);
    t->boost = p->boost;
    t->eq_on = false;
    t->preamp = 1;
    for (int i = 0; i < LM_BANDS; i++) {
        float db = p->eq_on ? clamp(p->bands[i], -12, 12) : 0;
        if (db != 0) t->eq_on = true;
        t->eq[i] = peaking(lm_band_hz[i], db, rate);
    }
    if (t->eq_on) t->preamp = powf(10, lm_preamp_db(p->bands, rate) / 20);
}

static bool limiter_init(limiter *l, double rate) {
    l->size = (uint32_t)(rate * 0.0015);
    if (l->size < 8) l->size = 8;
    l->left = calloc(l->size, sizeof(float));
    l->right = calloc(l->size, sizeof(float));
    l->need_value = calloc(l->size, sizeof(float));
    l->need_time = calloc(l->size, sizeof(uint64_t));
    l->held = calloc(l->size, sizeof(float));
    if (!l->left || !l->right || !l->need_value || !l->need_time || !l->held) return false;
    for (uint32_t i = 0; i < l->size; i++) l->held[i] = 1;
    l->held_sum = l->size;
    l->env = 1;
    l->release = 1 - (float)exp(-1 / (rate * 0.080));
    return true;
}

static inline float limiter_step(limiter *l, float *x, float *y) {
    float loud = fmaxf(fabsf(*x), fabsf(*y));
    float need = loud > CEILING ? CEILING / loud : 1;

    if (l->need_count && l->need_time[l->need_head] + l->size <= l->now) {
        l->need_head = (l->need_head + 1) % l->size;
        l->need_count--;
    }
    while (l->need_count) {
        uint32_t last = (l->need_head + l->need_count - 1) % l->size;
        if (l->need_value[last] < need) break;
        l->need_count--;
    }
    uint32_t slot = (l->need_head + l->need_count) % l->size;
    l->need_value[slot] = need;
    l->need_time[slot] = l->now++;
    l->need_count++;

    float lowest = l->need_value[l->need_head];
    l->env = lowest < l->env ? lowest : fminf(lowest, l->env + (lowest - l->env) * l->release);
    if (l->env > 0.99999f) l->env = lowest;

    l->held_sum += (double)l->env - l->held[l->at];
    l->held[l->at] = l->env;
    l->left[l->at] = *x;
    l->right[l->at] = *y;
    if (++l->at == l->size) {
        l->at = 0;
        double sum = 0;  // start again from the exact sum, so rounding never builds up
        for (uint32_t i = 0; i < l->size; i++) sum += l->held[i];
        l->held_sum = sum;
    }
    float g = fminf(1, (float)(l->held_sum / l->size));
    *x = clamp(l->left[l->at] * g, -1, 1);
    *y = clamp(l->right[l->at] * g, -1, 1);
    return g;
}

lm_dsp *lm_dsp_create(double rate, const lm_params *initial) {
    if (!(rate >= 8000 && rate <= 768000)) return NULL;
    lm_dsp *d = calloc(1, sizeof(lm_dsp));
    if (!d) return NULL;
    d->rate = rate;
    if (!limiter_init(&d->lim, rate)) {
        lm_dsp_destroy(d);
        return NULL;
    }
    fill(&d->slots[0], initial, rate);
    d->slots[1] = d->slots[2] = d->slots[0];
    d->reading = 0;
    d->writing = 1;
    atomic_init(&d->shared, 2u);
    // Start at the chosen volume, so a quiet app never begins loud. A boost still ramps up.
    d->gain = fminf(1, d->slots[0].gain);
    d->preamp = d->slots[0].preamp;
    memcpy(d->eq, d->slots[0].eq, sizeof d->eq);
    d->eq_running = d->slots[0].eq_on;
    d->boost_running = d->slots[0].boost;
    d->boost = d->boost_to = 1;
    d->smooth = 1 - (float)exp(-1 / (rate * 0.010));
    d->level_up = 1 - (float)exp(-1 / (rate * 0.005));
    d->level_down = 1 - (float)exp(-1 / (rate * 0.100));
    d->boost_up = 1 - (float)exp(-1 / (rate * 0.300));
    d->coef_smooth = 1 - (float)exp(-COEF_STEP / (rate * 0.010));
    atomic_init(&d->reduction, 1.0f);
    return d;
}

void lm_dsp_destroy(lm_dsp *d) {
    if (!d) return;
    free(d->lim.left);
    free(d->lim.right);
    free(d->lim.need_value);
    free(d->lim.need_time);
    free(d->lim.held);
    free(d);
}

void lm_dsp_set(lm_dsp *d, const lm_params *p) {
    fill(&d->slots[d->writing], p, d->rate);
    d->writing = atomic_exchange_explicit(&d->shared, d->writing | FRESH, memory_order_acq_rel) & 3u;
}

uint64_t lm_dsp_frames(lm_dsp *d) { return atomic_load_explicit(&d->frames, memory_order_relaxed); }

lm_stats lm_dsp_read_stats(lm_dsp *d) {
    lm_stats s;
    s.peak = atomic_exchange_explicit(&d->peak, 0.0f, memory_order_relaxed);
    s.reduction = atomic_exchange_explicit(&d->reduction, 1.0f, memory_order_relaxed);
    s.heard = atomic_load_explicit(&d->heard, memory_order_relaxed);
    s.frames = atomic_load_explicit(&d->frames, memory_order_relaxed);
    return s;
}

static bool step_coefs(lm_dsp *d, const target *t) {
    bool settled = true;
    for (int i = 0; i < LM_BANDS; i++) {
        double *from = &d->eq[i].b0;
        const double *to = &t->eq[i].b0;
        for (int k = 0; k < 5; k++) {
            double gap = to[k] - from[k];
            if (fabs(gap) < 1e-9) {
                from[k] = to[k];
            } else {
                from[k] += gap * d->coef_smooth;
                settled = false;
            }
        }
    }
    return settled;
}

// 3 dB for everything and up to 9 dB more for what is quiet. Hiss and near silence are not lifted
// further. Loud sound is left to the limiter.
static float boost_for(float level) {
    float db = 10 * log10f(level + 1e-12f);
    float lift = clamp((-10 - db) * 0.6f, 0, 9) * clamp((db + 75) / 20, 0, 1);
    return powf(10, (3 + lift) / 20);
}

static void raise_peak(lm_dsp *d, float peak) {
    if (peak > atomic_load_explicit(&d->peak, memory_order_relaxed))
        atomic_store_explicit(&d->peak, peak, memory_order_relaxed);
}

void lm_dsp_listen(lm_dsp *d, const float *in_l, const float *in_r, uint32_t in_stride, uint32_t frames) {
    float peak = 0;
    for (uint32_t i = 0; i < frames; i++) {
        peak = fmaxf(peak, fmaxf(fabsf(in_l[i * in_stride]), fabsf(in_r[i * in_stride])));
    }
    raise_peak(d, clamp(peak, 0, 1));
}

void lm_dsp_process(lm_dsp *d, const float *in_l, const float *in_r, uint32_t in_stride,
                    float *out_l, float *out_r, uint32_t out_stride_l, uint32_t out_stride_r,
                    uint32_t frames) {
    if (atomic_load_explicit(&d->shared, memory_order_relaxed) & FRESH) {
        d->reading = atomic_exchange_explicit(&d->shared, d->reading, memory_order_acq_rel) & 3u;
    }
    const target *t = &d->slots[d->reading];
    if (t->eq_on) d->eq_running = true;
    if (t->boost) d->boost_running = true;
    atomic_fetch_add_explicit(&d->frames, frames, memory_order_relaxed);

    bool silent = true;
    for (uint32_t i = 0; i < frames && silent; i++) {
        silent = in_l[i * in_stride] == 0 && in_r[i * in_stride] == 0;
    }
    if (!silent) {
        atomic_store_explicit(&d->heard, true, memory_order_relaxed);
        d->quiet = 0;
        d->resting = false;
    } else if (d->resting) {
        // Nothing is playing and every tail has faded: jump to the target and skip the work.
        d->gain = t->gain;
        d->preamp = t->preamp;
        memcpy(d->eq, t->eq, sizeof d->eq);
        d->eq_running = t->eq_on;
        d->boost_running = t->boost;
        d->level = 0;
        d->boost = d->boost_to = 1;
        for (uint32_t i = 0; i < frames; i++) {
            out_l[i * out_stride_l] = 0;
            if (out_r) out_r[i * out_stride_r] = 0;
        }
        return;
    }

    float peak = 0, reduction = 1;
    for (uint32_t i = 0; i < frames; i++) {
        float x = in_l[i * in_stride], y = in_r[i * in_stride];
        if (!isfinite(x)) x = 0;
        if (!isfinite(y)) y = 0;

        if (d->eq_running) {
            if (d->coef_wait == 0) {
                d->coef_wait = COEF_STEP;
                if (step_coefs(d, t) && !t->eq_on) d->eq_running = false;
            }
            d->coef_wait--;
            double ex = x, ey = y;
            for (int b = 0; b < LM_BANDS; b++) {
                const coefs *k = &d->eq[b];
                memory *m = d->mem[b];
                double ox = k->b0 * ex + m[0].z1;
                m[0].z1 = k->b1 * ex - k->a1 * ox + m[0].z2;
                m[0].z2 = k->b2 * ex - k->a2 * ox;
                double oy = k->b0 * ey + m[1].z1;
                m[1].z1 = k->b1 * ey - k->a1 * oy + m[1].z2;
                m[1].z2 = k->b2 * ey - k->a2 * oy;
                ex = ox;
                ey = oy;
            }
            x = (float)ex;
            y = (float)ey;
        }

        d->gain += (t->gain - d->gain) * d->smooth;
        d->preamp += (t->preamp - d->preamp) * d->smooth;
        if (fabsf(t->gain - d->gain) < 1e-5f) d->gain = t->gain;
        if (fabsf(t->preamp - d->preamp) < 1e-5f) d->preamp = t->preamp;
        x *= d->preamp;
        y *= d->preamp;

        if (d->boost_running) {
            float now = 0.5f * (x * x + y * y);
            d->level += (now - d->level) * (now > d->level ? d->level_up : d->level_down);
            if (d->boost_wait == 0) {
                d->boost_wait = COEF_STEP;
                d->boost_to = t->boost ? boost_for(d->level) : 1;
                if (!t->boost && fabsf(d->boost - 1) < 1e-4f) {
                    d->boost = 1;
                    d->boost_running = false;
                }
            }
            d->boost_wait--;
            d->boost += (d->boost_to - d->boost) * (d->boost_to < d->boost ? d->smooth : d->boost_up);
            x *= d->boost;
            y *= d->boost;
        }
        x *= d->gain;
        y *= d->gain;

        reduction = fminf(reduction, limiter_step(&d->lim, &x, &y));
        peak = fmaxf(peak, fmaxf(fabsf(x), fabsf(y)));

        if (out_r) {
            out_l[i * out_stride_l] = x;
            out_r[i * out_stride_r] = y;
        } else {
            out_l[i * out_stride_l] = 0.5f * (x + y);
        }
    }

    raise_peak(d, peak);
    if (reduction < atomic_load_explicit(&d->reduction, memory_order_relaxed))
        atomic_store_explicit(&d->reduction, reduction, memory_order_relaxed);

    if (silent) {
        d->quiet += frames;
        if (d->quiet > d->rate && peak < 1e-6f) {
            memset(d->mem, 0, sizeof d->mem);
            memset(d->lim.left, 0, d->lim.size * sizeof(float));
            memset(d->lim.right, 0, d->lim.size * sizeof(float));
            d->resting = true;
        }
    }
}
