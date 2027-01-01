//
//  MomentView.swift
//  MyLife
//
//  "What was I doing?": the day of an expense in the Timeline, opened at the
//  minute it happened, to remember what it was for.
//

import MapKit
import SwiftUI

/// A moment to look up, for sheets.
struct MomentRequest: Identifiable, Hashable {
    let id: String
    let date: Date
    let title: String
    var amount: String?
}

struct MomentView: View {
    let request: MomentRequest

    @Environment(MobilityStore.self) private var mobility
    @Environment(\.eventRepository) private var repository

    var body: some View {
        let moment = mobility.moment(at: request.date)
        let events = events
        let next = events.firstIndex { $0.timestamp > request.date } ?? events.count
        ScrollViewReader { proxy in
            List {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(moment.title).font(AppTypography.headline)
                            Text(moment.detail).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                        }
                    } icon: {
                        Image(systemName: moment.symbol).foregroundStyle(moment.isKnown ? EventKind.places.color : .secondary)
                    }
                    if let visit = moment.visit {
                        Map(initialPosition: .region(MKCoordinateRegion(center: visit.point.coordinate, latitudinalMeters: 600, longitudinalMeters: 600)), interactionModes: []) {
                            Marker(mobility.placeByVisit[visit.id]?.name ?? tr("Here"), coordinate: visit.point.coordinate).tint(EventKind.places.color)
                        }
                        .frame(height: 140)
                        .listRowInsets(EdgeInsets())
                        NavigationLink("About this visit") { VisitDetailView(visit: visit) }
                    } else if let drive = moment.drive {
                        NavigationLink("See the route") { DriveDetailView(drive: drive) }
                    }
                }

                Section {
                    ForEach(events.prefix(next)) { row($0) }
                    marker.id("moment")
                    ForEach(events.dropFirst(next)) { row($0) }
                } header: {
                    Text(request.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                } footer: {
                    Text("The time is the one in the bank's message; some banks send it a few minutes late.")
                }
            }
            .onAppear {
                if next > 6 { proxy.scrollTo("moment", anchor: .center) }
            }
        }
        .navigationTitle("What was I doing?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ event: Event) -> some View {
        NavigationLink { EventDetailView(event: event) } label: {
            EventRow(event: event, placeName: mobility.place(for: event)?.name)
        }
    }

    private var marker: some View {
        HStack(spacing: AppSpacing.md) {
            Text(request.date.shortTimeString)
                .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                .frame(width: 48, alignment: .leading)
            Image(systemName: "creditcard.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(AppColors.accent.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(request.title).font(AppTypography.body.weight(.semibold)).lineLimit(1)
                Text("This one").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
            }
            Spacer(minLength: 0)
            if let amount = request.amount { Text(amount).font(AppTypography.subheadline.weight(.semibold).monospacedDigit()) }
        }
        .padding(.vertical, AppSpacing.xs)
        .listRowBackground(AppColors.accent.opacity(0.12))
    }

    /// The whole day, without the expense itself (it's the highlighted row).
    private var events: [Event] {
        let day = Calendar.current.startOfDay(for: request.date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        return ((try? repository?.fetchEvents(from: day, to: end)) ?? []).filter { !$0.isSample && $0.sourceEventId != request.id }
    }
}

extension MobilityStore.Moment {
    var symbol: String { !isKnown ? "location.slash" : (drive != nil ? "car.fill" : "mappin.circle.fill") }
}

/// Where you were then, in one row, with the day behind it.
struct WhereaboutsSection: View {
    let date: Date
    let title: String
    var transactionId = ""
    var amount: String?
    var header = "What was I doing?"

    @Environment(MobilityStore.self) private var mobility

    var body: some View {
        let moment = mobility.moment(at: date)
        Section {
            NavigationLink {
                MomentView(request: MomentRequest(id: transactionId, date: date, title: title, amount: amount))
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(moment.title)
                        Text(moment.isKnown ? moment.detail : tr("See the rest of that day")).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                    }
                } icon: {
                    Image(systemName: moment.symbol).foregroundStyle(moment.isKnown ? EventKind.places.color : .secondary)
                }
            }
        } header: {
            Text(header)
        }
    }
}
