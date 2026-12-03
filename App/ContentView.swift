import SwiftUI

struct ContentView: View {
    @StateObject private var recordStore = RecordStore()
    @StateObject private var profileStore: ProfileStore
    @StateObject private var bluetooth: BluetoothManager

    /// 上一次保存锁定记录的时间，用于给同一次上秤的重复锁定包去重。
    @State private var lastSavedAt: Date = .distantPast

    init() {
        let store = ProfileStore()
        _profileStore = StateObject(wrappedValue: store)
        _bluetooth = StateObject(wrappedValue: BluetoothManager(profile: store.current))
    }

    var body: some View {
        TabView {
            MeasureView(bluetooth: bluetooth, profileStore: profileStore)
                .tabItem {
                    Label("测量", systemImage: "scalemass")
                }

            HistoryView(recordStore: recordStore, profileStore: profileStore)
                .tabItem {
                    Label("历史", systemImage: "chart.line.uptrend.xyaxis")
                }

            SettingsView(profileStore: profileStore)
                .tabItem {
                    Label("档案", systemImage: "person.crop.circle")
                }
        }
        .onAppear {
            bluetooth.onLockedMeasurement = { measurement in
                saveLocked(measurement)
            }
        }
        .onChange(of: profileStore.currentId) { _, _ in
            // 切换成员后，下一次测量发给秤的参数和估算都按新成员。
            bluetooth.profile = profileStore.current
        }
    }

    private func saveLocked(_ measurement: ScaleMeasurement) {
        // 同一次上秤，秤可能连发多个 0x02 锁定包；3 秒内只存一条。
        let now = Date()
        guard now.timeIntervalSince(lastSavedAt) > 3 else { return }
        lastSavedAt = now

        let profile = profileStore.current

        // 锁定包自带阻抗优先；没有（或为 0）时用连接层最近收到的阻抗
        // （协议 B 的阻抗可能单独走 0xD6 包，先后到达）。
        let impedanceOhms = (measurement.impedanceOhms ?? 0) > 0
            ? measurement.impedanceOhms
            : bluetooth.liveImpedanceOhms

        // v3 身体成分估算：公开 BIA 经验公式，非阿福官方算法，界面有标注。
        let composition = BodyCompositionCalculator.compute(
            weightKg: measurement.weightKg,
            impedanceOhms: impedanceOhms,
            profile: profile)

        let record = WeightRecord(date: now,
                                  weightKg: measurement.weightKg,
                                  impedance1: measurement.impedance1,
                                  impedance2: measurement.impedance2,
                                  heightCm: profile.heightCm,
                                  composition: composition,
                                  profileId: profile.id)
        recordStore.add(record)

        // 苹果健康中转（可选、默认关）：本地保存成功后顺带写入苹果健康，
        // 供阿福绑定苹果健康时尝试读取。去重已在上方完成，所以不会重复写；
        // 未开启/未授权/不可用时 HealthKitManager 内部会静默跳过，不影响本地记录。
        HealthKitManager.shared.saveWeight(kg: record.weightKg,
                                           bmi: record.bmi,
                                           bodyFatPercent: composition?.bodyFatPercent,
                                           date: record.date)
    }
}
