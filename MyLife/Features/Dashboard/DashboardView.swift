//
//  DashboardView.swift
//  MyLife
//

import SwiftUI

struct DashboardView: View {
    @State private var viewModel = DashboardViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(viewModel.greeting)
                        .font(.largeTitle.bold())
                        .padding(.horizontal)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                        MetricCard(title: "Sleep", value: viewModel.sleepDurationText, symbolName: "moon.zzz.fill", tint: .indigo)
                        MetricCard(title: "Activity", value: "\(viewModel.stepsText) steps", symbolName: "figure.walk", tint: .green)
                        MetricCard(title: "Spending", value: viewModel.totalSpendingText, symbolName: "dollarsign.circle.fill", tint: .orange)
                        MetricCard(title: "Habits", value: viewModel.completedHabitsText, symbolName: "checkmark.circle.fill", tint: .teal)
                    }
                    .padding(.horizontal)

                    TodaysActivityCard(events: viewModel.todaysEvents)
                        .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
        }
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let symbolName: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbolName)
                .font(.title2)
                .foregroundStyle(tint)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }
}

private struct TodaysActivityCard: View {
    let events: [Event]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today's Activity")
                .font(.headline)

            VStack(spacing: 0) {
                ForEach(events) { event in
                    EventRow(event: event)
                    if event.id != events.last?.id {
                        Divider()
                    }
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }
}

#Preview {
    DashboardView()
}
