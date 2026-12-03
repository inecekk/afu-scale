import Charts
import SwiftUI

struct HistoryView: View {
    @ObservedObject var recordStore: RecordStore

    private var sortedDescending: [WeightRecord] {
        recordStore.records.sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            Group {
                if recordStore.records.isEmpty {
                    ContentUnavailableView {
                        Label("还没有记录", systemImage: "scalemass")
                    } description: {
                        Text("去「测量」页站上秤测一次，这里就会出现历史和趋势。")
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
        }
    }

    // MARK: - Stats glass card
    //
    // 概览做成列表上方的一张独立玻璃卡（不在 List 行内用 glassEffect，
    // 避免列表复用/裁切与玻璃材质冲突）；下面的记录行保持普通样式。

    private var statsCard: some View {
        VStack(spacing: 10) {
            if let latest = sortedDescending.first {
                statsRow("最近一次",
                         value: String(format: "%.2f kg", latest.weightKg))
                if let bmi = latest.bmi {
                    statsRow("最近 BMI", value: String(format: "%.1f", bmi))
                }
            }
            if let min = recordStore.records.map(\.weightKg).min(),
               let max = recordStore.records.map(\.weightKg).max() {
                statsRow("最低 / 最高",
                         value: String(format: "%.2f / %.2f kg", min, max))
            }
            statsRow("记录条数", value: "\(recordStore.records.count)")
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
            Chart(recordStore.records) { record in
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
            .onDelete { offsets in
                for index in offsets {
                    recordStore.delete(sortedDescending[index])
                }
            }
        }
    }
}
