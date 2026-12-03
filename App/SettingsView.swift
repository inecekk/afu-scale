import SwiftUI

struct SettingsView: View {
    @ObservedObject var profileStore: ProfileStore

    /// 苹果健康同步开关：与 HealthKitManager 共用同一 UserDefaults 键，默认关闭。
    @AppStorage(HealthKitManager.enabledKey) private var healthKitEnabled = false

    @State private var editingProfile: UserProfile?
    @State private var showingNewProfile = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(profileStore.profiles) { member in
                        HStack(spacing: 12) {
                            Button {
                                profileStore.setCurrent(member.id)
                            } label: {
                                Image(systemName: member.id == profileStore.currentId
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(member.id == profileStore.currentId
                                                     ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.name)
                                Text("\(member.sex.label) · \(member.age) 岁 · \(member.heightCm) cm")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("编辑") {
                                editingProfile = member
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                    .onDelete { offsets in
                        profileStore.delete(at: offsets)
                    }

                    Button {
                        showingNewProfile = true
                    } label: {
                        Label("添加成员", systemImage: "person.badge.plus")
                    }
                } header: {
                    Text("成员")
                } footer: {
                    Text("点圆圈切换当前成员。上秤前先选对人：发给秤的参数、BMI 和体脂估算都按当前成员计算。左滑可删除成员（至少保留一个）；删掉的成员其历史记录仍保留在「历史 → 全部成员」里。")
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
                    Text("体衡只连接你自己的沃莱 A1 体脂秤，不联网、不登录，所有数据只保存在这台手机本地。体脂率等指标是蚂蚁阿福用自家算法在 App 端算的，不在秤的蓝牙数据里；体衡显示的是按公开公式估算的值（界面有标注），不是阿福的官方结果。没带秤时也可以在「历史」页右上角手动录入体重。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("说明")
                }
            }
            .navigationTitle("档案")
            .sheet(item: $editingProfile) { member in
                ProfileEditorView(profile: member) { updated in
                    profileStore.update(updated)
                }
            }
            .sheet(isPresented: $showingNewProfile) {
                ProfileEditorView(profile: UserProfile(name: ""), isNew: true) { newMember in
                    profileStore.add(newMember)
                }
            }
        }
    }
}

/// 成员编辑器：姓名、年龄、身高全部手动输入（数字键盘），不用滚轮/步进器。
struct ProfileEditorView: View {
    @Environment(\.dismiss) private var dismiss

    private let originalId: UUID
    private let isNew: Bool
    private let onSave: (UserProfile) -> Void

    @State private var name: String
    @State private var sex: Sex
    @State private var ageText: String
    @State private var heightText: String

    init(profile: UserProfile, isNew: Bool = false, onSave: @escaping (UserProfile) -> Void) {
        self.originalId = profile.id
        self.isNew = isNew
        self.onSave = onSave
        _name = State(initialValue: profile.name)
        _sex = State(initialValue: profile.sex)
        _ageText = State(initialValue: isNew ? "" : String(profile.age))
        _heightText = State(initialValue: isNew ? "" : String(profile.heightCm))
    }

    private var parsedAge: Int? {
        guard let value = Int(ageText), (1...120).contains(value) else { return nil }
        return value
    }

    private var parsedHeight: Int? {
        guard let value = Int(heightText), (80...250).contains(value) else { return nil }
        return value
    }

    private var isValid: Bool { parsedAge != nil && parsedHeight != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("姓名") {
                    TextField("例如：妈妈", text: $name)
                }
                Section("性别") {
                    Picker("性别", selection: $sex) {
                        ForEach(Sex.allCases) { sex in
                            Text(sex.label).tag(sex)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    HStack {
                        Text("年龄")
                        Spacer()
                        TextField("岁", text: $ageText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("岁")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("年龄范围 1–120。")
                }
                Section {
                    HStack {
                        Text("身高")
                        Spacer()
                        TextField("cm", text: $heightText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("cm")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("身高范围 80–250 cm，直接打字输入即可。")
                }
            }
            .navigationTitle(isNew ? "添加成员" : "编辑成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let member = UserProfile(
                            id: originalId,
                            name: trimmed.isEmpty ? "成员" : trimmed,
                            sex: sex,
                            age: parsedAge ?? 30,
                            heightCm: parsedHeight ?? 170)
                        onSave(member)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}
