//
//  ProjectMath.swift
//  MyLife
//
//  Saving for something: how much is set aside, what it takes from each
//  period and when it will be complete. Pure logic, like PlanMath.
//
//  What a project sets aside leaves the period's money at once, and what is
//  paid from the project doesn't count as spending. Paying more than was set
//  aside takes the difference from the period it was paid in.
//

import Foundation

struct Project: Codable, Identifiable, Hashable {
    struct Cost: Codable, Hashable {
        var name: String
        var amountMinor: Int
    }

    /// Empty until the server gives it one.
    var id = ""
    var name: String
    var targetMinor: Int
    /// Already saved when it was created.
    var startMinor = 0
    /// "yyyy-MM-dd"
    var dueDate: String?
    /// Period key → what's set aside from that period on.
    var setAside: [String: Int]
    var costs: [Cost] = []
    /// The period it was finished in; what was left went back to it.
    var endedIn: String?

    /// Planned for the period `key` ("2026-12").
    func amount(in key: String) -> Int {
        setAside.filter { $0.key <= key }.max { $0.key < $1.key }?.value ?? 0
    }

    /// A new usual amount. A one-time amount already chosen for this period stays.
    mutating func setUsual(_ minor: Int, current: String, next: String) {
        let from = amount(in: current) == amount(in: next) ? current : next
        setAside = setAside.filter { $0.key < from || (from == next && $0.key == current) }
        setAside[from] = minor
    }

    /// Only this period; the usual amount comes back in the next one.
    mutating func setOnce(_ minor: Int, current: String, next: String) {
        let usual = amount(in: next)
        setAside[current] = minor
        setAside[next] = usual
    }
}

struct ProjectStatus: Equatable {
    /// Set aside so far, this period included; what was already spent is part of it.
    var saved = 0
    var spent = 0
    /// What it takes from the period (negative when finishing gives money back).
    var taken = 0

    var left: Int { saved - spent }
}

/// When it would be complete, setting aside the same amount every period.
struct ProjectOutlook: Equatable {
    let periods: Int
    let date: Date
}

extension PlanMath {
    func status(of project: Project, through period: BudgetPeriod) -> ProjectStatus {
        var byPeriod: [String: Int] = [:]
        for m in projectMovements where m.projectId == project.id {
            byPeriod[calendar.period(containing: m.date).key, default: 0] += m.isOut ? m.minor : -m.minor
        }
        guard let first = (Array(project.setAside.keys) + byPeriod.keys).min(), first <= period.key else { return ProjectStatus() }
        var out = ProjectStatus(saved: project.startMinor)
        for offset in stride(from: -Self.months(from: first, to: period.key), through: 0, by: 1) {
            let key = calendar.period(after: period, by: offset).key
            out.spent += byPeriod[key] ?? 0
            let before = out.saved
            if let ended = project.endedIn, key >= ended {
                out.saved = max(out.spent, 0)
            } else {
                out.saved += max(min(project.amount(in: key), project.targetMinor - out.saved), 0)
                out.saved = max(out.saved, out.spent)
            }
            out.taken = out.saved - before
        }
        return out
    }

    /// nil when nothing is set aside.
    func outlook(saved: Int, target: Int, perPeriod: Int, from period: BudgetPeriod) -> ProjectOutlook? {
        let missing = target - saved
        guard missing > 0 else { return ProjectOutlook(periods: 0, date: period.start) }
        guard perPeriod > 0 else { return nil }
        let periods = (missing + perPeriod - 1) / perPeriod
        guard periods <= 600 else { return nil }
        return ProjectOutlook(periods: periods, date: calendar.period(after: period, by: periods).start)
    }

    /// What each coming period needs to make it by `due`, rounded up to $ 1.000. nil when no period starts before then.
    func needed(saved: Int, target: Int, by due: Date, from period: BudgetPeriod) -> Int? {
        var periods = 0
        while periods < 600, calendar.period(after: period, by: periods + 1).start <= due { periods += 1 }
        guard periods > 0 else { return nil }
        let step = 100_000
        return (max(target - saved, 0) + periods * step - 1) / (periods * step) * step
    }

    private static func months(from a: String, to b: String) -> Int {
        func index(_ key: String) -> Int { let p = key.split(separator: "-").compactMap { Int($0) }; return p.count == 2 ? p[0] * 12 + p[1] : 0 }
        return index(b) - index(a)
    }
}
