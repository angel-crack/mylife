//
//  SleepHypnogram.swift
//  MyLife
//
//  The night drawn as steps: awake on top, deep sleep at the bottom, with the
//  time of each stage below as bars.
//

import SwiftUI

struct SleepHypnogram: View {
    let night: SleepNight
    var height: CGFloat = 170
    /// Tapped stretch; nil binding where the whole card is a link.
    var selection: Binding<SleepSegment?>?

    private var levels: [SleepStage] { night.hasStages ? [.awake, .rem, .core, .deep] : [.awake, .asleep] }
    private let axisHeight: CGFloat = 26

    var body: some View {
        let blocks = night.graph
        VStack(spacing: 0) {
            GeometryReader { geo in
                Canvas { context, size in draw(blocks, in: &context, size: size) }
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in
                        let time = night.start.addingTimeInterval(span * tap.location.x / max(geo.size.width, 1))
                        let hit = blocks.first { $0.start <= time && time <= $0.end }
                        selection?.wrappedValue = hit == selection?.wrappedValue ? nil : hit
                    }, isEnabled: selection != nil)
            }
            .frame(height: height)
            axis.frame(height: axisHeight)
        }
        .accessibilityElement()
        .accessibilityLabel("Sleep stages from \(time(night.start)) to \(time(night.end))")
    }

    private var span: TimeInterval { max(night.end.timeIntervalSince(night.start), 1) }

    private func level(_ stage: SleepStage) -> Int {
        // A night recorded partly without stages: "asleep" goes with light sleep.
        levels.firstIndex(of: stage) ?? levels.firstIndex(of: .core) ?? 1
    }

    private func draw(_ blocks: [SleepSegment], in context: inout GraphicsContext, size: CGSize) {
        let row = size.height / (CGFloat(levels.count) + 0.6), thick = min(row * 0.72, 26)
        func x(_ date: Date) -> CGFloat { size.width * date.timeIntervalSince(night.start) / span }
        func y(_ stage: SleepStage) -> CGFloat { row * (CGFloat(level(stage)) + 0.8) }
        func dim(_ s: SleepSegment) -> Double { selection?.wrappedValue.map { $0 == s ? 1 : 0.3 } ?? 1 }

        let line = Color(.separator)
        for edge in [0.5, size.width - 0.5] {
            context.stroke(Path { $0.move(to: CGPoint(x: edge, y: 0)); $0.addLine(to: CGPoint(x: edge, y: size.height)) }, with: .color(line), lineWidth: 1)
        }
        for edge in [0.5, size.height - 0.5] {
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: edge)); $0.addLine(to: CGPoint(x: size.width, y: edge)) }, with: .color(line), lineWidth: 1)
        }
        for (a, b) in zip(blocks, blocks.dropFirst()) where b.start.timeIntervalSince(a.end) < 1 && y(a.stage) != y(b.stage) {
            // From edge to edge: under a dimmed block it would show through.
            let top = min(y(a.stage), y(b.stage)) + thick / 2 - 1, bottom = max(y(a.stage), y(b.stage)) - thick / 2 + 1
            let upper = y(a.stage) < y(b.stage) ? a : b, lower = y(a.stage) < y(b.stage) ? b : a
            context.fill(Path(CGRect(x: x(b.start) - 1, y: top, width: 2, height: bottom - top)),
                         with: .linearGradient(Gradient(colors: [upper.stage.color.opacity(dim(upper)), lower.stage.color.opacity(dim(lower))]),
                                               startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
        }
        for block in blocks {
            let left = x(block.start) - 1, width = max(x(block.end) - x(block.start) + 2, 3)
            let rect = CGRect(x: max(left, 0), y: y(block.stage) - thick / 2, width: min(width, size.width - max(left, 0)), height: thick)
            context.fill(Path(roundedRect: rect, cornerRadius: min(3, rect.width / 2)), with: .color(block.stage.color.opacity(dim(block))))
        }
    }

    /// When it began and ended, and the even hours in between.
    private var axis: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ForEach(hours, id: \.self) { hour in
                let x = w * hour.timeIntervalSince(night.start) / span
                if x > 88, x < w - 88 {
                    Text(hour.formatted(.dateTime.hour())).position(x: x, y: axisHeight / 2)
                }
            }
            HStack {
                tag(night.start)
                Spacer()
                tag(night.end)
            }
        }
        .font(AppTypography.caption.weight(.medium).monospacedDigit())
        .foregroundStyle(AppColors.secondaryText)
    }

    private func tag(_ date: Date) -> some View {
        Text(time(date))
            .foregroundStyle(AppColors.primaryText)
            .padding(.horizontal, 7)
            .frame(height: axisHeight)
            .background(Color(.tertiarySystemFill))
    }

    private var hours: [Date] {
        let cal = Calendar.current
        var out: [Date] = [], hour = cal.dateInterval(of: .hour, for: night.start)?.end ?? night.end
        while hour < night.end {
            if cal.component(.hour, from: hour).isMultiple(of: 2) { out.append(hour) }
            hour = hour.addingTimeInterval(3600)
        }
        return out
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// How long each stage lasted: the bar is as long as its time.
struct SleepStageBars: View {
    let night: SleepNight

    var body: some View {
        let stages: [SleepStage] = night.hasStages ? [.awake, .rem, .core, .deep] : [.awake, .asleep]
        let times = stages.map { ($0, time($0)) }
        let longest = max(times.map(\.1).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(times, id: \.0) { stage, t in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(stage.color)
                        .frame(width: 18 + 82 * t / longest, height: 22)
                    Text(stage.label).fontWeight(.semibold)
                    Text(t.sleepText).fontWeight(.semibold).monospacedDigit()
                    if stage != .awake, night.asleep > 0 {
                        Text((t / night.asleep).formatted(.percent.precision(.fractionLength(0))))
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
                .font(AppTypography.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func time(_ stage: SleepStage) -> TimeInterval {
        switch stage {
        // Everything that wasn't sleep, so it adds up to the total.
        case .awake: night.total - night.asleep
        case .asleep: night.asleep
        // Sleep without a stage counts as light.
        case .core: night.core + night.time(in: .asleep)
        default: night.time(in: stage)
        }
    }
}
