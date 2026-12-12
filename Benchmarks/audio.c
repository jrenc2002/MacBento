/**
 * [INPUT]: 合成 48 kHz 立体声浮点样本，向 AudioDSP 传入中性或均衡与动态配置。
 * [OUTPUT]: 每轮校验双声道输出与累计帧数，报告单块耗时分位数和时长预算占比。
 * [POS]: 离线测量 MBProcessorRender。计时范围排除配置、预热、校验和排序。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#include "AudioDSP.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { rate = 48000, frames = 256, samples = frames * 2, rounds = 3,
       warmup = 4 * rate / frames, blocks = 16 * warmup };
static float input[warmup][samples];
static const double budgetNS = 1e9 * frames / rate;

// MARK: - 四秒循环包含高低电平，让压缩器和噪声门都经历开合。
static void synthesize(void) {
    for (int i = 0; i < warmup * frames; ++i) {
        double phase = 2 * M_PI * i / rate;
        double level = i % rate < rate / 5 ? 0.0001 : 0.65 + 0.35 * cos(3 * phase);
        float *pair = &input[i / frames][2 * (i % frames)];
        pair[0] = level * (0.32 * sin(89 * phase) + 0.21 * sin(997 * phase) + 0.09 * sin(7013 * phase));
        pair[1] = level * (0.29 * sin(113 * phase) + 0.23 * sin(641 * phase) + 0.08 * sin(4909 * phase));
    }
}

static MBParameters settings(bool tuned) {
    MBParameters p = MBDefaultParameters();
    if (tuned) {
        const float db[10] = {2, 2, 1, -1, -2, -1, 1, 2, 2, 1};
        memcpy(p.eqDB, db, sizeof(db));
        p.tenBand = p.compressor = p.gate = true;
    }
    return p;
}

static int compare(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

// MARK: - 计时块逐一验证。拒绝无效轮次，避免剔除慢样本。
static bool measure(int round, bool tuned) {
    MBProcessor *processor = MBProcessorCreate(rate);
    if (!processor) return false;
    MBParameters p = settings(tuned);
    MBProcessorUpdate(processor, &p);
    float out[samples];
    for (int i = 0; i < warmup; ++i) {
        MBProcessorRender(processor, input[i], input[i] + 1, 2, out, out + 1, 2, frames);
    }

    uint64_t elapsed[blocks];
    double power[2] = {0}, difference[2] = {0};
    int overruns = 0;
    bool valid = true;
    for (int i = 0; i < blocks; ++i) {
        const float *in = input[i % warmup];
        for (int j = 0; j < samples; ++j) out[j] = NAN;
        uint64_t start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        MBProcessorRender(processor, in, in + 1, 2, out, out + 1, 2, frames);
        uint64_t end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        valid &= end > start;
        elapsed[i] = end - start;
        overruns += elapsed[i] > budgetNS;
        for (int j = 0; j < samples; ++j) {
            double y = out[j], delta = y - in[j];
            valid &= isfinite(y) && fabs(y) <= 1;
            power[j % 2] += y * y;
            difference[j % 2] += delta * delta;
        }
    }
    MBMeters m = MBProcessorMeters(processor);
    MBProcessorDestroy(processor);
    for (int channel = 0; channel < 2; ++channel) {
        valid &= power[channel] > 0;
        valid &= tuned ? difference[channel] > 0 : difference[channel] == 0;
    }
    if (!valid || m.clipped || m.frames != (warmup + blocks) * frames) return false;

    qsort(elapsed, blocks, sizeof(*elapsed), compare);
    double median = (elapsed[blocks / 2 - 1] + elapsed[blocks / 2]) * 0.5;
    double p95 = elapsed[(blocks * 95 + 99) / 100 - 1];
    double p99 = elapsed[(blocks * 99 + 99) / 100 - 1];
    printf("| %s | %d | %d | %.3f | %.3f | %.3f | %.3f%% | %d |\n",
           tuned ? "均衡与动态 / EQ + dynamics" : "中性 / Neutral", round, blocks,
           median / 1000, p95 / 1000, p99 / 1000, 100 * p99 / budgetNS, overruns);
    return true;
}

int main(void) {
    synthesize();
    printf("立体声 / Stereo · %d Hz · %d 帧 / frames · %.3f µs 每块 / per block\n\n",
           rate, frames, budgetNS / 1000);
    puts("| 负载 / Workload | 轮 / Run | 有效块 / Valid blocks | 中位数 / Median (µs) | P95 (µs) | P99 (µs) | P99 占比 / Budget | 超时块 / Overruns |");
    puts("|---|---:|---:|---:|---:|---:|---:|---:|");
    for (int round = 1; round <= rounds; ++round) {
        bool tunedFirst = round % 2 == 0;
        if (!measure(round, tunedFirst) || !measure(round, !tunedFirst)) {
            fprintf(stderr, "第 %d 轮无效 / Invalid run %d\n", round, round);
            return EXIT_FAILURE;
        }
    }
    puts("\n计时及双声道输出校验通过 / Timings and stereo output verified.");
    return EXIT_SUCCESS;
}
