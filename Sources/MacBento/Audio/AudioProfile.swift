/**
 * [INPUT]: 面板提供调音参数。AudioRouting 与 VolumeMapping 定义音量来源、曲线与组合范围。
 * [OUTPUT]: AudioProfile 按输出设备的稳定标识保存偏好。生成一次交给 AudioDSP 的完整参数。
 * [POS]: 仅保存设置。会话、权限、样本和设备瞬时编号不进入偏好。重置调音不改变用户音量。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import Foundation

struct AudioTuning: Codable, Equatable {
    var bypass = false
    var preampDB = 0.0, balance = 0.0, leftDB = 0.0, rightDB = 0.0, width = 1.0
    var mono = false, swap = false, invertLeft = false, invertRight = false
    var tenBand = false
    var bassDB = 0.0, trebleDB = 0.0
    var eqDB = [Double](repeating: 0, count: 10)
    var bassBoostDB = 0.0, loudness = false
    var highPassHz = 0.0, lowPassHz = 20_000.0, notchHz = 0.0, notchQ = 2.0
    var compressor = false
    var compressorThresholdDB = -18.0, ratio = 4.0, attackMS = 10.0, releaseMS = 120.0
    var kneeDB = 6.0, makeupDB = 0.0
    var gate = false
    var gateThresholdDB = -60.0, gateAttackMS = 2.0, gateHoldMS = 50.0, gateReleaseMS = 150.0
    var hysteresisDB = 3.0, rangeDB = 60.0
    var softClip = false

    mutating func resetEQ() {
        bassDB = 0
        trebleDB = 0
        eqDB = Self().eqDB
    }

    fileprivate func fill(_ p: inout MBParameters) {
        p.bypass = bypass
        p.preampDB = Float(preampDB)
        p.balance = Float(balance)
        p.leftDB = Float(leftDB)
        p.rightDB = Float(rightDB)
        p.width = Float(width)
        p.mono = mono
        p.swap = swap
        p.invertLeft = invertLeft
        p.invertRight = invertRight
        p.bassDB = Float(bassDB)
        p.trebleDB = Float(trebleDB)
        p.tenBand = tenBand
        if eqDB.count == 10 {
            p.eqDB = (Float(eqDB[0]), Float(eqDB[1]), Float(eqDB[2]), Float(eqDB[3]), Float(eqDB[4]),
                      Float(eqDB[5]), Float(eqDB[6]), Float(eqDB[7]), Float(eqDB[8]), Float(eqDB[9]))
        }
        p.bassBoostDB = Float(bassBoostDB)
        p.loudness = loudness
        p.highPassHz = Float(highPassHz)
        p.lowPassHz = Float(lowPassHz)
        p.notchHz = Float(notchHz)
        p.notchQ = Float(notchQ)
        p.compressor = compressor
        p.compressorThresholdDB = Float(compressorThresholdDB)
        p.ratio = Float(ratio)
        p.attackMS = Float(attackMS)
        p.releaseMS = Float(releaseMS)
        p.kneeDB = Float(kneeDB)
        p.makeupDB = Float(makeupDB)
        p.gate = gate
        p.gateThresholdDB = Float(gateThresholdDB)
        p.gateAttackMS = Float(gateAttackMS)
        p.gateHoldMS = Float(gateHoldMS)
        p.gateReleaseMS = Float(gateReleaseMS)
        p.hysteresisDB = Float(hysteresisDB)
        p.rangeDB = Float(rangeDB)
        p.softClip = softClip
    }
}

struct AudioProfile: Codable, Equatable {
    var routing = AudioRouting()
    var mapping = VolumeMapping()
    var tuning = AudioTuning()
    var level = 1.0
    var muted = false
    var curve = 2.0
    var showMeters = true

    private static func key(_ uid: String) -> String {
        "audio.profile.v1." + Data(uid.utf8).base64EncodedString()
    }

    static func load(_ uid: String, from defaults: UserDefaults = .standard) -> Self {
        guard !uid.isEmpty, let data = defaults.data(forKey: key(uid)),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.tuning.eqDB.count == 10, (0...1).contains(value.level),
              (1...5).contains(value.curve) else { return Self() }
        return value
    }

    func save(_ uid: String, to defaults: UserDefaults = .standard) {
        guard !uid.isEmpty, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key(uid))
    }

    func parameters(logicalVolume: Double?) -> MBParameters {
        var p = MBDefaultParameters()
        let gain = routing.combines ? mapping.gain(at: level) : pow(level, curve)
        p.volume = routing.provideVolume ? Float(gain) : 1
        p.logicalVolume = Float(logicalVolume ?? -1)
        p.muted = routing.canProvideMute && muted
        tuning.fill(&p)
        return p
    }
}
