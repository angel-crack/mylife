//
//  HealthView.swift
//  MyLife
//

import Charts
import SwiftUI

struct HealthView: View {
    @Environment(HealthStore.self) private var health
    @Environment(\.scenePhase) private var scenePhase
    @State private var mobilityInfo: MobilityReading?

    var body: some View {
        NavigationStack {
            Group {
                switch health.state {
                case .unavailable:
                    EmptyStateView(symbolName: "heart.slash", title: tr("Health isn't available"), message: tr("Apple Health isn't available on this device."))
                case .notConnected:
                    EmptyStateView(
                        symbolName: "heart.text.square.fill",
                        title: tr("Connect Apple Health"),
                        message: tr("See how you sleep, how much you move and burn, and how your walking changes over time. Dawn only reads; it never writes to Health."),
                        actionTitle: tr("Connect"),
                        action: { Task { await health.connect() } }
                    )
                default:
                    content
                }
            }
            .navigationTitle("Health")
            .background(AppColors.groupedBackground)
        }
        .task { await health.loadIfConnected() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await health.loadIfConnected() } }
        }
        .sheet(item: $mobilityInfo) { reading in
            NavigationStack { MobilityDetailView(reading: reading) }
                .presentationDetents([.medium, .large])
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                if case .failed(let message) = health.state {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppColors.negative)
                        .font(AppTypography.subheadline)
                }
                sleepCard
                energyCard
                activityCard
                mobilitySection
                Text("Data from Apple Health. If something is missing, check Settings → Health → Data Access & Devices → Dawn.")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
            .padding()
        }
        .refreshable { await health.load() }
        .overlay {
            if health.state == .loading && health.lastUpdated == nil { ProgressView() }
        }
    }

    // MARK: Sleep

    private var sleepCard: some View {
        NavigationLink { SleepDetailView() } label: {
            AppCard {
                HStack {
                    Label("Sleep", systemImage: "bed.double.fill").font(AppTypography.headline).foregroundStyle(.indigo)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if let night = health.lastNight {
                    SleepNightSummary(night: night)
                    SleepHypnogram(night: night, height: 130).padding(.vertical, AppSpacing.xs)
                    SleepStageBars(night: night)
                } else {
                    Text(health.nights.isEmpty ? "No sleep data yet. Wear your Apple Watch to bed or set up Sleep in the Health app." : "No sleep recorded last night.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
                if let avg = health.weekAverageAsleep, let score = health.weekAverageScore {
                    Text("7-night average: \(avg.sleepText) · score \(score)")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Energy

    private var energyCard: some View {
        let week = health.activity(lastDays: 7)
        let today = health.today
        return AppCard {
            Label("Calories", systemImage: "flame.fill").font(AppTypography.headline).foregroundStyle(.orange)
            HStack {
                bigStat(tr("Active"), HealthMetric.activeEnergy.format(today?.activeKcal ?? 0), tint: .orange)
                bigStat(tr("Resting"), HealthMetric.restingEnergy.format(today?.restingKcal ?? 0), tint: .yellow)
                bigStat(tr("Total today"), HealthMetric.activeEnergy.format(today?.totalKcal ?? 0), tint: AppColors.primaryText)
            }
            if !week.isEmpty {
                Chart(week) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("kcal", day.activeKcal))
                        .foregroundStyle(by: .value("Type", tr("Active")))
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("kcal", day.restingKcal))
                        .foregroundStyle(by: .value("Type", tr("Resting")))
                }
                .chartForegroundStyleScale([tr("Active"): Color.orange, tr("Resting"): Color.yellow.opacity(0.6)])
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 150)
                let avgActive = week.map(\.activeKcal).reduce(0, +) / Double(week.count)
                Text("Active average, last 7 days: \(HealthMetric.activeEnergy.format(avgActive))")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
    }

    // MARK: Activity

    private var activityCard: some View {
        let week = health.activity(lastDays: 7)
        let today = health.today
        return AppCard {
            Label("Activity", systemImage: "figure.walk").font(AppTypography.headline).foregroundStyle(.green)
            HStack {
                bigStat(tr("Steps"), HealthMetric.steps.format(today?.steps ?? 0), tint: .green)
                bigStat(tr("Distance"), HealthMetric.distance.format(today?.distanceKm ?? 0), tint: .teal)
            }
            HStack {
                bigStat(tr("Exercise"), HealthMetric.exercise.format(today?.exerciseMin ?? 0), tint: .mint)
                bigStat(tr("Flights"), HealthMetric.flights.format(today?.flights ?? 0), tint: .blue)
            }
            if !week.isEmpty {
                Chart(week) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Steps", day.steps))
                        .foregroundStyle(Calendar.current.isDateInToday(day.date) ? Color.green : Color.green.opacity(0.5))
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 120)
            }
        }
    }

    // MARK: Mobility

    private var mobilitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            SectionHeader(title: tr("Mobility"))
            if health.mobility.isEmpty && health.restingHeartRate == nil {
                AppCard {
                    Text("No mobility data yet. Carry your iPhone in a pocket while walking; Health calculates these over a few days.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: AppSpacing.sm), GridItem(.flexible())], spacing: AppSpacing.sm) {
                    ForEach(health.mobility + [health.restingHeartRate].compactMap { $0 }) { reading in
                        Button { mobilityInfo = reading } label: { MobilityTile(reading: reading) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func bigStat(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AppTypography.headline.monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MobilityTile: View {
    let reading: MobilityReading

    var body: some View {
        AppCard {
            Image(systemName: reading.metric.symbol).foregroundStyle(.teal)
            Text(reading.metric.title)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text((reading.latest ?? reading.average30).map(reading.metric.format) ?? "—")
                .font(AppTypography.headline.monospacedDigit())
                .foregroundStyle(AppColors.primaryText)
            if let change = reading.change {
                let good = (change >= 0) == reading.metric.higherIsBetter
                Label(change.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())) + tr(" vs prev. 30d"),
                      systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption2)
                    .foregroundStyle(abs(change) < 0.02 ? AppColors.secondaryText : (good ? AppColors.positive : AppColors.warning))
            } else if let date = reading.latestDate {
                Text(date.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(AppColors.secondaryText)
            }
        }
    }
}

private struct MobilityDetailView: View {
    let reading: MobilityReading
    @Environment(\.dismiss) private var dismiss

    private var points: [(date: Date, value: Double)] {
        reading.daily.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        List {
            Section {
                Text(reading.metric.explanation)
                if let latest = reading.latest, let date = reading.latestDate {
                    LabeledContent("Latest", value: "\(reading.metric.format(latest)) · \(date.formatted(date: .abbreviated, time: .omitted))")
                }
                if let avg = reading.average30 { LabeledContent("30-day average", value: reading.metric.format(avg)) }
                if let prev = reading.previous30 { LabeledContent("Previous 30 days", value: reading.metric.format(prev)) }
            }
            if points.count > 1 {
                Section("Last 30 days") {
                    Chart(points, id: \.date) { p in
                        LineMark(x: .value("Day", p.date, unit: .day), y: .value(reading.metric.title, p.value))
                            .interpolationMethod(.catmullRom)
                        PointMark(x: .value("Day", p.date, unit: .day), y: .value(reading.metric.title, p.value))
                            .symbolSize(18)
                    }
                    .foregroundStyle(.teal)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 180)
                }
            }
        }
        .navigationTitle(reading.metric.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
