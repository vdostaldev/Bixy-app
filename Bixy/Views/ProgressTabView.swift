import Charts
import SwiftData
import SwiftUI

struct ProgressTabView: View {
    @Query(sort: \SessionRecord.start, order: .reverse) private var records: [SessionRecord]

    private let good = Color(red: 0.40, green: 0.80, blue: 0.45)

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    List {
                        Section {
                            ContentUnavailableView(
                                "No sessions yet",
                                systemImage: "chart.bar",
                                description: Text("Start a session on the Home tab. Your history stays on this iPhone."))
                        }
                        PostureFactsSection()
                    }
                    .listStyle(.insetGrouped)
                } else {
                    list
                }
            }
            .navigationTitle("Progress")
        }
    }

    private var list: some View {
        let week = Stats.lastDays(7, from: records)
        let history = Stats.byDay(records).values.sorted { $0.date > $1.date }
        let streak = Stats.streak(records)
        let today = Stats.today(records)

        return List {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(streak)")
                            .font(.system(size: 44, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("day streak")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Today")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(today.uprightPercent.map { "\($0)% upright" } ?? "No data")
                            .font(.headline)
                        Text(today.slouchCount == 1 ? "1 slouch" : "\(today.slouchCount) slouches")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("A day counts toward the streak when it has a session of at least 10 minutes with 70% or more upright.")
            }

            Section("Last 7 days") {
                Chart(week) { day in
                    BarMark(
                        x: .value("Day", day.date, unit: .day),
                        y: .value("Upright", day.uprightPercent ?? 0))
                        .foregroundStyle(day.qualifies ? good : Color(white: 0.45))
                        .cornerRadius(4)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = value.as(Int.self) { Text("\(v)%") }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    }
                }
                .frame(height: 180)
                .padding(.vertical, 8)
            }

            PostureFactsSection()

            Section("History") {
                ForEach(history) { day in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(day.date, format: .dateTime.weekday(.wide).day().month())
                            Text(durationText(day.trackedSeconds))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(day.uprightPercent.map { "\($0)%" } ?? "-")
                                .monospacedDigit()
                            Text(day.slouchCount == 1 ? "1 slouch" : "\(day.slouchCount) slouches")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if day.qualifies {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(good)
                                .accessibilityLabel("Counts toward streak")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func durationText(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) min tracked" }
        return "\(minutes / 60) h \(minutes % 60) min tracked"
    }
}
