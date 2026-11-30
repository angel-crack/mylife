# MyLife

MyLife is a native iOS application built with Swift, SwiftUI, SwiftData, and Apple system frameworks only.

The long-term goal is to collect personal information from several Apple and backend sources, turn that information into Events, and use those Events to build timelines, habits, insights, and other views.

Most of the app is still local and mock-driven. The exception is **Money**: bank notifications (SMS and email) are sent through a Shortcuts automation to the MyLife API at `https://life.negentropix.app` (see `backend/` and [docs/deploy.md](docs/deploy.md)), which parses and stores them.

## Current Status

Implemented:

- SwiftUI application with five tabs: Dashboard, Timeline, Money, Health, and Habits.
- Light, Dark, and System appearance settings persisted with `@AppStorage`.
- Native SwiftUI design system with reusable components.
- Central Event domain model and mock Event creation.
- SwiftData persistence for Events.
- SwiftData persistence for Habits and their 30-day history.
- Event and Habit repositories that hide `ModelContext` from Views.
- First-launch mock data seeding without duplicate insertion on later launches.
- Habit creation, editing, deletion, daily progress, weekly editing, and metric tracking.
- Timeline and Dashboard activity loaded from persisted Events.
- Auth0 sign-in (shared Negentropix tenant) with the refresh token in the Keychain.
- `Report Transaction` App Intent for Shortcuts automations; Money tab lists transactions from the API and records them as `expenseDetected` Events.
- FastAPI backend (`backend/`) with parsers for Bancolombia and Banco de Occidente notifications.

Not implemented:

- HealthKit collection.
- Core Location collection.
- MapKit.
- CloudKit or general synchronization (only transactions come from the backend).
- Background processing, notifications, analytics, or AI.
- Automated XCTest target. The project currently has no test target.

## Project Structure

```text
MyLife/
├── App/
│   ├── MyLifeApp.swift
│   ├── RootTabView.swift
│   └── TabSelection.swift
│
├── Core/
│   ├── DesignSystem/
│   │   ├── AppColors.swift
│   │   ├── AppIcons.swift
│   │   ├── AppRadius.swift
│   │   ├── AppSpacing.swift
│   │   ├── AppTypography.swift
│   │   └── Components/
│   │       ├── AppCard.swift
│   │       ├── EmptyStateView.swift
│   │       ├── MetricCard.swift
│   │       ├── ProgressRing.swift
│   │       ├── SectionHeader.swift
│   │       └── StatusBadge.swift
│   │
│   ├── Extensions/
│   │   ├── Date+Formatting.swift
│   │   └── Haptics.swift
│   │
│   ├── Models/
│   │   ├── AppearanceMode.swift
│   │   ├── DailySummary.swift
│   │   ├── Event.swift
│   │   ├── Goal.swift
│   │   ├── Habit.swift
│   │   ├── PersistedEvent.swift
│   │   ├── PersistedHabit.swift
│   │   ├── SleepSession.swift
│   │   ├── Transaction.swift
│   │   ├── Trip.swift
│   │   └── Workout.swift
│   │
│   ├── Services/
│   │   ├── DataProviding.swift
│   │   ├── EventFactory.swift
│   │   ├── EventRepository.swift
│   │   ├── EventRepositoryEnvironment.swift
│   │   ├── HabitRepository.swift
│   │   ├── HabitRepositoryEnvironment.swift
│   │   ├── MockDataService.swift
│   │   └── PersistenceConfiguration.swift
│   │
│   └── Views/
│       └── EventRow.swift
│
├── Features/
│   ├── Dashboard/
│   ├── Habits/
│   ├── Health/
│   ├── Money/
│   ├── Settings/
│   └── Timeline/
│
└── Resources/
```

The Xcode project uses a file-system-synchronized group. Files placed inside `MyLife/` are automatically included in the app target; the project file normally does not need manual source-file entries.

## Runtime Architecture

The main data flow is:

```text
MyLifeApp
   │
   ├── creates one SwiftData ModelContainer
   ├── creates EventRepository
   ├── creates HabitRepository
   ├── seeds mock Events and Habits if their stores are empty
   └── injects repositories into RootTabView

RootTabView
   ├── DashboardView → DashboardViewModel → EventRepository/HabitRepository
   ├── TimelineView  → TimelineViewModel  → EventRepository
   ├── HabitsView    → HabitsViewModel    → HabitRepository
   ├── MoneyView
   └── HealthView
```

Views do not directly create or query `ModelContext`. Repositories own SwiftData access. ViewModels own screen state and call repositories. This keeps persistence separate from SwiftUI and leaves room for future sync services.

## Application Entry Point

### `App/MyLifeApp.swift`

The `App` entry point:

1. Creates the centralized SwiftData `ModelContainer`.
2. Creates one `EventRepository` and one `HabitRepository` using the container's `mainContext`.
3. Seeds mock Events and Habits only when their local stores are empty.
4. Creates `RootTabView` with the repositories.
5. Provides the container and repositories through the SwiftUI environment.

A persistence failure currently calls `fatalError`, because the app cannot operate correctly without its local store. Feature-level fetch/save errors are handled more locally by ViewModels where applicable.

### `App/RootTabView.swift`

Defines the five-tab navigation structure:

- Dashboard
- Timeline
- Money
- Health
- Habits

It also applies the stored appearance preference and owns the shared tab-selection object used when the Dashboard Habits widget navigates to the Habits tab.

### `App/TabSelection.swift`

Defines `AppTab` and `TabSelectionStore`. The Dashboard can set the selected tab to `.habits` without directly controlling the entire `TabView`.

## SwiftData Persistence

### `Core/Services/PersistenceConfiguration.swift`

The single source of truth for the app's SwiftData schema:

```swift
ModelContainer(for: PersistedEvent.self, PersistedHabit.self)
```

Add future SwiftData models here when they become real persisted features.

### `Core/Models/PersistedEvent.swift`

SwiftData storage record for the Event domain model.

It stores:

- UUID identity.
- Timestamp and creation date.
- Event type and source as raw String values.
- Optional source event ID.
- Optional encoded payload `Data`.

It maps between the persistence representation and the domain `Event` struct.

### `Core/Models/PersistedHabit.swift`

SwiftData storage record for a Habit.

Habit contains enums and associated values that are not stored directly as one SwiftData field, so the record stores simple values:

- Icon kind and icon value.
- Color, direction, category, and streak objective raw values.
- Habit kind as `boolean` or `metric`.
- Metric target and unit when applicable.
- 30-day history encoded as JSON `Data`.

This keeps the SwiftData schema concrete and avoids storing arbitrary Swift enums or generic values.

### `Core/Services/EventRepository.swift`

The only persistence layer for Events. It supports:

- Fetching all Events sorted by timestamp.
- Fetching Events for one calendar day.
- Saving one Event.
- Saving multiple Events.
- Deleting one Event.
- Deleting multiple Events.
- Checking whether a source and source event ID already exist.
- Seeding mock Events only when the Event store is empty.

### `Core/Services/HabitRepository.swift`

The only persistence layer for Habits. It supports:

- Fetching all persisted Habits.
- Saving one Habit.
- Saving multiple Habits.
- Deleting a Habit.
- Seeding mock Habits only when the Habit store is empty.

### Repository environment files

- `EventRepositoryEnvironment.swift`
- `HabitRepositoryEnvironment.swift`

These define optional SwiftUI environment values for repositories. The current feature roots receive repositories through initializers, which makes dependencies explicit. The environment values are available for future screens that prefer environment injection.

## Domain Models

### `Core/Models/Event.swift`

The central ingestion model. It represents something that happened at a point in time.

Important fields:

- `id`
- `timestamp`
- `type`
- `source`
- `sourceEventId`
- `createdAt`
- `payloadData`

`EventType` currently includes sleep, workout, location, trip, message, expense, and habit event types.

`EventSource` currently includes HealthKit, Core Location, Shortcuts, manual, backend, and mock sources.

The enums are real domain code, but only the `.mock` source is currently generated by the app's mock flow. HealthKit, Core Location, Shortcuts, backend, and manual cases are prepared for future use.

### Event payloads

Event payloads are encoded into `Data` so the Event stays persistence-friendly. Example Codable payload types are provided for:

- `WorkoutPayload`
- `LocationPayload`
- `MessagePayload`

`EventFactory` encodes payloads, and `Event.payload(as:)` decodes them when a caller knows the expected type.

### `Core/Models/Habit.swift`

The domain Habit model supports:

- SF Symbol or emoji icon.
- Semantic color token.
- Build or Quit direction.
- Category.
- Streak objective.
- Boolean habits.
- Metric habits with a target and unit.
- Per-day numeric history.

Boolean completion is represented as `0` or `1`. Metric progress is represented by the recorded numeric value and compared with its target.

Other domain models already defined for future work:

- `SleepSession`
- `Workout`
- `Transaction`
- `Trip`
- `Goal`
- `DailySummary`

They are currently used for mock/dashboard composition, but they are not all registered as SwiftData models.

## Mock Data

### `Core/Services/MockDataService.swift`

This is mock data, not an integration.

It generates one realistic day containing:

- Sleep.
- Morning and evening trips.
- A workout.
- Several expenses.
- Eight habits with 30 days of history.
- Events created through `EventFactory`.

The mock Events use source labels such as `.healthKit`, `.coreLocation`, and `.mock` to demonstrate how future collectors will be represented. No HealthKit or Core Location APIs are called.

The mock service remains useful for:

- First-launch seed data.
- Previews.
- Development without external permissions or accounts.
- Testing the UI before integrations exist.

## Dashboard

### `Features/Dashboard/DashboardView.swift`

Renders:

- Greeting.
- Sleep metric.
- Activity metric.
- Spending metric.
- Compact Habits widget.
- Today's persisted Events.

The Dashboard keeps Sleep, Activity, and Spending as mock-derived metrics for now. Its activity section reads persisted Events through `DashboardViewModel`.

### `DashboardViewModel.swift`

Receives an `EventRepository` and `HabitRepository`.

It:

- Loads persisted Events.
- Loads persisted Habits.
- Saves Dashboard habit taps and week edits.
- Computes the current habit progress display.
- Keeps existing mock metrics until real domain calculations are added.

### `HabitsMiniCard.swift`

The Dashboard Habits widget contains:

- A left summary area with the title and progress ring.
- A right 2×2 grid of pending habit squares.
- Vertical paging when more than four pending habits exist.
- Haptic feedback for habit taps.
- Navigation to the Habits tab when tapping the card body.
- The seven-day editor when long-pressing a habit square.

## Timeline

### `Features/Timeline/TimelineViewModel.swift`

Receives an `EventRepository`, fetches persisted Events, and keeps loading errors in view-model state.

### `TimelineView.swift`

Renders:

- Persisted Events in chronological order.
- Event type display name.
- Event source display name.
- Existing empty state when no Events exist.
- Existing error state when SwiftData loading fails.

The Timeline does not create mock Events and does not know whether an Event came from a future real integration.

### `Core/Views/EventRow.swift`

Shared Event row used by Dashboard and Timeline. It displays timestamp, SF Symbol, friendly event type, and source.

## Habits

### `Features/Habits/HabitsView.swift`

Receives the shared `HabitRepository` and creates a repository-backed `HabitsViewModel`.

Supports:

- Card view.
- Table view.
- Settings navigation.
- Add Habit sheet.

### `HabitsViewModel.swift`

Loads persisted habits and saves changes for:

- Boolean completion toggles.
- Metric `+1` updates.
- Manual numeric values.
- Seven-day history edits.
- New habits.
- Habit property edits.
- Habit deletion.

### Habit UI files

- `HabitCard.swift`: individual habit card, progress state, haptics, long press.
- `HabitCardsView.swift`: scrollable card list.
- `HabitsTableView.swift`: weekly habit table.
- `HabitHeatmapGrid.swift`: 30-day habit heatmap.
- `HabitMonthCalendarView.swift`: calendar view with month navigation.
- `HabitWeekEditorView.swift`: last-seven-days editor with day selection, boolean toggles, wheel picker, plus/minus, and direct numeric input.
- `HabitDetailView.swift`: calendar, edit menu, and delete action.
- `AddHabitView.swift`: new/edit habit form.
- `HabitIconView.swift`: renders SF Symbol or emoji icons.
- `HabitColorToken+Color.swift`: maps model color tokens to SwiftUI colors.
- `HabitProgressStore.swift`: small shared interface used by week editing from Dashboard and Habits.

## Other Tabs

### Money

`Features/Money/MoneyView.swift` is a placeholder. Expense records exist in mock data and Event data, but no expense management feature exists yet.

### Health

`Features/Health/HealthView.swift` is a placeholder. No HealthKit permission or API code exists.

### Settings

`Features/Settings/SettingsView.swift` persists appearance selection using `@AppStorage`.

### Design System

`Core/DesignSystem/` contains the reusable visual language:

- `AppColors`: semantic system colors.
- `AppTypography`: Dynamic Type-based semantic fonts.
- `AppSpacing`: spacing scale.
- `AppRadius`: corner radius scale.
- `AppIcons`: generic SF Symbol names.
- `AppCard`: reusable surface.
- `MetricCard`: dashboard metric tile.
- `SectionHeader`: section title/action row.
- `StatusBadge`: semantic status label.
- `EmptyStateView`: empty/error placeholder.
- `ProgressRing`: circular progress indicator.

## What Is Real vs Mock

| Area | Current status |
|---|---|
| SwiftUI navigation | Real app code |
| Design system | Real reusable UI code |
| SwiftData Event storage | Real local persistence |
| SwiftData Habit storage | Real local persistence |
| Event repository | Real local repository |
| Habit repository | Real local repository |
| Event payload encoding | Real Codable/Data mechanism |
| MockDataService | Mock data only |
| Sleep metrics | Mock-derived |
| Activity steps | Mock-derived |
| Spending totals | Mock-derived from mock transactions |
| Habit initial values | Mock seed data, then locally persisted |
| Timeline Events | Persisted locally after mock seeding |
| HealthKit | Not implemented |
| Core Location | Not implemented |
| AWS/backend | Not implemented |
| iMessage/Shortcuts | Not implemented |
| Networking/authentication | Not implemented |
| Background execution | Not implemented |
| Cloud sync | Not implemented |

## First Launch and Restart Behavior

### First launch

```text
App starts
   ↓
ModelContainer opens/creates local SwiftData store
   ↓
EventRepository sees no Events → saves mock Events
HabitRepository sees no Habits → saves mock Habits
   ↓
Views load persisted records through ViewModels
```

### Later launch

```text
App starts
   ↓
Existing SwiftData store opens
   ↓
Repositories find existing records
   ↓
Mock seed functions do nothing
   ↓
Existing Events and Habits are displayed
```

Deleting the app or clearing its simulator data deletes the local store and causes mock data to seed again.

## How to Run

### Xcode

1. Open `MyLife.xcodeproj`.
2. Select an iPhone Simulator or connected iPhone.
3. Press Run.
4. The app launches on Dashboard.

### Command line build

```bash
xcodebuild \
  -project MyLife.xcodeproj \
  -scheme MyLife \
  -destination 'generic/platform=iOS Simulator' \
  -configuration Debug \
  build
```

## How to Test Persistence Manually

### Simulator

1. Run the app in an iPhone Simulator.
2. Open Habits.
3. Tap `+1` on Drink water or another habit.
4. Create a new habit with the `+` button.
5. Edit a habit or change a previous day's value.
6. Terminate the app.
7. Launch it again without uninstalling it.
8. Confirm the habit value, new habit, and edits remain.
9. Open Timeline and confirm Events remain.
10. Confirm mock records were not duplicated.

To reset the simulator database:

```bash
xcrun simctl uninstall <SIMULATOR_ID> com.aubarnes.MyLife
```

Find simulator IDs with:

```bash
xcrun simctl list devices available
```

### Physical iPhone

1. Connect the iPhone to the Mac.
2. Select it as the Xcode run destination.
3. Build and run.
4. Change a habit value or create a habit.
5. Stop and relaunch the app without deleting it.
6. Confirm the habit data remains.

The local SwiftData store is device-local. It does not sync between Simulator, iPhone, or AWS.

## Current Limitations and Next Steps

- Repository methods currently use basic `try?` handling in some ViewModel mutations; a later pass can expose user-facing save errors consistently.
- There is no automated test target yet. Add an XCTest target and in-memory SwiftData tests for Event and Habit repositories.
- Habits and Events are local only. No synchronization queue exists.
- Mock seed detection currently checks whether the relevant store is empty. Future ingestion should use `source + sourceEventId` deduplication during imports.
- Domain models such as Transactions, Workouts, SleepSessions, Trips, and Goals are not yet persisted independently.
- The app currently creates repositories in `MyLifeApp` and passes them into feature roots. This is intentional dependency injection, not a global singleton.
