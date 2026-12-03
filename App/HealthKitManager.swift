import Foundation
import HealthKit

/// 苹果健康（HealthKit）中转桥：把体衡测到的体重 / BMI **写入** iPhone「健康」App。
///
/// 设计约束（v2）：
/// - 只写不读：只申请 bodyMass（体重）与 bodyMassIndex（BMI）两个类型的写入（share）权限，
///   不申请任何读取权限。
/// - 默认关闭：UserDefaults `healthKitEnabled` 默认 false，用户在「档案」页手动打开开关后才写。
/// - 完全可选、失败无感：HealthKit 不可用、未授权或写入失败时一律静默跳过/仅打印日志，
///   本地记录照常保存，App 行为与 v1 完全一致。
final class HealthKitManager {

    static let shared = HealthKitManager()

    /// 用户开关的 UserDefaults 键（与 SettingsView 的 @AppStorage 共用同一个键）。
    static let enabledKey = "healthKitEnabled"

    private let store: HKHealthStore?

    private init() {
        store = Self.isAvailable ? HKHealthStore() : nil
    }

    /// 设备是否支持 HealthKit（iPad 等不支持的设备返回 false）。
    static var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    /// 用户是否已在设置里打开同步开关。
    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    /// 只申请写入这三个类型，不读任何数据。
    private var typesToShare: Set<HKSampleType> {
        var types: Set<HKSampleType> = []
        if let bodyMass = HKQuantityType.quantityType(forIdentifier: .bodyMass) {
            types.insert(bodyMass)
        }
        if let bmi = HKQuantityType.quantityType(forIdentifier: .bodyMassIndex) {
            types.insert(bmi)
        }
        if let bodyFat = HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage) {
            types.insert(bodyFat)
        }
        return types
    }

    /// 请求写入授权。用户打开开关时调用；不可用或失败时静默返回 false，不打扰 UI。
    @discardableResult
    func requestAuthorization() async -> Bool {
        guard let store, Self.isAvailable else { return false }
        do {
            // toShare 只含体重/BMI；read 传空集 —— 本 App 不读取任何健康数据。
            try await store.requestAuthorization(toShare: typesToShare, read: [])
            return true
        } catch {
            print("[HealthKit] 授权请求失败: \(error.localizedDescription)")
            return false
        }
    }

    /// 保存一次称重结果到苹果健康。
    ///
    /// - 开关未开、HealthKit 不可用时直接跳过；
    /// - 授权状态无法可靠查询写入权限（系统出于隐私不告知 share 授权结果），
    ///   因此直接尝试保存，失败只打印日志、绝不抛给 UI。
    func saveWeight(kg: Double, bmi: Double?, bodyFatPercent: Double? = nil, date: Date) {
        guard isEnabled, let store, Self.isAvailable else { return }

        var samples: [HKQuantitySample] = []

        if let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass) {
            let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
            samples.append(HKQuantitySample(type: bodyMassType,
                                            quantity: quantity,
                                            start: date,
                                            end: date))
        }

        if let bmi, let bmiType = HKQuantityType.quantityType(forIdentifier: .bodyMassIndex) {
            let quantity = HKQuantity(unit: .count(), doubleValue: bmi)
            samples.append(HKQuantitySample(type: bmiType,
                                            quantity: quantity,
                                            start: date,
                                            end: date))
        }

        // 体脂率是体衡的估算值（非阿福官方算法）；HealthKit 的 percent 单位是分数，25% 写 0.25。
        if let bodyFatPercent,
           let bodyFatType = HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage) {
            let quantity = HKQuantity(unit: .percent(), doubleValue: bodyFatPercent / 100.0)
            samples.append(HKQuantitySample(type: bodyFatType,
                                            quantity: quantity,
                                            start: date,
                                            end: date))
        }

        guard !samples.isEmpty else { return }

        store.save(samples) { success, error in
            if !success {
                print("[HealthKit] 写入体重失败: \(error?.localizedDescription ?? "未知错误")")
            }
        }
    }
}
