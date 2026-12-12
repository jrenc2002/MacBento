/**
 * [INPUT]: 控制线程提交 MBParameters，单个音频回调传入双声道浮点帧
 * [OUTPUT]: 提供 MBProcessor 的系数计算、无锁换参、平滑渲染、计量和削波锁存
 * [POS]: 输出会话独占一份处理器。控制端算滤波系数，回调端独占延迟线和包络
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#include "AudioDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(ATOMIC_INT_LOCK_FREE == 2 && ATOMIC_BOOL_LOCK_FREE == 2 &&
               ATOMIC_LLONG_LOCK_FREE == 2 && __atomic_always_lock_free(sizeof(float), 0),
               "回调要求无锁原子读写");

enum { maxFilters = 10 + 3 + 3, pending = 4 };
typedef struct { double b0, b1, b2, a1, a2; } Biquad;
typedef struct { double z1, z2; } Delay;
typedef struct { double left, right; } Pair;

typedef struct {
    Biquad filters[maxFilters];
    int count;
    double headroomDB;
    Pair gain;
    double width;
    bool swap, softClip, compressor, gate;
    double threshold, slope, attack, release, knee, makeup;
    double gateOpen, gateClose, gateLow, gateAttack, gateRelease;
    uint32_t gateHold;
} Tuning;

typedef struct {
    Tuning tuning;
    double volume;
} Configuration;

typedef struct {
    Tuning tuning;
    Delay delay[maxFilters][2];
    double compression, gateGain;
    uint32_t hold;
    bool open;
} SignalPath;

struct MBProcessor {
    double rate;
    // 单写、单读和待取各占一个槽。交换只涉及槽号，任何时候都不写对端持有的槽。
    Configuration slots[3];
    unsigned writer, reader;
    atomic_uint middle;
    SignalPath path[2];
    int active;
    uint32_t fadeFrames, transition, ramp;
    double current, target, step;
    uint64_t rendered;
    // 读者在非实时端用版本号核对完整性。回调只写一次，从不等待。
    atomic_uint sequence;
    _Atomic float inputPeak, inputRMS, outputPeak, outputRMS, headroomDB;
    atomic_bool clipped, silent;
    atomic_ullong frames;
};

MBParameters MBDefaultParameters(void) {
    return (MBParameters){
        .volume = 1, .logicalVolume = -1, .width = 1,
        .lowPassHz = 20000, .notchQ = 2,
        .compressorThresholdDB = -18, .ratio = 4, .attackMS = 10, .releaseMS = 120,
        .kneeDB = 6, .gateThresholdDB = -60, .gateAttackMS = 2,
        .gateHoldMS = 50, .gateReleaseMS = 150, .hysteresisDB = 3, .rangeDB = 60
    };
}

static double bounded(double x, double low, double high, double fallback) {
    return !isfinite(x) ? fallback : x < low ? low : x > high ? high : x;
}

static double amplitude(double db) { return exp(db * (M_LN10 / 20)); }
static double smoothing(double ms, double rate) { return -expm1(-1000 / (ms * rate)); }

// MARK: - 控制端。二阶滤波器的分母首项归一化为 1。
typedef enum { peak, lowShelf, highShelf, highPass, lowPass, notch } FilterKind;

static void append(Tuning *t, double rate, FilterKind kind, double hz, double db, double q) {
    if (hz <= 0 || hz >= 0.475 * rate || t->count >= maxFilters) return;
    if (kind <= highShelf && !db) return;
    const double w = (2 * M_PI / rate) * hz, c = cos(w), a = sin(w) / (2 * q);
    const double A = amplitude(db / 2);
    double d = 1 + a;
    Biquad f = {.a1 = -2 * c, .a2 = 1 - a};
    switch (kind) {
        case lowShelf:
        case highShelf: {
            const double s = kind == lowShelf ? 1 : -1;
            const double u = A + 1, v = A - 1, k = sqrt(2 * A) * sin(w);
            f.b0 = A * (u - s * v * c + k);
            f.b1 = 2 * A * (s * v - u * c);
            f.b2 = A * (u - s * v * c - k);
            d = u + s * v * c + k;
            f.a1 = -2 * (s * v + u * c);
            f.a2 = u + s * v * c - k;
            break;
        }
        case peak:
            f.b0 = 1 + a * A;
            f.b1 = -2 * c;
            f.b2 = 1 - a * A;
            d = 1 + a / A;
            f.a2 = 1 - a / A;
            break;
        case lowPass:
        case highPass:
            f.b0 = f.b2 = 0.5 * (1 + (kind == highPass ? c : -c));
            f.b1 = (kind == highPass ? -2 : 2) * f.b0;
            break;
        case notch:
            f.b0 = f.b2 = 1;
            f.b1 = -2 * c;
            break;
    }
    t->filters[t->count++] = (Biquad){f.b0 / d, f.b1 / d, f.b2 / d, f.a1 / d, f.a2 / d};
}

static double squared(double x, double y) { return x * x + y * y; }

static double response(const Tuning *t, double w) {
    const double c = cos(w), s = sin(w), c2 = c * c - s * s, s2 = 2 * s * c;
    double power = 1;
    for (int i = 0; i < t->count; i++) {
        const Biquad f = t->filters[i];
        power *= squared(f.b0 + f.b1 * c + f.b2 * c2, f.b1 * s + f.b2 * s2) /
                 squared(1 + f.a1 * c + f.a2 * c2, f.a1 * s + f.a2 * s2);
    }
    return power;
}

static double headroom(const Tuning *t, double rate) {
    // 按组合频响估计峰值。主动增益、声道修正和压缩补偿不参与自动衰减。
    double power = 1;
    if (t->count) {
        power = fmax(1, fmax(response(t, 0), response(t, M_PI)));
        for (double hz = 5; hz < rate / 2; hz *= 1.029302236643492) { // 每倍频程 24 点
            power = fmax(power, response(t, 2 * M_PI * hz / rate));
        }
    }
    return 10 * log10(power) + 20 * log10(fmax(1, t->width));
}

static void equalize(Tuning *t, double rate, const MBParameters *p) {
    if (p->tenBand) {
        for (int i = 0; i < 10; i++) {
            append(t, rate, peak, 31.25 * (1 << i), bounded(p->eqDB[i], -12, 12, 0), M_SQRT2);
        }
    } else {
        append(t, rate, lowShelf, 120, bounded(p->bassDB, -12, 12, 0), 1);
        append(t, rate, highShelf, 6000, bounded(p->trebleDB, -12, 12, 0), 1);
    }
    append(t, rate, lowShelf, 80, bounded(p->bassBoostDB, 0, 12, 0), 1);
    if (p->loudness && p->logicalVolume >= 0 && p->logicalVolume < 1) {
        double amount = 1 - p->logicalVolume;
        append(t, rate, lowShelf, 160, 9 * amount, 1);
        append(t, rate, highShelf, 4000, 3 * amount, 1);
    }
    double hp = bounded(p->highPassHz, 0, 20000, 0), lp = bounded(p->lowPassHz, 20, 20000, 20000);
    double reject = bounded(p->notchHz, 0, 20000, 0);
    if (hp > 0) append(t, rate, highPass, fmax(1, hp), 0, M_SQRT1_2);
    if (lp < 20000) append(t, rate, lowPass, lp, 0, M_SQRT1_2);
    if (reject > 0) append(t, rate, notch, fmax(1, reject), 0, bounded(p->notchQ, 0.1, 30, 2));
}

static void configure(Configuration *config, double rate, const MBParameters *p) {
    memset(config, 0, sizeof(*config));
    config->volume = p->muted || p->temporaryMute ? 0 : bounded(p->volume, 0, 1, 0);
    Tuning *t = &config->tuning;
    t->gain = (Pair){1, 1};
    t->width = 1;
    if (p->bypass) return;
    t->width = p->mono ? 0 : bounded(p->width, 0, 2, 1);
    t->swap = p->swap;
    t->softClip = p->softClip;
    equalize(t, rate, p);
    t->headroomDB = headroom(t, rate);
    const double gain = bounded(p->preampDB, -24, 24, 0) - t->headroomDB;
    const double pan = bounded(p->balance, -1, 1, 0);
    t->gain.left = amplitude(gain + bounded(p->leftDB, -24, 24, 0)) * (1 - fmax(0, pan)) *
                   (p->invertLeft ? -1 : 1);
    t->gain.right = amplitude(gain + bounded(p->rightDB, -24, 24, 0)) * (1 + fmin(0, pan)) *
                    (p->invertRight ? -1 : 1);
    if ((t->compressor = p->compressor)) {
        t->threshold = bounded(p->compressorThresholdDB, -60, 0, -18);
        t->slope = 1 - 1 / bounded(p->ratio, 1, 20, 4);
        t->attack = smoothing(bounded(p->attackMS, 0.1, 200, 10), rate);
        t->release = smoothing(bounded(p->releaseMS, 1, 2000, 120), rate);
        t->knee = bounded(p->kneeDB, 0, 24, 6);
        t->makeup = amplitude(bounded(p->makeupDB, 0, 24, 0));
    }
    if ((t->gate = p->gate)) {
        t->gateOpen = amplitude(bounded(p->gateThresholdDB, -100, 0, -60));
        t->gateClose = t->gateOpen * amplitude(-bounded(p->hysteresisDB, 0, 24, 3));
        t->gateLow = amplitude(-bounded(p->rangeDB, 0, 100, 60));
        t->gateAttack = smoothing(bounded(p->gateAttackMS, 0.1, 200, 2), rate);
        t->gateRelease = smoothing(bounded(p->gateReleaseMS, 1, 3000, 150), rate);
        t->gateHold = (uint32_t)(rate * bounded(p->gateHoldMS, 0, 2000, 50) / 1000);
    }
}

// MARK: - 生命周期与快照
MBProcessor *MBProcessorCreate(double rate) {
    if (!isfinite(rate) || rate < 8000 || rate > 768000) return NULL;
    MBProcessor *p = calloc(1, sizeof(*p));
    if (!p) return NULL;
    p->rate = rate;
    p->fadeFrames = (uint32_t)ceil(rate * 0.005);
    p->writer = 1;
    atomic_init(&p->middle, 2);
    MBParameters defaults = MBDefaultParameters();
    configure(&p->slots[0], rate, &defaults);
    return p;
}

void MBProcessorDestroy(MBProcessor *p) { free(p); }

void MBProcessorUpdate(MBProcessor *p, const MBParameters *parameters) {
    if (!p || !parameters) return;
    configure(&p->slots[p->writer], p->rate, parameters);
    p->writer = atomic_exchange_explicit(&p->middle, p->writer | pending, memory_order_acq_rel) & ~pending;
}

MBMeters MBProcessorMeters(MBProcessor *p) {
    MBMeters snapshot = {0};
    if (!p) return snapshot;
    for (;;) {
        unsigned version = atomic_load(&p->sequence);
        if (version & 1) continue;
        snapshot.inputPeak = atomic_load(&p->inputPeak);
        snapshot.inputRMS = atomic_load(&p->inputRMS);
        snapshot.outputPeak = atomic_load(&p->outputPeak);
        snapshot.outputRMS = atomic_load(&p->outputRMS);
        snapshot.headroomDB = atomic_load(&p->headroomDB);
        snapshot.silent = atomic_load(&p->silent);
        snapshot.frames = atomic_load(&p->frames);
        snapshot.clipped = atomic_load(&p->clipped);
        if (version == atomic_load(&p->sequence)) return snapshot;
    }
}

void MBProcessorClearClip(MBProcessor *p) {
    if (p) atomic_store(&p->clipped, false);
}

// MARK: - 回调端。只在块边界取新配置。音量和调音各自过渡，静音不等滤波器切换。
static void beginBlock(MBProcessor *p) {
    if (atomic_load_explicit(&p->middle, memory_order_acquire) & pending) {
        p->reader = atomic_exchange_explicit(&p->middle, p->reader, memory_order_acq_rel) & ~pending;
    }
    const Configuration *source = &p->slots[p->reader];
    if (source->volume != p->target) {
        p->target = source->volume;
        p->ramp = p->fadeFrames;
        p->step = (p->target - p->current) / p->ramp;
    }
    if (p->transition) return;
    SignalPath *old = &p->path[p->active];
    if (p->rendered && !memcmp(&source->tuning, &old->tuning, sizeof(Tuning))) return;
    p->active ^= 1;
    SignalPath *next = &p->path[p->active];
    next->tuning = source->tuning;
    // 同一组滤波器保留延迟。改变系数时双路淡入淡出，避免直接复用旧系数的状态。
    if (!memcmp(old->tuning.filters, next->tuning.filters, sizeof(next->tuning.filters))) {
        memcpy(next->delay, old->delay, sizeof(next->delay));
    } else {
        memset(next->delay, 0, sizeof(next->delay));
    }
    next->compression = old->tuning.compressor ? old->compression : 1;
    next->gateGain = old->tuning.gate ? old->gateGain : next->tuning.gateLow;
    next->open = old->tuning.gate && old->open;
    next->hold = next->open ? old->hold : 0;
    if (p->rendered) p->transition = p->fadeFrames;
}

static double filter(double x, const Biquad *f, Delay *d) {
    double y = x * f->b0 + d->z1;
    d->z1 = x * f->b1 - y * f->a1 + d->z2;
    d->z2 = x * f->b2 - y * f->a2;
    // 避免长静音后的次正规数进入下一次滤波。
    if (fabs(d->z1) < 1e-30) d->z1 = 0;
    if (fabs(d->z2) < 1e-30) d->z2 = 0;
    return y;
}

static double dynamics(SignalPath *path, double level) {
    const Tuning *t = &path->tuning;
    double gain = 1;
    if (t->compressor) {
        const double over = 20 * log10(fmax(level, 1e-20)) - t->threshold;
        double reduction = fmax(0, over);
        if (t->knee > 0 && fabs(over) < t->knee * 0.5) {
            double offset = over + 0.5 * t->knee;
            reduction = offset * offset / (2 * t->knee);
        }
        double target = amplitude(-reduction * t->slope);
        double speed = target < path->compression ? t->attack : t->release;
        path->compression += (target - path->compression) * speed;
        gain *= path->compression * t->makeup;
    }
    if (t->gate) {
        if (level >= (path->open ? t->gateClose : t->gateOpen)) {
            path->open = true;
            path->hold = t->gateHold;
        } else if (path->hold) {
            path->hold--;
        } else {
            path->open = false;
        }
        double target = path->open ? 1 : t->gateLow;
        path->gateGain += (target - path->gateGain) * (path->open ? t->gateAttack : t->gateRelease);
        gain *= path->gateGain;
    }
    return gain;
}

static double soften(double x) {
    const double excess = fabs(x) - 0.8;
    return excess <= 0 ? x : copysign(0.8 + excess / (1 + 5 * excess), x);
}

static Pair runPath(SignalPath *path, Pair x, double volume, bool *clip) {
    const Tuning *t = &path->tuning;
    if (t->width != 1) {
        const double mid = 0.5 * (x.left + x.right);
        const double side = 0.5 * (x.left - x.right) * t->width;
        x = (Pair){mid + side, mid - side};
    }
    if (t->swap) x = (Pair){x.right, x.left};
    x.left *= t->gain.left;
    x.right *= t->gain.right;
    for (int i = 0; i < t->count; i++) {
        x.left = filter(x.left, &t->filters[i], &path->delay[i][0]);
        x.right = filter(x.right, &t->filters[i], &path->delay[i][1]);
    }
    if (t->compressor || t->gate) {
        volume *= dynamics(path, fmax(fabs(x.left), fabs(x.right)));
    }
    x.left *= volume;
    x.right *= volume;
    if (fabs(x.left) > 1 || fabs(x.right) > 1) *clip = true;
    if (t->softClip) x = (Pair){soften(x.left), soften(x.right)};
    return x;
}

static void publish(MBProcessor *p, const MBMeters *m) {
    atomic_fetch_add(&p->sequence, 1);
    atomic_store(&p->inputPeak, m->inputPeak);
    atomic_store(&p->inputRMS, m->inputRMS);
    atomic_store(&p->outputPeak, m->outputPeak);
    atomic_store(&p->outputRMS, m->outputRMS);
    atomic_store(&p->headroomDB, m->headroomDB);
    atomic_store(&p->silent, m->outputPeak == 0);
    atomic_store(&p->frames, p->rendered);
    if (m->clipped) atomic_store(&p->clipped, true);
    atomic_fetch_add(&p->sequence, 1);
}

#ifdef CA_REALTIME_API
CA_REALTIME_API
#endif
void MBProcessorRender(MBProcessor *p, const float *leftIn, const float *rightIn,
                       uint32_t inputStride, float *leftOut, float *rightOut,
                       uint32_t outputStride, uint32_t frames) {
    if (!p || !leftIn || !rightIn || !leftOut || !rightOut || !inputStride || !outputStride || !frames) return;
    beginBlock(p);
    MBMeters m = {.headroomDB = (float)p->path[p->active].tuning.headroomDB};
    double inputPower = 0, outputPower = 0;
    for (uint32_t i = 0; i < frames; i++) {
        size_t in = (size_t)i * inputStride, out = (size_t)i * outputStride;
        Pair x = {leftIn[in], rightIn[in]};
        if (!isfinite(x.left)) { x.left = 0; m.clipped = true; }
        if (!isfinite(x.right)) { x.right = 0; m.clipped = true; }
        m.inputPeak = fmaxf(m.inputPeak, (float)fmax(fabs(x.left), fabs(x.right)));
        inputPower += squared(x.left, x.right);
        if (p->ramp) {
            p->current += p->step;
            if (--p->ramp == 0) p->current = p->target;
        }
        Pair y = runPath(&p->path[p->active], x, p->current, &m.clipped);
        if (p->transition) {
            Pair previous = runPath(&p->path[1 - p->active], x, p->current, &m.clipped);
            double mix = (double)--p->transition / p->fadeFrames;
            y.left += (previous.left - y.left) * mix;
            y.right += (previous.right - y.right) * mix;
        }
        float l = (float)bounded(y.left, -1, 1, 0), r = (float)bounded(y.right, -1, 1, 0);
        leftOut[out] = l;
        rightOut[out] = r;
        outputPower += squared(l, r);
        m.outputPeak = fmaxf(m.outputPeak, fmaxf(fabsf(l), fabsf(r)));
    }
    p->rendered += frames;
    m.inputRMS = (float)sqrt(inputPower / (2.0 * frames));
    m.outputRMS = (float)sqrt(outputPower / (2.0 * frames));
    if (m.inputPeak > 1) m.clipped = true;
    publish(p, &m);
}
