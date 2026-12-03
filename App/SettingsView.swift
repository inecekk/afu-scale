import SwiftUI

struct SettingsView: View {
    @Binding var profile: UserProfile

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
                    Text("简秤只连接你自己的沃莱 A1 体脂秤，不联网、不登录，所有数据只保存在这台手机本地。体脂率等指标是蚂蚁阿福用自家算法在 App 端算的，不在秤的蓝牙数据里，所以简秤不显示体脂率，只显示体重、BMI 和原始阻抗。")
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
