//
//  TimelineView.swift
//  MyLife
//

import SwiftUI

struct TimelineView: View {
    @State private var viewModel = TimelineViewModel()

    var body: some View {
        NavigationStack {
            List(viewModel.events) { event in
                EventRow(event: event)
            }
            .listStyle(.plain)
            .navigationTitle("Timeline")
            .refreshable { viewModel.refresh() }
        }
    }
}

#Preview {
    TimelineView()
}
