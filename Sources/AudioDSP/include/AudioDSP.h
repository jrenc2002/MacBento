/**
 * [INPUT]: 由控制线程提交一份完整配置，渲染线程传入双声道浮点样本
 * [OUTPUT]: 暴露处理器生命周期、参数快照、流式渲染、计量和削波复位接口
 * [POS]: Swift 配置和 Core Audio 回调共用的 C 边界，处理状态只归渲染线程
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <CoreAudioTypes/CoreAudioTypes.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct MBProcessor MBProcessor;

typedef struct {
    float volume;                  // 线性增益 0...1，由上层应用音量曲线
    float logicalVolume;           // 响度补偿位置 0...1，未知时传 -1
    bool muted, temporaryMute, bypass;
    float preampDB;                // -24...24
    float balance;                 // -1...1，负值偏左
    float leftDB, rightDB;         // -24...24
    float width;                   // 0...2，1 为原宽度
    bool mono, swap, invertLeft, invertRight;
    float bassDB, trebleDB;        // -12...12
    bool tenBand;
    float eqDB[10];                // -12...12，31.25 Hz 至 16 kHz，逐倍频程
    float bassBoostDB;             // 0...12
    bool loudness;
    float highPassHz, notchHz;     // 0...20000，0 关闭
    float lowPassHz;               // 20...20000，20000 关闭
    float notchQ;                  // 0.1...30
    bool compressor;
    float compressorThresholdDB;   // -60...0
    float ratio;                   // 1...20
    float attackMS, releaseMS;     // 0.1...200，1...2000
    float kneeDB, makeupDB;        // 0...24，0...24
    bool gate;
    float gateThresholdDB;         // -100...0
    float gateAttackMS, gateHoldMS, gateReleaseMS; // 0.1...200，0...2000，1...3000
    float hysteresisDB, rangeDB;   // 0...24，0...100
    bool softClip;
} MBParameters;

typedef struct {
    float inputPeak, inputRMS, outputPeak, outputRMS; // 帧块双声道合并，线性振幅
    float headroomDB;             // 自动衰减量，正值
    bool clipped, silent;         // 锁存标志，最近一块是否静音
    uint64_t frames;              // 已渲染的累计帧数
} MBMeters;

// 仅在回调外创建与销毁。停止回调后再释放。
MBProcessor *MBProcessorCreate(double sampleRate);
void MBProcessorDestroy(MBProcessor *processor);
MBParameters MBDefaultParameters(void);
void MBProcessorUpdate(MBProcessor *processor, const MBParameters *parameters);
MBMeters MBProcessorMeters(MBProcessor *processor);
void MBProcessorClearClip(MBProcessor *processor);

// 单渲染线程。步长单位是 float。分离声道填 1，交错声道填 2。
void MBProcessorRender(MBProcessor *processor, const float *leftIn, const float *rightIn,
                       uint32_t inputStride, float *leftOut, float *rightOut,
                       uint32_t outputStride, uint32_t frames)
#ifdef CA_REALTIME_API
                       CA_REALTIME_API
#endif
                       ;

#ifdef __cplusplus
}
#endif
#include "AudioRender.h"
