import SwiftUI

struct MeasureView: View {
    @ObservedObject var bluetooth: BluetoothManager
    @ObservedObject var profileStore: ProfileStore

    private var profile: UserProfile { profileStore.current }

    var body: some View {
        NavigationStack {
            GlassEffectContainer(spacing: 24) {
                VStack(spacing: 24) {
                    Spacer()

                    statusPill

                    profileSwitcher

                    weightCard

                    if let weight = bluetooth.liveWeightKg,
                       let bmi = profile.bmi(forWeightKg: weight) {
                        Text(String(format: "BMI %.1f", bmi))
                            .font(.headline)
                    }

                    if bluetooth.liveImpedance1 != nil || bluetooth.liveImpedance2 != nil {
                        Text("原始阻抗：\(bluetooth.liveImpedance1.map(String.init) ?? "-") Ω / \(bluetooth.liveImpedance2.map(String.init) ?? "-") Ω")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if bluetooth.isLocked, let composition = currentComposition {
                        compositionCard(composition)
                    }

                    Spacer()

                    Text("秤平时是休眠的：先轻踩一下 / 站上秤把它唤醒，再点开始测量。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    actionButton

                    if let message = bluetooth.lastErrorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("体衡")
        }
    }

    // MARK: - Body composition (estimated)

    /// 锁定后按当前档案估算的身体成分；未锁定或身高无效时为 nil。
    private var currentComposition: BodyComposition? {
        guard let weight = bluetooth.liveWeightKg else { return nil }
        return BodyCompositionCalculator.compute(weightKg: weight,
                                                 impedanceOhms: bluetooth.liveImpedanceOhms,
                                                 profile: profile)
    }

    /// 身体成分玻璃卡：数值均为公开 BIA 公式估算，卡内明确标注。
    private func compositionCard(_ composition: BodyComposition) -> some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                metricTile("体脂率", String(format: "%.1f%% / %.1f kg",
                                            composition.bodyFatPercent, composition.bodyFatMassKg))
                metricTile("体水分率", String(format: "%.1f%% / %.1f kg",
                                              composition.waterPercent, composition.waterMassKg))
                metricTile("肌肉量", String(format: "%.1f kg / %.1f%%",
                                            composition.muscleMassKg, composition.musclePercent))
                metricTile("骨骼肌", String(format: "%.1f kg / %.1f%%",
                                            composition.skeletalMuscleMassKg, composition.skeletalMusclePercent))
                metricTile("蛋白质", String(format: "%.1f%% / %.1f kg",
                                            composition.proteinPercent, composition.proteinMassKg))
                metricTile("骨量", String(format: "%.1f kg / %.1f%%",
                                          composition.boneMassKg, composition.bonePercent))
                metricTile("皮下脂肪", String(format: "%.1f%% / %.1f kg",
                                              composition.subcutaneousFatPercent, composition.subcutaneousFatMassKg))
                metricTile("BMI", String(format: "%.1f", composition.bmi))
            }
            Text("以上为公开公式估算值，非阿福官方算法，仅供趋势参考。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(.horizontal)
    }

    private func metricTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Member switcher

    /// 当前成员切换胶囊：多人共用一台秤时，上秤前先在这里选对人。
    private var profileSwitcher: some View {
        Menu {
            ForEach(profileStore.profiles) { member in
                Button {
                    profileStore.setCurrent(member.id)
                } label: {
                    if member.id == profileStore.currentId {
                        Label(member.name, systemImage: "checkmark")
                    } else {
                        Text(member.name)
                    }
                }
            }
        } label: {
            Label("当前成员：\(profile.name)", systemImage: "person.crop.circle")
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    // MARK: - Liquid Glass pieces

    /// 连接状态胶囊：可交互玻璃。
    private var statusPill: some View {
        Text(bluetooth.state.label)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal)
    }

    /// 大字体重读数卡片：常规玻璃，圆角 24。
    private var weightCard: some View {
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
        .padding(.vertical, 28)
        .padding(.horizontal, 32)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .padding(.horizontal)
    }

    /// 开始 = glassProminent 主按钮；停止 = glass 次按钮。
    @ViewBuilder
    private var actionButton: some View {
        if bluetooth.state == .scanning || bluetooth.state == .connecting
            || bluetooth.state == .connected || bluetooth.state == .measuring {
            Button(role: .destructive) {
                bluetooth.disconnect()
            } label: {
                Text("停止")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .padding(.horizontal)
        } else {
            Button {
                bluetooth.startScanning()
            } label: {
                Text("开始测量")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal)
        }
    }
}
