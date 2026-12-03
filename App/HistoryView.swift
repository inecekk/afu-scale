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

/// 记录详情：点历史列表里的一条记录进来，看完整信息。
/// 越详细越直观：大号体重 + BMI 等级色标 + 与上次/平均/最高最低对比 +
/// 成分条形图 + 参考范围评价，也能在这里改归属或删除。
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

    // MARK: - Derived context

    private var member: UserProfile? {
        profileStore.profile(id: working.profileId)
    }

    /// 同一成员的全部记录（时间正序），老记录（无 profileId）归第一个成员。
    private var memberRecords: [WeightRecord] {
        let ownerId = working.profileId ?? profileStore.profiles.first?.id
        return recordStore.records
            .filter { ($0.profileId ?? profileStore.profiles.first?.id) == ownerId }
            .sorted { $0.date < $1.date }
    }

    private var previous: WeightRecord? {
        memberRecords.last { $0.date < working.date && $0.id != working.id }
    }

    private var positionText: String? {
        guard let index = memberRecords.firstIndex(where: { $0.id == working.id }) else { return nil }
        return "第 \(index + 1) 次 / 共 \(memberRecords.count) 次"
    }

    /// BMI 分级：按新加坡卫生促进局（HPB）亚洲成人标准
    /// （偏瘦 <18.5、正常 18.5–22.9、超重 23–27.4、肥胖 ≥27.5），
    /// 比中国/WHO 标准的 24/28 更严，因为亚洲人同 BMI 下体脂更高。
    private var bmiCategory: (label: String, color: Color)? {
        guard let bmi = working.bmi else { return nil }
        switch bmi {
        case ..<18.5: return ("偏瘦", .blue)
        case ..<23: return ("正常", .green)
        case ..<27.5: return ("超重", .orange)
        default: return ("肥胖", .red)
        }
    }

    /// 体脂率参考评价（通用成人参考区间，按性别区分；仅供参考，非医疗判断）。
    private var fatAssessment: (label: String, color: Color)? {
        guard let composition = working.composition, let member else { return nil }
        let fat = composition.bodyFatPercent
        if member.sex == .male {
            switch fat {
            case ..<6: return ("偏低", .blue)
            case ..<14: return ("运动型", .green)
            case ..<18: return ("健康", .green)
            case ..<25: return ("偏高", .orange)
            default: return ("高", .red)
            }
        } else {
            switch fat {
            case ..<14: return ("偏低", .blue)
            case ..<21: return ("运动型", .green)
            case ..<25: return ("健康", .green)
            case ..<32: return ("偏高", .orange)
            default: return ("高", .red)
            }
        }
    }

    var body: some View {
        List {
            headerSection
            comparisonSection
            bmiSection
            compositionSection
            impedanceSection
            metaSection
            manageSection
        }
        .navigationTitle("记录详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Header

    private var headerSection: some View {
        Section {
            VStack(spacing: 8) {
                Text(member?.name ?? "已删除的成员")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.2f", working.weightKg))
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("kg")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                if let bmi = working.bmi, let category = bmiCategory {
                    HStack(spacing: 6) {
                        Text(String(format: "BMI %.1f", bmi))
                            .font(.headline)
                        Text(category.label)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(category.color.opacity(0.18), in: .capsule)
                            .foregroundStyle(category.color)
                    }
                }
                Text(working.date.formatted(date: .complete, time: .shortened))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let positionText {
                    Text(positionText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Comparison

    @ViewBuilder
    private var comparisonSection: some View {
        if previous != nil || memberRecords.count > 1 {
            Section("和之前比") {
                if let previous {
                    let delta = working.weightKg - previous.weightKg
                    HStack {
                        Text("较上一次")
                        Spacer()
                        Text(String(format: "%@%.2f kg", delta > 0 ? "+" : (delta < 0 ? "−" : "±"), abs(delta)))
                            .fontWeight(.semibold)
                            .foregroundStyle(delta > 0.005 ? .orange : (delta < -0.005 ? .blue : .secondary))
                        Image(systemName: delta > 0.005 ? "arrow.up" : (delta < -0.005 ? "arrow.down" : "arrow.right"))
                            .font(.footnote)
                            .foregroundStyle(delta > 0.005 ? .orange : (delta < -0.005 ? .blue : .secondary))
                    }
                    detailRow("上一次体重", String(format: "%.2f kg（%@）",
                                                  previous.weightKg,
                                                  previous.date.formatted(date: .abbreviated, time: .omitted)))
                }
                if memberRecords.count > 1 {
                    let weights = memberRecords.map(\.weightKg)
                    let average = weights.reduce(0, +) / Double(weights.count)
                    detailRow("该成员平均", String(format: "%.2f kg", average))
                    if let min = weights.min(), let max = weights.max() {
                        detailRow("该成员最低 / 最高",
                                  String(format: "%.2f / %.2f kg", min, max))
                    }
                }
            }
        }
    }

    // MARK: - BMI gauge

    @ViewBuilder
    private var bmiSection: some View {
        if let bmi = working.bmi {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    BMIGaugeBar(bmi: bmi)
                    HStack {
                        Text("偏瘦 <18.5")
                        Spacer()
                        Text("正常 18.5–22.9")
                        Spacer()
                        Text("超重 23–27.4")
                        Spacer()
                        Text("肥胖 ≥27.5")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            } header: {
                Text("BMI 位置")
            } footer: {
                Text("按新加坡卫生促进局（HPB）亚洲成人 BMI 分级：亚洲人相同 BMI 下体脂率更高，所以门槛比 WHO 的 25/30、中国的 24/28 都严。BMI 只看身高体重，不区分肌肉和脂肪，请结合体脂率一起看。")
            }
        }
    }

    // MARK: - Composition with bars

    @ViewBuilder
    private var compositionSection: some View {
        if let composition = working.composition {
            Section {
                metricBar("体脂率", percent: composition.bodyFatPercent,
                          text: String(format: "%.1f%% / %.1f kg",
                                       composition.bodyFatPercent, composition.bodyFatMassKg),
                          color: .orange,
                          assessment: fatAssessment)
                metricBar("体水分率", percent: composition.waterPercent,
                          text: String(format: "%.1f%% / %.1f kg",
                                       composition.waterPercent, composition.waterMassKg),
                          color: .blue,
                          assessment: nil)
                metricBar("肌肉量", percent: composition.musclePercent,
                          text: String(format: "%.1f kg / %.1f%%",
                                       composition.muscleMassKg, composition.musclePercent),
                          color: .green,
                          assessment: nil)
                metricBar("骨骼肌", percent: composition.skeletalMusclePercent,
                          text: String(format: "%.1f kg / %.1f%%",
                                       composition.skeletalMuscleMassKg, composition.skeletalMusclePercent),
                          color: .teal,
                          assessment: nil)
                metricBar("蛋白质", percent: composition.proteinPercent,
                          text: String(format: "%.1f%% / %.1f kg",
                                       composition.proteinPercent, composition.proteinMassKg),
                          color: .purple,
                          assessment: nil)
                metricBar("骨量", percent: composition.bonePercent,
                          text: String(format: "%.1f kg / %.1f%%",
                                       composition.boneMassKg, composition.bonePercent),
                          color: .gray,
                          assessment: nil)
                metricBar("皮下脂肪", percent: composition.subcutaneousFatPercent,
                          text: String(format: "%.1f%% / %.1f kg",
                                       composition.subcutaneousFatPercent, composition.subcutaneousFatMassKg),
                          color: .pink,
                          assessment: nil)
            } header: {
                Text("身体成分（估算）")
            } footer: {
                Text("条形为该项占体重的百分比。全部按公开 BIA 经验公式估算，非阿福官方算法，仅供趋势参考；\(composition.impedanceUsedOhms.map { "本次估算用了阻抗 \($0) Ω。" } ?? "本次没有阻抗，体脂走无阻抗回退公式，误差会更大。")")
            }
        }
    }

    private func metricBar(_ title: String,
                           percent: Double,
                           text: String,
                           color: Color,
                           assessment: (label: String, color: Color)?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                if let assessment {
                    Text(assessment.label)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(assessment.color.opacity(0.18), in: .capsule)
                        .foregroundStyle(assessment.color)
                }
                Spacer()
                Text(text)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule().fill(color.opacity(0.75))
                        .frame(width: geo.size.width * CGFloat(min(max(percent, 0), 100) / 100))
                }
            }
            .frame(height: 6)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Impedance / meta / manage

    @ViewBuilder
    private var impedanceSection: some View {
        if working.impedance1 != nil || working.impedance2 != nil {
            Section {
                detailRow("阻抗 1", working.impedance1.map { "\($0) Ω" } ?? "-")
                detailRow("阻抗 2", working.impedance2.map { "\($0) Ω" } ?? "-")
            } header: {
                Text("原始阻抗")
            } footer: {
                Text("秤蓝牙包里的原始电阻值，体脂估算就是由它和体重、身高、年龄算出来的；数值越低通常表示身体水分/肌肉导电越好。")
            }
        }
    }

    private var metaSection: some View {
        Section("测量信息") {
            detailRow("成员", member?.name ?? "已删除的成员")
            if let member {
                detailRow("成员档案", "\(member.sex.label) · \(member.age) 岁 · \(member.heightCm) cm")
            }
            detailRow("测量时身高", "\(working.heightCm) cm")
            detailRow("测量方式",
                      (working.impedance1 != nil || working.impedance2 != nil)
                      ? "秤蓝牙测量" : "手动录入 / 无阻抗")
        }
    }

    private var manageSection: some View {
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
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(member?.name ?? "已删除的成员")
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

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
    }
}

/// BMI 刻度条：15–40 四段等级色（新加坡 HPB 分级界线 18.5 / 23 / 27.5），
/// 三角标记当前位置。单独成 View 是因为 ViewBuilder 闭包里不能声明本地函数。
struct BMIGaugeBar: View {
    let bmi: Double

    private let minV = 15.0
    private let maxV = 40.0

    private func x(_ value: Double, width: CGFloat) -> CGFloat {
        CGFloat((min(max(value, minV), maxV) - minV) / (maxV - minV)) * width
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    Color.blue.frame(width: x(18.5, width: w))
                    Color.green.frame(width: x(23, width: w) - x(18.5, width: w))
                    Color.orange.frame(width: x(27.5, width: w) - x(23, width: w))
                    Color.red.frame(width: w - x(27.5, width: w))
                }
                .frame(height: 10)
                .clipShape(.capsule)
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.primary)
                    .offset(x: x(bmi, width: w) - 5, y: 12)
            }
        }
        .frame(height: 26)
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
