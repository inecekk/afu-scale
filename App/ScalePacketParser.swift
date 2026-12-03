import Foundation

/// 沃莱 A1（ICOMON FG2508WB）蓝牙数据包解析。
///
/// 这台秤在公开资料里存在**两套互相冲突**的逆向解析，本解析器双路都实现，
/// 按包内特征自动判别，哪个解出合理数值就用哪个（真机上哪套对固件，一测便知）：
///
/// 协议 A（来源：公开逆向文章 https://www.awen.me/post/bca6fedc.html）
/// - 包头 0xAC；包类型在 data[2]：0x00 实时、0x80 已稳定未锁定、0x02 最终锁定
/// - 体重在 bytes[10:13]，24 位大端整数：weight_kg = (value - 0x680000) / 1000.0
/// - bytes[4:6] 与 bytes[6:8] 为两个阻抗原始值（Ω）
///
/// 协议 B（来源：开源项目 https://github.com/maoziban/smart-body-scale-IOS 的协议说明）
/// - 包头 0xAC，长度 ≥ 19；操作码在 data[18]：0xD5 体重包、0xD6 阻抗包
/// - 体重包：体重在 bytes[3:6]，weight_kg = ((data[3]-0x68)<<16 | data[4]<<8 | data[5]) / 1000.0；
///   data[6] == 0x02 表示已稳定锁定；阻抗在 bytes[8:10] 大端，≥1500 时按 ADC 校正 ×0.88
/// - 阻抗包：阻抗在 bytes[2:4] 小端，同样有 ≥1500 时 ×0.88 的校正
///
/// 判别顺序：先试 B（要求 data[18] 是已知操作码且 data[3] >= 0x68、体重在合理区间），
/// 不满足再按 A 解析。A 的样例包 data[3] = 0x00、data[18] = 0x29，不会误入 B。
struct ScaleMeasurement: Equatable {
    enum Kind: Equatable {
        case realtime       // 数值跳动中
        case stableUnlocked // 已稳定、未锁定（仅协议 A 的 0x80）
        case locked         // 最终锁定，可存记录
        case impedanceOnly  // 只有阻抗、没有体重（仅协议 B 的 0xD6）
        case unknown(UInt8)
    }

    enum Source: Equatable {
        case awen    // 协议 A
        case wrapped // 协议 B
    }

    var kind: Kind
    var source: Source
    var weightKg: Double
    var impedance1: Int?
    var impedance2: Int?

    var isLocked: Bool { kind == .locked }

    /// 供体成分估算使用的主阻抗（Ω）。协议 A 取 impedance1；协议 B 为校正后的单值。
    var impedanceOhms: Int? { impedance1 }
}

enum ScalePacketParser {
    /// 体重合理区间（kg），用于双路判别时排除明显解错的结果。
    private static let plausibleWeightKg = 2.0...300.0

    static func parse(_ data: Data) -> ScaleMeasurement? {
        guard data.first == 0xAC else { return nil }
        if let wrapped = parseWrapped(data) {
            return wrapped
        }
        return parseAwen(data)
    }

    // MARK: - 协议 B（操作码在 data[18]）

    private static func parseWrapped(_ data: Data) -> ScaleMeasurement? {
        guard data.count >= 19 else { return nil }
        let opcode = data[18]

        switch opcode {
        case 0xD5: // 体重包
            guard data.count >= 10, data[3] >= 0x68 else { return nil }
            let rawValue = (Int(data[3] - 0x68) << 16) | (Int(data[4]) << 8) | Int(data[5])
            let weightKg = Double(rawValue) / 1000.0
            guard plausibleWeightKg.contains(weightKg) else { return nil }

            let adc = (Int(data[8]) << 8) | Int(data[9])
            let impedance = correctedImpedance(adc)

            let stable = data[6] == 0x02
            return ScaleMeasurement(kind: stable ? .locked : .realtime,
                                    source: .wrapped,
                                    weightKg: weightKg,
                                    impedance1: impedance,
                                    impedance2: nil)
        case 0xD6: // 阻抗包（小端）
            guard data.count >= 4 else { return nil }
            let adc = Int(data[2]) | (Int(data[3]) << 8)
            let impedance = correctedImpedance(adc)
            return ScaleMeasurement(kind: .impedanceOnly,
                                    source: .wrapped,
                                    weightKg: 0,
                                    impedance1: impedance,
                                    impedance2: nil)
        default:
            return nil
        }
    }

    /// 协议 B 的 ADC 校正：原始值 ≥1500 时乘 0.88（按其公开说明实现）。
    private static func correctedImpedance(_ adc: Int) -> Int {
        adc >= 1500 ? Int((Double(adc) * 0.88).rounded()) : adc
    }

    // MARK: - 协议 A（类型在 data[2]，体重在 bytes[10:13]）

    private static func parseAwen(_ data: Data) -> ScaleMeasurement? {
        guard data.count >= 13 else { return nil }

        let kind: ScaleMeasurement.Kind
        switch data[2] {
        case 0x00: kind = .realtime
        case 0x80: kind = .stableUnlocked
        case 0x02: kind = .locked
        default: kind = .unknown(data[2])
        }

        let rawWeight = (Int(data[10]) << 16) | (Int(data[11]) << 8) | Int(data[12])
        let weightKg = Double(rawWeight - 0x680000) / 1000.0
        // 锁定包必须体重合理，避免把协议 B 的包按 A 误解后存下脏数据；
        // 实时包不做拦截，方便观察原始数值。
        if kind == .locked, !plausibleWeightKg.contains(weightKg) {
            return nil
        }

        var impedance1: Int?
        var impedance2: Int?
        if data.count >= 8 {
            impedance1 = (Int(data[4]) << 8) | Int(data[5])
            impedance2 = (Int(data[6]) << 8) | Int(data[7])
        }

        return ScaleMeasurement(kind: kind,
                                source: .awen,
                                weightKg: weightKg,
                                impedance1: impedance1,
                                impedance2: impedance2)
    }

    /// 下发给秤的用户参数（写入 FFB1）：[0x10, 0x00, sex, age, heightCm]
    static func userParametersCommand(profile: UserProfile) -> Data {
        Data([
            0x10,
            0x00,
            UInt8(clamping: profile.sex.rawValue),
            UInt8(clamping: profile.age),
            UInt8(clamping: profile.heightCm)
        ])
    }
}
