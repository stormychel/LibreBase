//
//  WeighInDetailView.swift
//  LibreBase
//
//  Created by Michel Storms on 13/12/2026.
//

import SwiftUI

/// One weigh-in from History with everything the scale reported for it (#86).
struct WeighInDetailView: View {
    let weighIn: WeighIn
    let composition: StoredComposition?
    let useMetric: Bool
    let bmi: Double?

    private var unit: String { useMetric ? "kg" : "lb" }

    private func mass(_ kg: Double) -> String {
        String(format: "%.1f %@", useMetric ? kg : kg / 0.45359237, unit)
    }

    private func percent(_ value: Double) -> String { String(format: "%.0f%%", value) }

    var body: some View {
        List {
            Section {
                LabeledContent("Weight", value: mass(weighIn.weightKg))
                if let bmi { LabeledContent("BMI", value: String(format: "%.1f", bmi)) }
            }

            if let c = composition {
                Section {
                    if let v = c.fatPct { LabeledContent("Body fat", value: percent(v)) }
                    if let v = c.leanMassKg { LabeledContent("Lean body mass", value: mass(v)) }
                    if let v = c.waterPct { LabeledContent("Water", value: percent(v)) }
                    if let v = c.musclePct { LabeledContent("Skeletal muscle", value: percent(v)) }
                    if let v = c.bonePct { LabeledContent("Bone", value: percent(v)) }
                    if let v = c.heartRateBpm { LabeledContent("Pulse", value: String(format: "%.0f bpm", v)) }
                } header: {
                    Text("Body composition")
                } footer: {
                    Text("Body fat and lean body mass are also saved to Apple Health. Water, muscle and bone are kept on this iPhone, as Apple Health has no place for them.")
                }
            } else {
                Section {
                    Text(weighIn.isOwn
                         ? "No body composition for this weigh-in. The scale measures it only when you step on barefoot, and LibreBase keeps it from build 19 on."
                         : "This weigh-in was saved by another app, so LibreBase has no body composition for it.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(Text(weighIn.date, format: Date.FormatStyle(date: .abbreviated, time: .shortened)))
        .navigationBarTitleDisplayMode(.inline)
    }
}
