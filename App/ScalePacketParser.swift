import Foundation

/// 沃莱 A1（ICOMON FG2508WB）蓝牙数据包解析。
///
/// 协议来源：公开逆向文章 https://www.awen.me/post/bca6fedc.html
/// - 数据来自 FFB2 的 notify，包头 0xAC，常见长度 20 字节
/// - 包类型在 data[2]：0x00 实时、0x80 已稳定未锁定、0x02 最终锁定
/// - 体重在 bytes[10:13]，24 位大端整数：weight_kg = (value - 0x680000) / 1000.0
/// - bytes[4:6] 与 bytes[6:8] 疑似两个频率下的阻抗原始值（Ω）
/// - 体脂率等指标不在包里，是 App 端用 BIA 算法算的，本 App 不推算、不展示
struct ScaleMeasurement: Equatable {
    enum Kind: Equatable {
        case realtime       // 0x00
        case stableUnlocked // 0x80
        case locked         // 0x02
        case unknown(UInt8)
    }

    var kind: Kind
    var weightKg: Double
    var impedance1: Int?
    var impedance2: Int?

    var isLocked: Bool { kind == .locked }
}

enum ScalePacketParser {
    static func parse(_ data: Data) -> ScaleMeasurement? {
        // 至少需要读到 bytes[12]，且包头必须是 0xAC。
        guard data.count >= 13, data[0] == 0xAC else { return nil }

        let kind: ScaleMeasurement.Kind
        switch data[2] {
        case 0x00: kind = .realtime
        case 0x80: kind = .stableUnlocked
        case 0x02: kind = .locked
        default: kind = .unknown(data[2])
        }

        let rawWeight = (Int(data[10]) << 16) | (Int(data[11]) << 8) | Int(data[12])
        let weightKg = Double(rawWeight - 0x680000) / 1000.0

        var impedance1: Int?
        var impedance2: Int?
        if data.count >= 8 {
            impedance1 = (Int(data[4]) << 8) | Int(data[5])
            impedance2 = (Int(data[6]) << 8) | Int(data[7])
        }

        return ScaleMeasurement(kind: kind,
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
