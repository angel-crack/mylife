//
//  TimelineView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct TimelineView: View {
    @State private var viewModel: TimelineViewModel

    init(repository: EventRepository) {
        _viewModel = State(initialValue: TimelineViewModel(repository: repository))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let errorMessage = viewModel.errorMessage {
                    EmptyStateView(symbolName: "exclamationmark.triangle", title: "Activity unavailable", message: errorMessage)
                } else if viewModel.events.isEmpty {
                    EmptyStateView(symbolName: "clock", title: "No activity yet", message: "MyLife will automatically collect your activity as data sources become connected.")
                } else {
                    List(viewModel.events) { event in
                        EventRow(event: event)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Timeline")
            .refreshable { viewModel.refresh() }
        }
    }
}

#Preview {
    TimelineView(repository: EventRepository(modelContext: try! ModelContainer(for: PersistedEvent.self).mainContext))
}
