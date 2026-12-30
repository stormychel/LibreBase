//
//  ContentView.swift
//  LibreBase
//
//  Created by Michel Storms on 02/06/2026.
//

import HealthKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var scale: ScaleClient
    @EnvironmentObject var health: Health
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("autoSaveToHealth") private var autoSaveToHealth = true
    @AppStorage("heightCm") private var heightCm = 0.0
    @AppStorage(WeightUnitSetting.storageKey) private var weightUnitSetting = WeightUnitSetting.automatic
    @AppStorage(ScaleUserBinding.boundIDKey) private var scaleUserID = ""
    @AppStorage(ScaleUserBinding.saveAnyUserKey) private var saveAnyScaleUser = false
    @ObservedObject private var recorder = WeighInRecorder.shared
    @State private var showHeightSheet = false
    /// Unattributed weigh-ins being saved (#61).
    @State private var claiming: Set<String> = []
    @State private var showSettings = false
    @State private var showReportScale = false
    @State private var showHistory = false
    @State private var showHealthDeniedAlert = false
    @State private var pickerCmValue = 170   // wheel selection, metric (cm)
    @State private var pickerFeet = 5         // wheel selection, imperial
    @State private var pickerInches = 7

    @ScaledMetric(relativeTo: .largeTitle) private var weightFontSize: CGFloat = 72
    @ScaledMetric(relativeTo: .title) private var unitFontSize: CGFloat = 28

    /// Show height in feet/inches in imperial regions, centimeters otherwise.
    /// Screenshot mode can pin this so the kg/lb scenes render deterministically.
    /// Height (cm vs ft/in) follows the region.
    private var useMetric: Bool {
        ScreenshotMode.forcedUseMetric ?? (Locale.current.measurementSystem == .metric)
    }

    /// Weight follows its own setting (#57): Canadians and Brits weigh in pounds
    /// on a metric locale.
    private var weightInKg: Bool {
        ScreenshotMode.forcedUseMetric ?? weightUnitSetting.showsKilograms(regionIsMetric: useMetric)
    }

    // Weight is always stored in kilograms; display it in the user's preferred
    // unit (pounds in imperial regions). Saving to Health is unaffected.
    private var weightValue: String {
        guard let r = scale.lastReading else { return "—" }
        if weightInKg { return String(format: "%.1f", r.weightKg) }
        return String(format: "%.1f", r.weightKg / 0.45359237)
    }

    private var weightUnit: String { weightInKg ? "kg" : "lb" }

    private func formatted(kg: Double) -> String {
        String(format: "%.1f", weightInKg ? kg : kg / 0.45359237)
    }

    // BMI is computed in-app from a locally stored height. We deliberately ignore
    // the scale's own BMI: it depends on a height set via the (discontinued)
    // Qardio app and is often stale, for another user, or absent entirely.
    private var bmi: Double? {
        guard let r = scale.lastReading, heightCm > 0 else { return nil }
        let m = heightCm / 100
        return r.weightKg / (m * m)
    }

    /// Plain-language BMI band plus the color used for its badge.
    private func bmiCategory(_ value: Double) -> (label: String, color: Color) {
        switch value {
        case ..<18.5: return (String(localized: "Underweight"), .blue)
        case ..<25:   return (String(localized: "Normal"), .green)
        case ..<30:   return (String(localized: "Overweight"), .orange)
        default:      return (String(localized: "Obese"), .red)
        }
    }

    /// The scale's own body composition for the reading on screen, when it sent any.
    private var compositionLine: String? {
        guard let c = scale.lastReading?.composition else { return nil }
        let parts = [("Fat", c.fatPct), ("Water", c.waterPct), ("Muscle", c.musclePct), ("Bone", c.bonePct)]
            .compactMap { label, value in value.map { "\(label) \(Int($0.rounded()))%" } }
            + [c.heartRateBpm.map { "Pulse \(Int($0.rounded())) bpm" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What a User Data scale (QardioBase X) is told about its user after
    /// consent (#60). Written at once if the scale has already consented.
    private func updateScaleUserProfile() {
        let (birth, sex) = health.characteristics()
        scale.userProfile = StandardScaleProfile.UserProfile(heightCm: heightCm > 0 ? heightCm : nil,
                                                             dateOfBirth: birth, sex: sex)
    }

    private var scaleUserLabel: String {
        if saveAnyScaleUser { return "Everyone" }
        return recorder.knownScaleUsers[scaleUserID] ?? "Not set"
    }

    /// Current height rendered in the user's preferred unit, or a prompt if unset.
    private var heightLabel: String {
        guard heightCm > 0 else { return String(localized: "Set height") }
        if useMetric { return "\(Int(heightCm.rounded())) cm" }
        let totalIn = Int((heightCm / 2.54).rounded())
        return "\(totalIn / 12)′ \(totalIn % 12)″"
    }

    /// Seed the wheel(s) from the stored height before presenting, clamped to the
    /// picker's range. Defaults to a sensible value when no height is set yet.
    private func seedHeightPicker() {
        if useMetric {
            let cm = heightCm > 0 ? Int(heightCm.rounded()) : 170
            pickerCmValue = min(max(cm, 120), 220)
        } else {
            let totalIn = heightCm > 0 ? Int((heightCm / 2.54).rounded()) : 67
            let clamped = min(max(totalIn, 36), 95)   // 3′0″…7′11″
            pickerFeet = clamped / 12
            pickerInches = clamped % 12
        }
    }

    var body: some View {
        ZStack {
            // A whisper of the brand gradient behind the content keeps the screen
            // on-identity without fighting the cards for attention.
            Brand.softBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    header
                    statusPills
                    heroCard

                    ForEach(scale.unclaimedReadings, id: \.unclaimedID) { reading in
                        unclaimedCard(reading)
                    }

                    // When a previous reading is on screen but the scale has since
                    // dropped (it powers down after each weigh-in), offer a manual
                    // reconnect. The no-reading disconnected case is handled inside
                    // the hero, so this only covers "result shown, link dropped".
                    if !scale.isConnected && !scale.isPaused && scale.lastReading != nil {
                        Button {
                            scale.startConnect()
                        } label: {
                            Label("Reconnect", systemImage: "arrow.clockwise")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                        }
                    }

                    // Auto-save is off: offer to save this one weigh-in by hand
                    // instead of silently discarding it.
                    if let reading = recorder.unsavedReading, scale.lastReading != nil {
                        Button {
                            recorder.unsavedReading = nil
                            recorder.save(reading)
                        } label: {
                            Label("Save to Apple Health", systemImage: "heart.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                        }
                    }

                    settingsCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .sheet(isPresented: $showHeightSheet) { heightPicker }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showHistory) {
            HistoryView(useMetric: useMetric).environmentObject(health)
        }
        .onChange(of: scenePhase) { _, phase in
            // iOS suspends BLE scans in the background; re-arm one on return so the
            // scale reconnects on its own without the user tapping Reconnect.
            if phase == .active {
                scale.appDidBecomeActive()
                // Date of birth or sex may have changed in Health meanwhile.
                updateScaleUserProfile()
            }
            // Leave a connection request pending so the next step-on wakes the
            // app and records the weigh-in without it being opened. See #19.
            if phase == .background { scale.appDidEnterBackground() }
        }
        .onChange(of: heightCm) { _, _ in updateScaleUserProfile() }
        .onChange(of: autoSaveToHealth) { _, isOn in
            // Flipping the in-app toggle on does nothing unless iOS will accept the
            // writes. HealthKit's permission sheet appears only once, ever, so if it
            // was dismissed earlier the toggle would silently fail. Close the gap by
            // presenting the sheet (never asked) or steering to Settings (denied).
            // See issue #37.
            guard isOn, !ScreenshotMode.isActive else { return }
            switch health.bodyMassWriteStatus {
            case .notDetermined:
                Task { try? await health.requestAuth() }
            case .sharingDenied:
                showHealthDeniedAlert = true
            default:
                break
            }
        }
        .alert("Allow Health Access", isPresented: $showHealthDeniedAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("LibreBase can't save weights until you turn on Weight in Settings ▸ Privacy ▸ Health ▸ LibreBase.")
        }
        .task {
            // Screenshot mode: show a demo weigh-in and skip the real Bluetooth /
            // Health machinery (no prompts, no scanning) so captures are clean.
            if ScreenshotMode.isActive {
                if ScreenshotMode.showsReading { scale.loadDemoReading() }
                if ScreenshotMode.showsHistory { showHistory = true }
                return
            }

            // Safety net: onboarding normally creates the Bluetooth central in its
            // permission step, but users upgrading past onboarding never saw it —
            // start it here too. Idempotent.
            scale.start()

            do {
                try await health.requestAuth()
            } catch {
                scale.status = String(localized: "Health permission denied")
            }

            // Seed height from Apple Health when the user hasn't set one
            // locally, so BMI works without manual entry. A manual value
            // always wins — we never overwrite it.
            if heightCm == 0, let h = await health.latestHeightCm() {
                heightCm = h
            }
            updateScaleUserProfile()
        }
    }

    // MARK: - Header

    private func titleRow(showsVersion: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("LibreBase")
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if showsVersion, let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                Text("v\(version)")
                    .font(.caption.weight(.light))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("BrandIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            // At large text sizes the title wrapped one syllable per line (#94):
            // drop the version first, then scale the title down rather than wrap.
            ViewThatFits(in: .horizontal) {
                titleRow(showsVersion: true)
                titleRow(showsVersion: false)
            }
            .layoutPriority(1)

            Spacer()

            batteryIndicator

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Settings")
            .accessibilityShowsLargeContentViewer {
                Label("Settings", systemImage: "gearshape.fill")
            }
        }
        // A one-line toolbar: past this size there's no room for the title
        // (#94). Like a system bar, its items show in the Large Content Viewer
        // (long press) instead.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// Compact battery readout (glyph + percentage, no label) shown left of the
    /// Settings gear in the header.
    private var batteryIndicator: some View {
        HStack(spacing: 4) {
            Image(systemName: batterySymbol)
                .foregroundStyle(batteryTint)
            Text(batteryPercent)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel(batteryAccessibilityLabel)
    }

    // MARK: - Unattributed weigh-ins (#61)

    /// A weigh-in the scale replayed without a user: offer it to this phone's
    /// owner instead of dropping it.
    private func unclaimedCard(_ reading: ScaleReading) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Unassigned weigh-in", systemImage: "questionmark.circle")
                .font(.subheadline.weight(.semibold))
            Text("The scale recorded \(formatted(kg: reading.weightKg)) \(weightUnit) on \(reading.timestamp.formatted(date: .abbreviated, time: .shortened)) without knowing who stood on it. Was it you?")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Save to Health") { claim(reading) }
                    .disabled(claiming.contains(reading.unclaimedID))
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.teal)
                Button("Not me") { scale.resolveUnclaimed(reading) }
                    .buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func claim(_ reading: ScaleReading) {
        // A second tap while saving would write a duplicate sample.
        guard claiming.insert(reading.unclaimedID).inserted else { return }
        Task { @MainActor in
            defer { claiming.remove(reading.unclaimedID) }
            do {
                try await health.saveWeight(kg: reading.weightKg, date: reading.timestamp)
                // Only now: a failed save keeps the card so it can be retried.
                scale.resolveUnclaimed(reading)
                scale.status = String(localized: "Saved to Apple Health")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                scale.status = String(localized: "Couldn't save to Health — check Settings ▸ Privacy ▸ Health")
            }
        }
    }

    // MARK: - Status pills

    private var statusPills: some View {
        // Full-width status chip — the status carries full sentences ("Step on the
        // scale to weigh again"), so it wraps to two lines rather than truncating.
        // Battery now lives in the header, so this takes the whole row.
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: scale.isConnected ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                .foregroundStyle(scale.isConnected ? Brand.teal : .orange)
            Text(scale.status)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The connected scale's level, or the last one it reported (#100).
    private var shownBatteryPct: Int? { scale.batteryLevelPct ?? scale.lastBatteryLevelPct }

    private var batteryAccessibilityLabel: String {
        if let pct = scale.batteryLevelPct { return String(localized: "Battery \(pct) percent") }
        if let pct = scale.lastBatteryLevelPct { return String(localized: "Battery \(pct) percent when last connected") }
        return String(localized: "Battery level unknown")
    }

    private var batterySymbol: String {
        guard let pct = shownBatteryPct else { return "battery.0percent" }
        switch pct {
        case ..<15:  return "battery.25percent"
        case ..<55:  return "battery.50percent"
        case ..<85:  return "battery.75percent"
        default:     return "battery.100percent"
        }
    }

    private var batteryPercent: String {
        guard let pct = shownBatteryPct else { return "—" }
        return "\(pct)%"
    }

    private var batteryTint: Color {
        guard let pct = shownBatteryPct else { return .secondary }
        if pct <= 20 { return .orange }
        // Grey while disconnected: the level is from the last connection.
        return scale.batteryLevelPct == nil ? .secondary : Brand.teal
    }

    // MARK: - Hero card

    private var heroCard: some View {
        VStack(spacing: 14) {
            if scale.lastReading != nil {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(weightValue)
                        .font(.system(size: weightFontSize, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                        // One line at any text size, never "72." over "6" (#94).
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Text(weightUnit)
                        .font(.system(size: unitFontSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(weightValue) \(weightUnit)")
                .foregroundStyle(.white)

                if let bmi {
                    let cat = bmiCategory(bmi)
                    HStack(spacing: 8) {
                        Circle()
                            .fill(cat.color)
                            .frame(width: 9, height: 9)
                        Text("\(cat.label) · BMI \(String(format: "%.1f", bmi))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.18), in: Capsule())
                } else {
                    Button {
                        seedHeightPicker()
                        showHeightSheet = true
                    } label: {
                        Label("Add height for BMI", systemImage: "ruler")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }

                if let compositionLine {
                    Text(compositionLine)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                }

                if let r = scale.lastReading {
                    Text(r.timestamp, format: Date.FormatStyle(date: .abbreviated, time: .shortened))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                }
            } else if scale.isPaused {
                // Paused (#96): another app has the scale; say so plainly.
                Image(systemName: "pause.circle")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.white)
                Text("Paused")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text("LibreBase isn't connecting to your scale, so another app can use it.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                Button {
                    scale.setPaused(false)
                } label: {
                    Label("Resume", systemImage: "play.fill")
                        .font(.headline)
                        .foregroundStyle(Brand.teal)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 13)
                        .background(.white, in: Capsule())
                        .shadow(color: Brand.deep.opacity(0.25), radius: 8, y: 4)
                }
                .padding(.top, 8)
            } else if scale.isConnected {
                // Connected and idle: the scale is reachable, so inviting a
                // step-on is honest.
                Image(systemName: "figure.stand")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.white)
                Text("Step on the scale")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text("Your weight will appear here automatically.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            } else {
                // Not connected: don't pretend the scale is ready. The app keeps
                // scanning on its own (see ScaleClient), so stepping on the scale
                // usually reconnects without a tap — but make Reconnect the clear,
                // prominent action in case it doesn't.
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.3)
                    .padding(.bottom, 4)
                Text("Connecting to your scale")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text(scale.status)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                Button {
                    scale.startConnect()
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                        .font(.headline)
                        .foregroundStyle(Brand.teal)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 13)
                        .background(.white, in: Capsule())
                        .shadow(color: Brand.deep.opacity(0.25), radius: 8, y: 4)
                }
                .padding(.top, 8)
                
                Button {
                    showReportScale = true
                } label: {
                    Text("Having trouble connecting?")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .underline()
                }
                .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 20)
        .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Brand.deep.opacity(0.3), radius: 18, y: 10)
        .animation(.easeInOut(duration: 0.3), value: scale.isConnected)
    }

    // MARK: - Settings card (on the main screen)

    private var settingsCard: some View {
        VStack(spacing: 0) {
            // Off frees the scale for another app, such as Home Assistant (#96).
            Toggle("Connect to scale", isOn: Binding(
                get: { !scale.isPaused },
                set: { scale.setPaused(!$0) }
            ))
                .padding(.vertical, 14)
                .padding(.horizontal, 16)

            // Leaves the scale to another app while LibreBase is closed (#98).
            if !scale.isPaused {
                Divider().padding(.leading, 16)

                Toggle("Only while LibreBase is open", isOn: Binding(
                    get: { scale.connectsOnlyWhileOpen },
                    set: { scale.setConnectsOnlyWhileOpen($0) }
                ))
                    .padding(.vertical, 14)
                    .padding(.horizontal, 16)
            }

            Divider().padding(.leading, 16)

            Toggle("Auto-save to Apple Health", isOn: $autoSaveToHealth)
                .padding(.vertical, 14)
                .padding(.horizontal, 16)

            Divider().padding(.leading, 16)

            Picker("Weight unit", selection: $weightUnitSetting) {
                ForEach(WeightUnitSetting.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .tint(.secondary)
            .padding(.vertical, 8)
            .padding(.horizontal, 16)

            Divider().padding(.leading, 16)

            // Height — used to compute BMI in-app (the scale's BMI can't be
            // trusted without the Qardio app). Tapping opens a unit-aware
            // wheel picker; the choice is written back to Apple Health.
            Button {
                seedHeightPicker()
                showHeightSheet = true
            } label: {
                HStack {
                    Text("Height")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(heightLabel)
                        .foregroundStyle(heightCm > 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Brand.teal))
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 16)
            }

            Divider().padding(.leading, 16)

            // Weigh-in history and trend, read back from Apple Health (#16).
            Button {
                showHistory = true
            } label: {
                HStack {
                    Text("History")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chart.xyaxis.line")
                        .foregroundStyle(Brand.teal)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 16)
            }

            // Only scales that tag weigh-ins with a user (QardioBase 2) get this
            // row — it appears after the first such weigh-in.
            if !recorder.knownScaleUsers.isEmpty {
                Divider().padding(.leading, 16)

                Menu {
                    ForEach(recorder.knownScaleUsers.sorted { $0.value < $1.value }, id: \.key) { id, name in
                        Button {
                            scaleUserID = id
                            saveAnyScaleUser = false
                        } label: {
                            if !saveAnyScaleUser && scaleUserID == id {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                    Divider()
                    Button {
                        saveAnyScaleUser = true
                    } label: {
                        if saveAnyScaleUser {
                            Label("Everyone", systemImage: "checkmark")
                        } else {
                            Text("Everyone")
                        }
                    }
                } label: {
                    HStack {
                        Text("Save weigh-ins for")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(scaleUserLabel)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 16)
                }
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Settings sheet (developer / about)

    private var settingsSheet: some View {
        NavigationStack {
            List {
                Section {
                    Link(destination: Constants.supportMailURL) {
                        Label("Support", systemImage: "envelope")
                    }
                    Button {
                        showReportScale = true
                    } label: {
                        Label("Report your scale", systemImage: "exclamationmark.bubble")
                    }
                    Link(destination: Constants.privacyURL) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Link(destination: Constants.githubURL) {
                        Label("Source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Link(destination: Constants.licenseURL) {
                        Label("Source code (MIT)", systemImage: "doc.text")
                    }
                    Link(destination: Constants.otherAppsURL) {
                        Label("My Other Apps", systemImage: "square.grid.2x2")
                    }
                } header: {
                    Text("Support & Legal")
                } footer: {
                    VStack(spacing: 10) {
                        Text("LibreBase works with the original QardioBase (1st gen) and the QardioBase 2. Have a QardioBase X? Tap “Report your scale” — we'd love to help support it.")
                        Text("\(Constants.versionLabel) · open source, MIT licensed.")
                    }
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showSettings = false }
                }
            }
            .sheet(isPresented: $showReportScale) {
                ReportScaleView().environmentObject(scale)
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - Height picker

    private var heightPicker: some View {
        NavigationStack {
            Group {
                if useMetric {
                    Picker("Height", selection: $pickerCmValue) {
                        ForEach(120...220, id: \.self) { Text("\($0) cm").tag($0) }
                    }
                    .pickerStyle(.wheel)
                } else {
                    HStack(spacing: 0) {
                        Picker("Feet", selection: $pickerFeet) {
                            ForEach(3...7, id: \.self) { Text("\($0) ft").tag($0) }
                        }
                        .pickerStyle(.wheel)
                        .frame(maxWidth: .infinity)
                        Picker("Inches", selection: $pickerInches) {
                            ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                        }
                        .pickerStyle(.wheel)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Height")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let cm = useMetric
                            ? Double(pickerCmValue)
                            : Double(pickerFeet * 12 + pickerInches) * 2.54
                        heightCm = cm
                        showHeightSheet = false
                        // Keep Apple Health in sync with the edit.
                        Task { try? await health.saveHeight(cm: cm) }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Display unit for weight (#57). Storage and Apple Health stay in kg.
enum WeightUnitSetting: String, CaseIterable {
    case automatic, kilograms, pounds

    static let storageKey = "weightUnit"

    var label: String {
        switch self {
        case .automatic: "Automatic"
        case .kilograms: "kg"
        case .pounds: "lb"
        }
    }

    func showsKilograms(regionIsMetric: Bool) -> Bool {
        switch self {
        case .automatic: regionIsMetric
        case .kilograms: true
        case .pounds: false
        }
    }
}

extension ScaleReading {
    /// Weight + scale timestamp: one per unattributed weigh-in (#61).
    var unclaimedID: String { ScaleClient.unclaimedKey(self) }
}
