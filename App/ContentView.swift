import SwiftUI

struct ContentView: View {
    @StateObject private var recordStore = RecordStore()
    @StateObject private var bluetooth: BluetoothManager
    @State private var profile: UserProfile

    /// 上一次保存锁定记录的时间，用于给同一次上秤的重复锁定包去重。
    @State private var lastSavedAt: Date = .distantPast

    init() {
        let loaded = UserProfile.load()
        _profile = State(initialValue: loaded)
        _bluetooth = StateObject(wrappedValue: BluetoothManager(profile: loaded))
    }

    var body: some View {
        TabView {
            MeasureView(bluetooth: bluetooth, profile: profile)
                .tabItem {
                    Label("测量", systemImage: "scalemass")
                }

            HistoryView(recordStore: recordStore)
                .tabItem {
                    Label("历史", systemImage: "chart.line.uptrend.xyaxis")
                }

            SettingsView(profile: $profile)
                .tabItem {
                    Label("档案", systemImage: "person.crop.circle")
                }
        }
        .onAppear {
            bluetooth.onLockedMeasurement = { measurement in
                saveLocked(measurement)
            }
        }
        .onChange(of: profile) { newProfile in
            newProfile.save()
            bluetooth.profile = newProfile
        }
    }

    private func saveLocked(_ measurement: ScaleMeasurement) {
        // 同一次上秤，秤可能连发多个 0x02 锁定包；3 秒内只存一条。
        let now = Date()
        guard now.timeIntervalSince(lastSavedAt) > 3 else { return }
        lastSavedAt = now

        let record = WeightRecord(date: now,
                                  weightKg: measurement.weightKg,
                                  impedance1: measurement.impedance1,
                                  impedance2: measurement.impedance2,
                                  heightCm: profile.heightCm)
        recordStore.add(record)

        // v2 苹果健康中转（可选、默认关）：本地保存成功后顺带写入苹果健康，
        // 供阿福绑定苹果健康时尝试读取。去重已在上方完成，所以不会重复写；
        // 未开启/未授权/不可用时 HealthKitManager 内部会静默跳过，不影响本地记录。
        HealthKitManager.shared.saveWeight(kg: record.weightKg,
                                           bmi: record.bmi,
                                           date: record.date)
    }
}
