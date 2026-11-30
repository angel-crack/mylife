//
//  TimelineView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct TimelineView: View {
    @State private var viewModel: TimelineViewModel
    @State private var section: Section = .timeline
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var mobility: MobilityStore?
    private let tracker = LocationTracker.shared

    enum Section: Hashable { case timeline, drives, places }

    init(repository: EventRepository) {
        _viewModel = State(initialValue: TimelineViewModel(repository: repository))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $section) {
                    Text("Timeline").tag(Section.timeline)
                    Text("Drives").tag(Section.drives)
                    Text("Places").tag(Section.places)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.xs)

                switch section {
                case .timeline: timeline
                case .drives: if let mobility { DrivesView().environment(mobility) }
                case .places: if let mobility { PlacesView().environment(mobility) }
                }
            }
            .navigationTitle(section == .timeline ? "Timeline" : (section == .drives ? "Drives" : "Places"))
            .background(AppColors.groupedBackground)
        }
        .environment(tracker)
        .onAppear { if mobility == nil { mobility = MobilityStore(context: modelContext) } }
        .task { await tracker.refreshDrives() }
        .onChange(of: tracker.revision) { _, _ in
            mobility?.reload()
            viewModel.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await tracker.refreshDrives() } }
        }
    }

    private var timeline: some View {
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
            .refreshable { viewModel.refresh() }
    }
}

#Preview {
    TimelineView(repository: EventRepository(modelContext: try! ModelContainer(for: PersistedEvent.self).mainContext))
}
