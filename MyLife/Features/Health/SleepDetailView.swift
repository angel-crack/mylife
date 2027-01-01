//
//  SleepDetailView.swift
//  MyLife
//

import SwiftUI

/// One night in full (the arrows go through the rest), its score, and the history.
struct SleepDetailView: View {
    @Environment(HealthStore.self) private var health
    @State private var selected: SleepNight.ID?
    @State private var stretch: SleepSegment?

    private var index: Int { health.nights.firstIndex { $0.id == selected } ?? 0 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    if health.nights.isEmpty {
                        EmptyStateView(symbolName: "bed.double", title: tr("No sleep data"),
                                       message: tr("Wear your Apple Watch to bed or set up Sleep in the Health app; nights appear here the next morning."))
                    } else {
                        let night = health.nights[index]
                        SleepNightCard(night: night, stretch: $stretch,
                                       older: index + 1 < health.nights.count ? { show(health.nights[index + 1]) } : nil,
                                       newer: index > 0 ? { show(health.nights[index - 1]) } : nil)
                            .id("night")
                        SleepScoreCard(night: night)
                        SleepHistoryCard(nights: health.nights, average: health.weekAverageAsleep, averageScore: health.weekAverageScore,
                                         spread: health.weekBedtimeSpread, selected: night.id) { night in
                            show(night)
                            withAnimation { proxy.scrollTo("night", anchor: .top) }
                        }
                    }
                }
                .padding()
            }
        }
        .background(AppColors.groupedBackground)
        .navigationTitle("Sleep")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func show(_ night: SleepNight) {
        stretch = nil
        selected = night.id
    }
}

struct SleepNightCard: View {
    let night: SleepNight
    @Binding var stretch: SleepSegment?
    let older: (() -> Void)?
    let newer: (() -> Void)?

    var body: some View {
        AppCard {
            HStack {
                Text(night.date.formatted(.dateTime.weekday(.wide).day().month())).font(AppTypography.headline)
                Spacer()
                arrow("chevron.left", tr("Previous night"), older)
                arrow("chevron.right", tr("Next night"), newer)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Time asleep").font(AppTypography.subheadline).foregroundStyle(AppColors.secondaryText)
                duration
                // Same line for both, so the graph doesn't move when you tap it.
                Text(stretch.map { "\($0.stage.label), \(time($0.start)) to \(time($0.end)): \($0.duration.sleepText)" } ?? "Total: \(night.total.sleepText)")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundStyle(SleepStage.rem.textColor)
            }
            SleepHypnogram(night: night, height: 190, selection: $stretch)
                .padding(.vertical, AppSpacing.sm)
            SleepStageBars(night: night)
        }
    }

    private var duration: some View {
        let minutes = Int((night.asleep / 60).rounded())
        let big = Font.system(size: 52, weight: .regular).monospacedDigit(), small = Font.title3
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(minutes / 60)").font(big)
            Text("h").font(small).foregroundStyle(AppColors.secondaryText)
            Text("\(minutes % 60)").font(big).padding(.leading, 5)
            Text("min").font(small).foregroundStyle(AppColors.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private func arrow(_ symbol: String, _ label: String, _ action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 40, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(action == nil ? 0.25 : 1)
        .disabled(action == nil)
        .accessibilityLabel(label)
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
