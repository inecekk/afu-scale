import Charts
import SwiftUI

struct HistoryView: View {
    @ObservedObject var recordStore: RecordStore
    @ObservedObject var profileStore: ProfileStore

    /// nil = 全部成员。
    @State private var filterProfileId: UUID?
    @State private var showingManualEntry = false

    private var filteredRecords: [WeightRecord] {
        guard let filterProfileId else { return recordStore.records }
        return recordStore.records.filter {
            ($0.profileId ?? profileStore.profiles.first?.id) == filterProfileId
        }
    }

    private var sortedDescending: [WeightRecord] {
        filteredRecords.sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            Group {
                if recordStore.records.isEmpty {
                    ContentUnavailableView {
                        Label("还没有记录", systemImage: "scalemass")
                    } description: {
                        Text("去「测量」页站上秤测一次，或者点右上角 + 手动录入一笔。")
                    }
                } else if filteredRecords.isEmpty {
                    ContentUnavailableView {
                        Label("该成员还没有记录", systemImage: "person.crop.circle")
                    } description: {
                        Text("换个成员看看，或者给这个成员录入第一笔。")
                    }
                } else {
                    VStack(spacing: 16) {
                        statsCard
                        List {
                            chartSection
                            recordsSection
                        }
                    }
                }
            }
            .navigationTitle("历史")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            filterProfileId = nil
                        } label: {
                            if filterProfileId == nil {
                                Label("全部成员", systemImage: "checkmark")
                            } else {
                                Text("全部成员")
                            }
                        }
                        ForEach(profileStore.profiles) { member in
                            Button {
                                filterProfileId = member.id
                            } label: {
                                if filterProfileId == member.id {
                                    Label(member.name, systemImage: "checkmark")
                                } else {
                                    Text(member.name)
                                }
                            }
                        }
                    } label: {
                        Label(filterLabel, systemImage: "person.2")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingManualEntry = true
                    } label: {
                        Label("手动录入", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingManualEntry) {
                ManualEntryView(profileStore: profileStore) { record in
                    recordStore.add(record)
                    HealthKitManager.shared.saveWeight(kg: record.weightKg,
                                                       bmi: record.bmi,
                                                       bodyFatPercent: record.composition?.bodyFatPercent,
                                                       date: record.date)
                }
            }
        }
    }

    private var filterLabel: String {
        guard let filterProfileId,
              let member = profileStore.profile(id: filterProfileId) else {
            return "全部成员"
        }
        return member.name
    }

    // MARK: - Stats glass card

    private var statsCard: some View {
        VStack(spacing: 10) {
            if let latest = sortedDescending.first {
                statsRow("最近一次",
                         value: String(format: "%.2f kg", latest.weightKg))
                if let bmi = latest.bmi {
                    statsRow("最近 BMI", value: String(format: "%.1f", bmi))
                }
            }
            if let min = filteredRecords.map(\.weightKg).min(),
               let max = filteredRecords.map(\.weightKg).max() {
                statsRow("最低 / 最高",
                         value: String(format: "%.2f / %.2f kg", min, max))
            }
            statsRow("记录条数", value: "\(filteredRecords.count)")
        }
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .padding(.horizontal)
        .padding(.top)
    }

    private func statsRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Sections

    private var chartSection: some View {
        Section("趋势") {
            Chart(filteredRecords) { record in
                LineMark(
                    x: .value("日期", record.date),
                    y: .value("体重(kg)", record.weightKg)
                )
                PointMark(
                    x: .value("日期", record.date),
                    y: .value("体重(kg)", record.weightKg)
                )
            }
            .frame(height: 180)
        }
    }

    private var recordsSection: some View {
        Section("全部记录") {
            ForEach(sortedDescending) { record in
                NavigationLink {
                    RecordDetailView(record: record,
                                     profileStore: profileStore,
                                     recordStore: recordStore)
                } label: {
                    recordRow(record)
                }
                .contextMenu {
                    Menu("改归属") {
                        ForEach(profileStore.profiles) { member in
                            Button(member.name) {
                                var moved = record
                                moved.profileId = member.id
                                recordStore.update(moved)
                            }
                        }
                    }
                }
            }
            .onDelete { offsets in
                for index in offsets {
                    recordStore.delete(sortedDescending[index])
                }
            }
        }
    }

    private func recordRow(_ record: WeightRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(String(format: "%.2f kg", record.weightKg))
                    .font(.headline)
                if let bmi = record.bmi {
                    Text(String(format: "BMI %.1f", bmi))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(record.date, format: .dateTime.month().day().hour().minute())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if filterProfileId == nil {
                Text(profileStore.profile(id: record.profileId)?.name ?? "已删除的成员")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if record.impedance1 != nil || record.impedance2 != nil {
                Text("原始阻抗：\(record.impedance1.map(String.init) ?? "-") Ω / \(record.impedance2.map(String.init) ?? "-") Ω")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let composition = record.composition {
                Text(String(format: "体脂 %.1f%% · 水分 %.1f%% · 肌肉 %.1f kg（估算）",
                            composition.bodyFatPercent,
                            composition.waterPercent,
                            composition.muscleMassKg))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 记录详情：点历史列表里的一条记录进来，看完整信息，
/// 也可以在这里改归属或删除。
struct RecordDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileStore: ProfileStore
    @ObservedObject var recordStore: RecordStore
    @State private var working: WeightRecord

    init(record: WeightRecord,
         profileStore: ProfileStore,
         recordStore: RecordStore) {
        self.profileStore = profileStore
        self.recordStore = recordStore
        _working = State(initialValue: record)
    }

    var body: some View {
        List {
            Section("概览") {
                detailRow("成员", profileStore.profile(id: working.profileId)?.name ?? "已删除的成员")
                detailRow("日期", working.date.formatted(date: .complete, time: .omitted))
                detailRow("时间", working.date.formatted(date: .omitted, time: .shortened))
                detailRow("体重", String(format: "%.2f kg", working.weightKg))
                if let bmi = working.bmi {
                    detailRow("BMI", String(format: "%.1f", bmi))
                }
                detailRow("测量时身高", "\(working.heightCm) cm")
            }

            if working.impedance1 != nil || working.impedance2 != nil {
                Section("原始阻抗（秤的蓝牙原始数值）") {
                    detailRow("阻抗 1", working.impedance1.map { "\($0) Ω" } ?? "-")
                    detailRow("阻抗 2", working.impedance2.map { "\($0) Ω" } ?? "-")
                }
            }

            if let composition = working.composition {
                Section {
                    detailRow("体脂率", String(format: "%.1f%% / %.1f kg",
                                               composition.bodyFatPercent, composition.bodyFatMassKg))
                    detailRow("体水分率", String(format: "%.1f%% / %.1f kg",
                                                 composition.waterPercent, composition.waterMassKg))
                    detailRow("肌肉量", String(format: "%.1f kg / %.1f%%",
                                               composition.muscleMassKg, composition.musclePercent))
                    detailRow("骨骼肌", String(format: "%.1f kg / %.1f%%",
                                               composition.skeletalMuscleMassKg, composition.skeletalMusclePercent))
                    detailRow("蛋白质", String(format: "%.1f%% / %.1f kg",
                                               composition.proteinPercent, composition.proteinMassKg))
                    detailRow("骨量", String(format: "%.1f kg / %.1f%%",
                                             composition.boneMassKg, composition.bonePercent))
                    detailRow("皮下脂肪", String(format: "%.1f%% / %.1f kg",
                                                composition.subcutaneousFatPercent, composition.subcutaneousFatMassKg))
                    detailRow("估算所用阻抗",
                              composition.impedanceUsedOhms.map { "\($0) Ω" } ?? "无（回退公式）")
                } header: {
                    Text("身体成分（估算）")
                } footer: {
                    Text("按公开 BIA 经验公式估算，非阿福官方算法，仅供趋势参考。手动录入的记录没有阻抗，体脂走无阻抗回退公式。")
                }
            }

            Section {
                Menu {
                    ForEach(profileStore.profiles) { member in
                        Button(member.name) {
                            working.profileId = member.id
                            recordStore.update(working)
                        }
                    }
                } label: {
                    HStack {
                        Text("改归属")
                        Spacer()
                        Text(profileStore.profile(id: working.profileId)?.name ?? "已删除的成员")
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Button("删除这条记录", role: .destructive) {
                    recordStore.delete(working)
                    dismiss()
                }
            }
        }
        .navigationTitle("记录详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
    }
}

/// 手动录入体重：选成员、打字输入体重（小数键盘）、选日期。
/// 没有阻抗，身体成分走无阻抗回退公式估算。
struct ManualEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileStore: ProfileStore
    let onSave: (WeightRecord) -> Void

    @State private var memberId: UUID
    @State private var weightText: String = ""
    @State private var date: Date = Date()

    init(profileStore: ProfileStore, onSave: @escaping (WeightRecord) -> Void) {
        self.profileStore = profileStore
        self.onSave = onSave
        _memberId = State(initialValue: profileStore.currentId)
    }

    private var parsedWeight: Double? {
        let normalized = weightText.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), (20...400).contains(value) else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("成员") {
                    Picker("记到谁名下", selection: $memberId) {
                        ForEach(profileStore.profiles) { member in
                            Text(member.name).tag(member.id)
                        }
                    }
                }
                Section {
                    HStack {
                        Text("体重")
                        Spacer()
                        TextField("kg", text: $weightText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                        Text("kg")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("体重（手动输入）")
                } footer: {
                    Text("范围 20–400 kg。手动记录没有阻抗，体脂等指标用无阻抗公式估算。")
                }
                Section("日期") {
                    DatePicker("时间", selection: $date)
                }
            }
            .navigationTitle("手动录入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let weight = parsedWeight,
                              let member = profileStore.profile(id: memberId) else { return }
                        let composition = BodyCompositionCalculator.compute(
                            weightKg: weight,
                            impedanceOhms: nil,
                            profile: member)
                        let record = WeightRecord(date: date,
                                                  weightKg: weight,
                                                  heightCm: member.heightCm,
                                                  composition: composition,
                                                  profileId: member.id)
                        onSave(record)
                        dismiss()
                    }
                    .disabled(parsedWeight == nil)
                }
            }
        }
    }
}
