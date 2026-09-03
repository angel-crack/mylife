//
//  HabitsMiniCard.swift
//  MyLife
//

import SwiftUI

struct HabitsMiniCard: View {
    let habits: [Habit]
    let progress: Double
    let progressText: String
    let habitStore: any HabitProgressStore
    let onTap: (Habit) -> Void

    @Environment(TabSelectionStore.self) private var tabSelection
    @State private var habitToEdit: Habit?

    private let pageSize = 4

    var body: some View {
        Button {
            tabSelection.selection = .habits
        } label: {
            AppCard {
                GeometryReader { proxy in
                    HStack(spacing: 0) {

                        // MARK: - Left Summary
                        leftSection
                            .frame(
                                width: proxy.size.width * 0.38,
                                height: proxy.size.height
                            )

                        // Half of the normal outer spacing
                        Spacer()
                            .frame(width: AppSpacing.xxl / 2)

                        // MARK: - Right Habits
                        rightSection
                            .frame(
                                width: proxy.size.width * 0.62 - AppSpacing.xxl / 2,
                                height: proxy.size.height
                            )

                        // Half of the normal outer spacing
                        Spacer()
                            .frame(width: AppSpacing.sm / 2)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .sheet(item: $habitToEdit) { habit in
            HabitWeekEditorView(habit: habit, viewModel: habitStore)
        }
    }

    // MARK: - Left Section

    private var leftSection: some View {
        VStack( spacing: 0) {
            Text("Habits")
                .font(AppTypography.subheadline)
                .foregroundStyle(AppColors.secondaryText)
                
                
            Spacer()
                .frame(height: AppSpacing.md)

            ProgressRing(
                progress: progress,
                valueText: progressText,
                tint: .teal,
                lineWidth: 5
            )
            .frame(width: 54, height: 54)
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: .top
        )
    }

    // MARK: - Right Section

    @ViewBuilder
    private var rightSection: some View {
        if pages.isEmpty {

            VStack {
                Spacer()

                Text("All done")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        } else {

            GeometryReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {

                    LazyVStack(spacing: 0) {

                        ForEach(pages.indices, id: \.self) { pageIndex in

                            habitGrid(
                                habits: pages[pageIndex],
                                size: proxy.size
                            )
                            .frame(
                                width: proxy.size.width,
                                height: proxy.size.height
                            )
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
            }
        }
    }

    // MARK: - Habit Grid

    private func habitGrid(
        habits: [Habit],
        size: CGSize
    ) -> some View {

        let spacing = AppSpacing.xs

        let cellWidth = (size.width - spacing) / 2
        let cellHeight = (size.height - spacing) / 2

        return VStack(spacing: spacing) {

            HStack(spacing: spacing) {

                habitCell(
                    habits[safe: 0],
                    width: cellWidth,
                    height: cellHeight
                )

                habitCell(
                    habits[safe: 1],
                    width: cellWidth,
                    height: cellHeight
                )
            }

            HStack(spacing: spacing) {

                habitCell(
                    habits[safe: 2],
                    width: cellWidth,
                    height: cellHeight
                )

                habitCell(
                    habits[safe: 3],
                    width: cellWidth,
                    height: cellHeight
                )
            }
        }
    }

    // MARK: - Habit Cell

    @ViewBuilder
    private func habitCell(
        _ habit: Habit?,
        width: CGFloat,
        height: CGFloat
    ) -> some View {

        if let habit {

            Button {
                switch habit.kind {
                case .boolean:
                    Haptics.light()
                case .metric:
                    Haptics.medium()
                }
                onTap(habit)
            } label: {

                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous)
                        .fill(habit.colorToken.color.opacity(0.15))

                    if case .metric = habit.kind {
                        // Shows how close a tap-to-progress habit is to its goal.
                        ProgressRing(progress: habit.progressToday, tint: habit.colorToken.color, lineWidth: 3)
                            .padding(6)
                    }

                    HabitIconView(icon: habit.icon)
                        .font(.callout)
                        .foregroundStyle(habit.colorToken.color)
                        .padding(AppSpacing.xs)
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                // Opens the last-7-days editor without also registering a tap.
                LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    Haptics.rigid()
                    habitToEdit = habit
                }
            )
            .frame(
                width: width,
                height: height
            )

        } else {

            // Empty slot keeps the 2×2 grid geometry intact.
            Color.clear
                .frame(
                    width: width,
                    height: height
                )
        }
    }

    // MARK: - Paging

    private var pages: [[Habit]] {
        guard !habits.isEmpty else {
            return []
        }

        return stride(
            from: 0,
            to: habits.count,
            by: pageSize
        ).map {
            Array(
                habits[
                    $0..<min($0 + pageSize, habits.count)
                ]
            )
        }
    }
}

// MARK: - Safe Array Access

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Preview

#Preview {
    let store = HabitsViewModel()
    return HabitsMiniCard(
        habits: store.habits,
        progress: 0.6,
        progressText: "5/8",
        habitStore: store
    ) { _ in }
    .frame(height: 118)
    .padding()
    .environment(TabSelectionStore())
}

