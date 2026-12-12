/**
 * [INPUT]: 按会话协商的 Float32 布局读取 Core Audio 缓冲，借用 MBProcessorRender。
 * [OUTPUT]: 注册与停用 C 回调。空块等待，非空块只提交等长双声道。主线程读取异常标记。
 * [POS]: 硬件回调与效果器间的实时边界。禁止在回调内分配内存、发通知或加锁。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#include "AudioDSP.h"
#include <stdatomic.h>
#include <stdlib.h>

_Static_assert(ATOMIC_BOOL_LOCK_FREE == 2, "回调要求无锁原子标记");
_Static_assert(ATOMIC_POINTER_LOCK_FREE == 2, "回调要求无锁原子指针");

struct MBRender {
    _Atomic(MBProcessor *) processor;
    bool inputPlanar, outputPlanar;
    atomic_bool failed;
};

MBRender *MBRenderCreate(MBProcessor *processor, bool inputPlanar, bool outputPlanar) {
    if (!processor) return NULL;
    MBRender *render = malloc(sizeof(*render));
    if (!render) return NULL;
    atomic_init(&render->processor, processor);
    render->inputPlanar = inputPlanar;
    render->outputPlanar = outputPlanar;
    atomic_init(&render->failed, false);
    return render;
}

void MBRenderDisable(MBRender *render) {
    atomic_store_explicit(&render->processor, NULL, memory_order_release);
}

void MBRenderDestroy(MBRender *render) {
    free(render);
}

bool MBRenderFailed(const MBRender *render) {
    return atomic_load_explicit(&render->failed, memory_order_relaxed);
}

OSStatus MBRenderRegister(AudioDeviceID aggregate, MBRender *render, AudioDeviceIOProcID *callback) {
    return AudioDeviceCreateIOProcID(aggregate, MBRenderIO, render, callback);
}

// MARK: - 分离声道用两个等长缓冲。交错声道只用一个缓冲。
typedef struct {
    float *left, *right;
    uint32_t stride, frames;
} StereoBlock;

static bool stereo(const AudioBufferList *list, bool planar, StereoBlock *result) {
    if (!list || list->mNumberBuffers != (planar ? 2 : 1)) return false;
    const uint32_t stride = planar ? 1 : 2;
    const uint32_t bytes = list->mBuffers[0].mDataByteSize;
    if (bytes % (stride * sizeof(float))) return false;
    for (uint32_t i = 0; i < list->mNumberBuffers; ++i) {
        const AudioBuffer *buffer = &list->mBuffers[i];
        if (buffer->mNumberChannels != stride || buffer->mDataByteSize != bytes) return false;
        if (bytes && (!buffer->mData || (uintptr_t)buffer->mData % _Alignof(float))) return false;
    }
    if (!bytes) {
        *result = (StereoBlock){0};
        return true;
    }
    float *left = list->mBuffers[0].mData;
    float *right = planar ? list->mBuffers[1].mData : left + 1;
    if (left == right) return false;
    *result = (StereoBlock){left, right, stride, bytes / (stride * sizeof(float))};
    return true;
}

#ifdef CA_REALTIME_API
CA_REALTIME_API
#endif
OSStatus MBRenderIO(AudioObjectID device, const AudioTimeStamp *now,
                    const AudioBufferList *input, const AudioTimeStamp *inputTime,
                    AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    MBRender *render = context;
    if (!render || MBRenderFailed(render)) return noErr;
    MBProcessor *processor = atomic_load_explicit(&render->processor, memory_order_acquire);
    if (!processor) return noErr;
    StereoBlock source, target;
    if (!stereo(input, render->inputPlanar, &source) ||
        !stereo(output, render->outputPlanar, &target) || (source.frames && source.frames != target.frames)) {
        // Core Audio 预先清零输出。保持静音，等待主线程恢复原始播放。
        atomic_store_explicit(&render->failed, true, memory_order_relaxed);
        return noErr;
    }
    if (!source.frames) return noErr;
    MBProcessorRender(processor, source.left, source.right, source.stride,
                      target.left, target.right, target.stride, source.frames);
    return noErr;
}
