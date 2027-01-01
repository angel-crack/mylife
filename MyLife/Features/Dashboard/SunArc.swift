//
//  SunArc.swift
//  MyLife
//
//  The day as an arc: the sun sits at the current time, the line behind it is
//  the day so far, and each small dot is something that happened.
//

import SwiftUI

/// The part of the day: decides what Today shows first.
enum DayPart {
    case morning, day, evening

    init(_ date: Date, calendar: Calendar = .current) {
        switch calendar.component(.hour, from: date) {
        case 4..<12: self = .morning
        case 12..<19: self = .day
        default: self = .evening
        }
    }

    var greeting: String {
        switch self {
        case .morning: tr("Good morning")
        case .day: tr("Good afternoon")
        case .evening: tr("Good evening")
        }
    }
}

struct SunArc: View {
    let now: Date
    let moments: [Date]
    let value: String
    let caption: String

    /// 6:00 to midnight; starts earlier on days that did. What happened before 4:00 belongs to the night before.
    private var span: (start: Date, end: Date) {
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: now)
        let first = (moments + [now]).map { calendar.component(.hour, from: $0) }.filter { $0 >= 4 }.min() ?? 0
        let start = calendar.date(bySettingHour: min(first, 6), minute: 0, second: 0, of: now) ?? midnight
        return (start, calendar.date(byAdding: .day, value: 1, to: midnight) ?? now)
    }

    /// Dots closer than 20 minutes would sit on top of each other.
    private var dots: [Date] {
        moments.filter { $0 >= span.start }.sorted().reduce(into: []) { out, date in
            if let last = out.last, date.timeIntervalSince(last) < 20 * 60 { return }
            out.append(date)
        }
    }

    var body: some View {
        let (start, end) = span
        let share = { (date: Date) in min(max(date.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1) }
        ArcCard(sun: share(now), line: share(now), dots: dots.map(share), value: value, caption: caption,
                start: start.shortTimeString, end: end.shortTimeString,
                sky: DayPart(now) == .evening ? AppColors.nightSky : AppColors.daySky)
            .accessibilityValue("\(moments.count) moments so far today")
    }
}

/// The arc itself: a sun, a line and dots, each at its share (0…1) of the way.
struct ArcCard: View {
    /// nil hides the sun.
    let sun: Double?
    let line: Double
    var dots: [Double] = []
    let value: String
    let caption: String
    let start: String
    let end: String
    var sky = AppColors.daySky

    private let height: CGFloat = 196

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ArcLine().stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                ArcLine(end: line).stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                ForEach(Array(dots.enumerated()), id: \.offset) { _, share in
                    Circle().fill(.white).padding(3).background(sky, in: Circle())
                        .frame(width: 15, height: 15)
                        .position(ArcLine.point(share, width: geo.size.width))
                }
                if let sun {
                    Circle().fill(AppColors.sun).padding(5).background(sky, in: Circle())
                        .frame(width: 44, height: 44)
                        .position(ArcLine.point(sun, width: geo.size.width))
                }
                VStack(spacing: 0) {
                    Text(value).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.5)
                    Text(caption).font(AppTypography.subheadline).opacity(0.88).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(width: max(geo.size.width - 130, 0))
                .position(x: geo.size.width / 2, y: 112)
                HStack {
                    Text(start)
                    Spacer()
                    Text(end)
                }
                .font(AppTypography.caption.monospacedDigit())
                .opacity(0.88)
                .padding(.horizontal, AppSpacing.lg)
                .position(x: geo.size.width / 2, y: height - 16)
            }
        }
        .foregroundStyle(.white)
        .frame(height: height)
        .background(sky, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(caption)")
    }
}

/// Half an ellipse, left to right, drawn up to `end` (0…1).
private struct ArcLine: Shape {
    var end: Double = 1

    static func point(_ share: Double, width: CGFloat) -> CGPoint {
        let angle = Double.pi * (1 - share)
        return CGPoint(x: width / 2 + (width / 2 - 32) * cos(angle), y: 154 - 116 * sin(angle))
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: Self.point(0, width: rect.width))
            guard end > 0 else { return }
            for i in 1...64 { p.addLine(to: Self.point(end * Double(i) / 64, width: rect.width)) }
        }
    }
}

#Preview {
    SunArc(now: Date(), moments: [], value: "4 left", caption: "habits for today").padding()
}
