import SwiftUI

struct SettingsView: View {
    @Binding var profile: UserProfile

    /// 苹果健康同步开关：与 HealthKitManager 共用同一 UserDefaults 键，默认关闭。
    @AppStorage(HealthKitManager.enabledKey) private var healthKitEnabled = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("性别", selection: $profile.sex) {
                        ForEach(Sex.allCases) { sex in
                            Text(sex.label).tag(sex)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("性别")
                } footer: {
                    Text("性别、年龄、身高会随测量命令发给秤（秤用它做内部测量流程），并用于本地计算 BMI。")
                }

                Section("年龄") {
                    Stepper(value: $profile.age, in: 1...120) {
                        LabeledContent("年龄", value: "\(profile.age) 岁")
                    }
                }

                Section("身高") {
                    Stepper(value: $profile.heightCm, in: 80...250) {
                        LabeledContent("身高", value: "\(profile.heightCm) cm")
                    }
                }

                Section {
                    Toggle("同步到苹果健康", isOn: $healthKitEnabled)
                        .disabled(!HealthKitManager.isAvailable)
                    if !HealthKitManager.isAvailable {
                        Text("这台设备不支持苹果健康，无法开启同步。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("苹果健康")
                } footer: {
                    Text("开启后每次称重会把体重写入 iPhone「健康」App，可再在阿福里绑定苹果健康尝试同步。仅写入体重/BMI，不读取任何健康数据。")
                }
                .onChange(of: healthKitEnabled) { _, enabled in
                    // 打开开关时才请求写入授权；拒绝了也不影响本地记录功能。
                    if enabled {
                        Task {
                            await HealthKitManager.shared.requestAuthorization()
                        }
                    }
                }

                Section {
                    Text("体衡只连接你自己的沃莱 A1 体脂秤，不联网、不登录，所有数据只保存在这台手机本地。体脂率等指标是蚂蚁阿福用自家算法在 App 端算的，不在秤的蓝牙数据里，所以体衡不显示体脂率，只显示体重、BMI 和原始阻抗。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("说明")
                }
            }
            .navigationTitle("档案")
        }
    }
}
