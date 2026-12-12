/**
 * [INPUT]: 接收 Swift 已核验的立体声布局和借用的 MBProcessor。
 * [OUTPUT]: 暴露 Core Audio 回调、注册与停用入口、上下文的创建与释放和故障读数。
 * [POS]: 固定每次会话的输入输出步长。停用回调后才能释放上下文和处理器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#pragma once
#include <stdbool.h>
#include <CoreAudio/CoreAudio.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct MBProcessor MBProcessor;
typedef struct MBRender MBRender;

MBRender *MBRenderCreate(MBProcessor *processor, bool inputPlanar, bool outputPlanar);
void MBRenderDisable(MBRender *render);
void MBRenderDestroy(MBRender *render);
bool MBRenderFailed(const MBRender *render);
OSStatus MBRenderRegister(AudioDeviceID aggregate, MBRender *render, AudioDeviceIOProcID *callback);

OSStatus MBRenderIO(AudioObjectID device, const AudioTimeStamp *now,
                    const AudioBufferList *input, const AudioTimeStamp *inputTime,
                    AudioBufferList *output, const AudioTimeStamp *outputTime, void *context)
#ifdef CA_REALTIME_API
                    CA_REALTIME_API
#endif
                    ;

#ifdef __cplusplus
}
#endif
