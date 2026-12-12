/**
 * [INPUT]: 设备提供可写的音量与静音能力。用户分别选择音量、静音来源和软件能力。
 * [OUTPUT]: AudioRouting 为菜单、按键与面板选择同一条路径。AudioRoute 单独判断能否写入。
 * [POS]: 将路径选择与会话状态分离。已选软件路径失效时保留选择，避免突然改写硬件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct AudioRoute: Equatable {
    enum Volume: String, Codable, CaseIterable {
        case hardware, software, combined

        var label: String {
            switch self {
            case .hardware: "硬件音量"
            case .software: "软件音量"
            case .combined: "组合音量"
            }
        }
    }

    let volume: Volume
    let softwareMute: Bool
    let volumeAvailable: Bool
    let muteAvailable: Bool
    let missingHardware: Bool
}

struct AudioRouting: Codable, Equatable {
    var provideVolume = true
    var provideMute = false
    var preferHardware = true
    var explicit = false
    var volumeMethod = AudioRoute.Volume.combined
    var useSoftwareMute = true
    var showComponents = false
    var unmuteOnChange = true
    var muteAtZero = false

    var canProvideMute: Bool { provideVolume || provideMute }
    var combines: Bool { explicit && volumeMethod == .combined }

    func resolve(requested: Bool, running: Bool, hardwareVolume: Bool, hardwareMute: Bool) -> AudioRoute {
        let volume: AudioRoute.Volume
        let softwareMute: Bool
        if !requested {
            volume = .hardware
            softwareMute = false
        } else if explicit {
            volume = volumeMethod
            softwareMute = useSoftwareMute
        } else {
            volume = provideVolume && (!preferHardware || !hardwareVolume) ? .software : .hardware
            softwareMute = canProvideMute && (!preferHardware || !hardwareMute)
        }
        let canAdjust = volume == .hardware ? hardwareVolume : running && provideVolume
        let canMute = softwareMute ? running && canProvideMute : hardwareMute
        return AudioRoute(volume: volume, softwareMute: softwareMute,
                          volumeAvailable: canAdjust, muteAvailable: canMute,
                          missingHardware: volume == .combined && !hardwareVolume)
    }

    func muteChange(at position: Double) -> Bool? {
        guard explicit else { return nil }
        if combines && position == 0 && muteAtZero { return true }
        return unmuteOnChange && position > 0 ? false : nil
    }
}
