import SwiftUI

struct MeasureView: View {
    @ObservedObject var bluetooth: BluetoothManager
    var profile: UserProfile

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                Text(bluetooth.state.label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                VStack(spacing: 6) {
                    if let weight = bluetooth.liveWeightKg {
                        Text(String(format: "%.2f", weight))
                            .font(.system(size: 72, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("kg")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("--.--")
                            .font(.system(size: 72, weight: .bold, design: .rounded))
                            .foregroundStyle(.tertiary)
                        Text("kg")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }

                    if bluetooth.isLocked {
                        Label("已锁定，已保存到历史", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                if let weight = bluetooth.liveWeightKg,
                   let bmi = profile.bmi(forWeightKg: weight) {
                    Text(String(format: "BMI %.1f", bmi))
                        .font(.headline)
                }

                if bluetooth.liveImpedance1 != nil || bluetooth.liveImpedance2 != nil {
                    // 只展示原始阻抗数值，不推算体脂率等指标。
                    Text("原始阻抗：\(bluetooth.liveImpedance1.map(String.init) ?? "-") Ω / \(bluetooth.liveImpedance2.map(String.init) ?? "-") Ω")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("秤平时是休眠的：先轻踩一下 / 站上秤把它唤醒，再点开始测量。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                if bluetooth.state == .scanning || bluetooth.state == .connecting
                    || bluetooth.state == .connected || bluetooth.state == .measuring {
                    Button(role: .destructive) {
                        bluetooth.disconnect()
                    } label: {
                        Text("停止")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .padding(.horizontal)
                } else {
                    Button {
                        bluetooth.startScanning()
                    } label: {
                        Text("开始测量")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }

                if let message = bluetooth.lastErrorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .navigationTitle("简秤")
        }
    }
}
