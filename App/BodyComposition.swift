import Foundation

/// 身体成分估算结果。
///
/// 重要说明：体脂率、水分、肌肉等指标**不在蓝牙包里**，秤只给出体重和电阻抗，
/// 这些数值是 App 端按公开的 BIA 经验公式（Deurenberg 体脂公式族）估算的，
/// 不是蚂蚁阿福官方算法的结果，与阿福 App 的显示会有出入，仅供趋势参考，
/// 不作任何医疗用途。公式思路参考了公开资料与同类开源实现，本文件为独立实现。
struct BodyComposition: Codable, Equatable {
    var bmi: Double
    /// 估算所用的阻抗（Ω）；为 nil 表示当时没有阻抗、体脂走的是无阻抗回退公式。
    var impedanceUsedOhms: Int?

    var bodyFatPercent: Double
    var bodyFatMassKg: Double
    var waterPercent: Double
    var waterMassKg: Double
    var muscleMassKg: Double
    var musclePercent: Double
    var skeletalMuscleMassKg: Double
    var skeletalMusclePercent: Double
    var proteinPercent: Double
    var proteinMassKg: Double
    var boneMassKg: Double
    var bonePercent: Double
    var subcutaneousFatPercent: Double
    var subcutaneousFatMassKg: Double
}

enum BodyCompositionCalculator {
    /// 由体重 + 阻抗（可缺失）+ 用户档案估算身体成分。身高无效时返回 nil。
    static func compute(weightKg: Double,
                        impedanceOhms: Int?,
                        profile: UserProfile) -> BodyComposition? {
        guard weightKg > 0, profile.heightCm > 0 else { return nil }
        let heightM = Double(profile.heightCm) / 100.0
        let bmi = weightKg / (heightM * heightM)
        let isMale = profile.sex == .male
        let age = Double(profile.age)

        // 体脂率：有阻抗走 BIA 经验式，无阻抗回退 Deurenberg 公式；结果钳制在 5%–55%。
        let fatPercent: Double
        if let impedanceOhms, impedanceOhms > 0 {
            let imp = Double(impedanceOhms)
            fatPercent = isMale
                ? 0.18 * bmi + 0.012 * age + 0.018 * imp - 3.2
                : 0.26 * bmi + 0.011 * age + 0.020 * imp - 2.5
        } else {
            fatPercent = 1.20 * bmi + 0.23 * age + (isMale ? -10.8 : 0.0) - 5.4
        }
        let fat = clamp(fatPercent, 5, 55)

        // 其余指标由体脂率派生（公开的经验比例关系）。
        let water = clamp(69.7 - fat * 0.55, 35, 75)
        let bone = clamp(weightKg * (isMale ? 0.047 : 0.040), 1.5, 5.5)
        let protein = clamp(16.0 + (water - 50) * 0.12, 10, 24)
        let muscleMass = max(weightKg * (1 - fat / 100) - bone, 0)
        let skeletalMass = muscleMass * 0.526
        let subcutaneousPercent = fat * 0.72

        return BodyComposition(
            bmi: bmi,
            impedanceUsedOhms: (impedanceOhms ?? 0) > 0 ? impedanceOhms : nil,
            bodyFatPercent: fat,
            bodyFatMassKg: weightKg * fat / 100,
            waterPercent: water,
            waterMassKg: weightKg * water / 100,
            muscleMassKg: muscleMass,
            musclePercent: percent(muscleMass, of: weightKg),
            skeletalMuscleMassKg: skeletalMass,
            skeletalMusclePercent: percent(skeletalMass, of: weightKg),
            proteinPercent: protein,
            proteinMassKg: weightKg * protein / 100,
            boneMassKg: bone,
            bonePercent: percent(bone, of: weightKg),
            subcutaneousFatPercent: subcutaneousPercent,
            subcutaneousFatMassKg: weightKg * subcutaneousPercent / 100
        )
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }

    private static func percent(_ part: Double, of total: Double) -> Double {
        total > 0 ? part / total * 100 : 0
    }
}
