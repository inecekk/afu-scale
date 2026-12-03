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
                    ContentUnavailableViewCompat()
                } else {
                    List {
                        statsSection
                        chartSection
                        recordsSection
                    }
                }
            }
            .navigationTitle("历史")
        }
    }

    // MARK: - Sections

    private var statsSection: some View {
        Section("概览") {
            if let latest = sortedDescending.first {
                LabeledContent("最近一次",
                               value: String(format: "%.2f kg", latest.weightKg))
                if let bmi = latest.bmi {
                    LabeledContent("最近 BMI", value: String(format: "%.1f", bmi))
                }
            }
            if let min = recordStore.records.map(\.weightKg).min(),
               let max = recordStore.records.map(\.weightKg).max() {
                LabeledContent("最低 / 最高",
                               value: String(format: "%.2f / %.2f kg", min, max))
            }
            LabeledContent("记录条数", value: "\(recordStore.records.count)")
        }
    }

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

/// iOS 16 没有 ContentUnavailableView（iOS 17 才有），用一个简单占位实现。
private struct ContentUnavailableViewCompat: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "scalemass")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("还没有记录")
                .font(.headline)
            Text("去「测量」页站上秤测一次，这里就会出现历史和趋势。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
    }
}
