//
//  HistoryView.swift
//  LibreBase
//
//  Created by Michel Storms on 15/10/2026.
//

import Charts
import SwiftUI

/// Recent weigh-ins and a weight trend, read back from Apple Health so Health
/// stays the source of truth (#16). Includes weights from any app, not just
/// LibreBase.
struct HistoryView: View {
    @EnvironmentObject var health: Health
    @Environment(\.dismiss) private var dismiss
    @AppStorage("heightCm") private var heightCm = 0.0

    let useMetric: Bool

    enum Range: String, CaseIterable, Identifiable {
        case month = "30 days"
        case quarter = "90 days"
        case year = "1 year"

        var id: Self { self }

        var days: Int {
            switch self {
            case .month:   return 30
            case .quarter: return 90
            case .year:    return 365
            }
        }
    }

    /// What the chart plots. Composition comes from `CompositionStore` (#86).
    enum Metric: String, CaseIterable, Identifiable {
        case weight = "Weight"
        case fat = "Fat"
        case water = "Water"
        case muscle = "Muscle"
        case bone = "Bone"

        var id: Self { self }
    }

    @State private var range: Range = .quarter
    @State private var metric: Metric = .weight
    @State private var compositions: [UUID: StoredComposition] = [:]
    @State private var weighIns: [WeighIn] = []
    @State private var isLoading = true
    @State private var pendingDelete: WeighIn?
    @State private var deleteError: String?

    private var unit: String { useMetric ? "kg" : "lb" }

    private func display(_ kg: Double) -> Double { useMetric ? kg : kg / 0.45359237 }

    private func bmi(_ kg: Double) -> Double? {
        guard heightCm > 0 else { return nil }
        let m = heightCm / 100
        return kg / (m * m)
    }

    /// The charted value for a weigh-in, nil when it has none for this metric.
    private func value(_ w: WeighIn) -> Double? {
        switch metric {
        case .weight: return display(w.weightKg)
        case .fat:    return compositions[w.id]?.fatPct
        case .water:  return compositions[w.id]?.waterPct
        case .muscle: return compositions[w.id]?.musclePct
        case .bone:   return compositions[w.id]?.bonePct
        }
    }

    private var metricUnit: String { metric == .weight ? unit : "%" }

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
    }

    /// Weigh-ins with a value for the chosen metric, newest first.
    private var points: [Point] {
        weighIns.compactMap { w in value(w).map { Point(id: w.id, date: w.date, value: $0) } }
    }

    /// Composition metrics any weigh-in in range has; the picker only appears
    /// when there is something besides weight to show.
    private var availableMetrics: [Metric] {
        Metric.allCases.filter { m in
            m == .weight || compositions.values.contains { c in
                switch m {
                case .weight: return true
                case .fat:    return c.fatPct != nil
                case .water:  return c.waterPct != nil
                case .muscle: return c.musclePct != nil
                case .bone:   return c.bonePct != nil
                }
            }
        }
    }

    /// Change over the range, oldest to newest weigh-in.
    private var changeLine: String? {
        let p = points
        guard let newest = p.first, let oldest = p.last, p.count > 1 else { return nil }
        let delta = newest.value - oldest.value
        return String(format: "%@%.1f %@ over %@", delta > 0 ? "+" : "", delta, metricUnit, range.rawValue)
    }

    /// Y axis padded around the data so small changes stay visible instead of
    /// being flattened against a zero baseline.
    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.2, 1)
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Range", selection: $range) {
                        ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if isLoading {
                    Section {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                } else if weighIns.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "No weigh-ins",
                            systemImage: "chart.xyaxis.line",
                            description: Text("Nothing in Apple Health for the last \(range.rawValue). If you have weighed in, allow LibreBase to read Weight in Settings ▸ Privacy ▸ Health ▸ LibreBase.")
                        )
                    }
                } else {
                    Section {
                        if availableMetrics.count > 1 {
                            Picker("Chart", selection: $metric) {
                                ForEach(availableMetrics) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                        if points.isEmpty {
                            Text("No \(metric.rawValue.lowercased()) readings in the last \(range.rawValue).")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 200)
                        } else {
                            chart
                                .frame(height: 200)
                                .padding(.vertical, 8)
                        }
                    } footer: {
                        if let changeLine { Text(changeLine) }
                    }

                    Section {
                        ForEach(weighIns) { w in
                            NavigationLink {
                                WeighInDetailView(weighIn: w, composition: compositions[w.id],
                                                  useMetric: useMetric, bmi: bmi(w.weightKg))
                            } label: {
                                row(w)
                            }
                                .swipeActions {
                                    if w.isOwn {
                                        Button("Delete", systemImage: "trash", role: .destructive) {
                                            pendingDelete = w
                                        }
                                    }
                                }
                        }
                    } header: {
                        Text("Weigh-ins")
                    } footer: {
                        if weighIns.contains(where: \.isOwn) {
                            Text("Not your weight? Swipe left on a weigh-in LibreBase saved to delete it from Apple Health.")
                        }
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: range) { await load() }
            .confirmationDialog("Delete this weigh-in?",
                                isPresented: Binding(get: { pendingDelete != nil },
                                                     set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible,
                                presenting: pendingDelete) { w in
                Button("Delete", role: .destructive) { Task { await delete(w) } }
            } message: { w in
                Text("\(String(format: "%.1f %@", display(w.weightKg), unit)) and its body composition will be removed from Apple Health.")
            }
            .alert("Couldn't delete", isPresented: Binding(get: { deleteError != nil },
                                                           set: { if !$0 { deleteError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
        }
    }

    private var chart: some View {
        let p = points
        return Chart(p) { point in
            LineMark(
                x: .value("Date", point.date),
                y: .value(metric.rawValue, point.value)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(Brand.gradient)

            PointMark(
                x: .value("Date", point.date),
                y: .value(metric.rawValue, point.value)
            )
            .symbolSize(p.count > 40 ? 12 : 30)
            .foregroundStyle(Brand.teal)
        }
        .chartYScale(domain: yDomain)
        .chartYAxisLabel(metricUnit)
    }

    private func row(_ w: WeighIn) -> some View {
        let weight = String(format: "%.1f %@", display(w.weightKg), unit)
        let bmiText = bmi(w.weightKg).map { String(format: "BMI %.1f", $0) }
        return HStack {
            Text(w.date, format: Date.FormatStyle(date: .abbreviated, time: .shortened))
                .foregroundStyle(.secondary)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(weight)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                if let bmiText {
                    Text(bmiText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func delete(_ w: WeighIn) async {
        do {
            try await health.deleteWeighIn(w)
            CompositionStore.shared.remove(at: w.date)
            compositions[w.id] = nil
            weighIns.removeAll { $0.id == w.id }
            if !availableMetrics.contains(metric) { metric = .weight }
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func load() async {
        isLoading = true
        let start = Calendar.current.date(byAdding: .day, value: -range.days, to: Date()) ?? Date()
        let result = ScreenshotMode.isActive
            ? ScreenshotMode.demoWeighIns().filter { $0.date >= start }
            : await health.weighIns(since: start)
        // The HealthKit query ignores cancellation: when the range changed while
        // it ran, the newer load owns the state, so drop this stale result.
        guard !Task.isCancelled else { return }
        weighIns = result
        let store = CompositionStore.shared
        compositions = Dictionary(uniqueKeysWithValues: result.compactMap { w in
            (w.isOwn || ScreenshotMode.isActive) ? store.composition(at: w.date).map { (w.id, $0) } : nil
        })
        if !availableMetrics.contains(metric) { metric = .weight }
        isLoading = false
    }
}
