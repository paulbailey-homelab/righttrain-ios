import Foundation
import SwiftUI

struct WindowSetupView: View {
    @Environment(WindowSetupViewModel.self) private var viewModel
    var onStationFieldEditingBegan: (ContentScrollTarget) -> Void = { _ in }
    var openStationPicker: (StationPickerSelectionRole) -> Void = { _ in }
    var showSearchResults: () -> Void = {}

    /// 30 min to 6 h in 30 min steps — the range the backend accepts.
    private static let windowOptions = Array(stride(from: 30, through: 360, by: 30))

    /// The backend expands the timetable for today plus 27 days (UK dates),
    /// so later searches would find nothing.
    static let searchableDaysAhead = 27

    /// Departure times the backend has timetable data for: from now to the
    /// end of the last searchable UK day.
    static func departureRange(now: Date = Date()) -> ClosedRange<Date> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .current
        let today = calendar.startOfDay(for: now)
        guard let dayAfterLast = calendar.date(byAdding: .day, value: searchableDaysAhead + 1, to: today),
              let end = calendar.date(byAdding: .minute, value: -1, to: dayAfterLast),
              end > now else {
            return now...now.addingTimeInterval(60)
        }
        return now...end
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        return Form {
            Section {
                StationFormRow(title: "From", station: viewModel.origin, placeholder: "Choose origin") {
                    onStationFieldEditingBegan(.originStationField)
                    openStationPicker(.origin)
                }
                .id(ContentScrollTarget.originStationField)

                StationFormRow(title: "To", station: viewModel.destination, placeholder: "Choose destination") {
                    onStationFieldEditingBegan(.destinationStationField)
                    openStationPicker(.destination)
                }
                .id(ContentScrollTarget.destinationStationField)
            } footer: {
                if viewModel.canSwapStations {
                    Button {
                        viewModel.swapStations()
                    } label: {
                        Label("Swap From and To", systemImage: "arrow.up.arrow.down")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .sensoryFeedback(.selection, trigger: viewModel.origin?.crs)
                }
            }

            Section {
                DatePicker("Depart after", selection: $viewModel.departureStart, in: Self.departureRange(), displayedComponents: [.date, .hourAndMinute])

                Picker("Departure window", selection: windowMinutesSelection) {
                    ForEach(Self.windowOptions, id: \.self) { minutes in
                        Text(windowRangeText(minutes)).tag(minutes)
                    }
                }
                .pickerStyle(.menu)
                .sensoryFeedback(.selection, trigger: viewModel.windowMinutes)
            } footer: {
                if !viewModel.canUseMultiLegRouting {
                    Label("Direct trains only for now. Journeys that need a change aren't supported yet.", systemImage: "info.circle")
                }
            }

            if viewModel.canUseMultiLegRouting {
                Section {
                    Toggle("Direct trains only", isOn: $viewModel.directTrainsOnly)
                        .sensoryFeedback(.selection, trigger: viewModel.directTrainsOnly)
                } footer: {
                    Text(viewModel.directTrainsOnly
                        ? "Journeys with a change are hidden, but one is still offered if it gets you there much sooner."
                        : "RightTrain compares every journey leaving within this window, direct or with a change.")
                }
            }
        }
        .readableContentMargins()
        .contentMargins(.top, RTSpacing.small, for: .scrollContent)
        .safeAreaBar(edge: .bottom) {
            searchJourneysButton
        }
        .tint(Color.rightTrainActionInk)
        .task {
            await viewModel.loadAppCapabilities()
        }
    }

    private var windowMinutesSelection: Binding<Int> {
        Binding {
            viewModel.windowMinutes
        } set: { newValue in
            let clamped = WindowSetupViewModel.normalizedWindowMinutes(newValue)
            guard viewModel.windowMinutes != clamped else { return }
            viewModel.windowMinutes = clamped
        }
    }

    private var searchJourneysButton: some View {
        FloatingPrimaryAction {
            Task { await searchJourneys() }
        } label: {
            // One search now, so the button no longer names a route shape the
            // user had to pick before seeing what actually runs.
            Text(viewModel.canUseMultiLegRouting ? "Find trains" : "Find direct trains")
        }
        .accessibilityHint(
            viewModel.canUseMultiLegRouting
                ? "Searches for journeys in the departure window, direct or with a change."
                : "Searches for direct trains in the departure window."
        )
    }

    private func searchJourneys() async {
        guard await viewModel.loadRecommendations() else {
            return
        }
        showSearchResults()
    }

    private func windowRangeText(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours > 0 && remainingMinutes > 0 {
            return "\(hours)h \(remainingMinutes)m"
        }
        if hours > 0 {
            return "\(hours)h"
        }
        return "\(remainingMinutes)m"
    }
}

/// A form row that opens the station picker: label on the left, the chosen
/// station (or placeholder) and its CRS code on the right, with a chevron —
/// the native Settings-style navigation row.
struct StationFormRow: View {
    var title: String
    var station: StationSuggestion?
    var placeholder: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            StationFormLabel(title: title, station: station, placeholder: placeholder)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens station picker.")
    }
}

/// Content of a station form row. Pass `showsChevron: false` inside a
/// `NavigationLink`, which draws its own disclosure indicator.
struct StationFormLabel: View {
    var title: String
    var station: StationSuggestion?
    var placeholder: String
    var showsChevron = true

    var body: some View {
        HStack(spacing: RTSpacing.small) {
            Text(title)
                .foregroundStyle(.primary)
                .frame(minWidth: 44, alignment: .leading)
            Spacer(minLength: RTSpacing.small)
            if let station {
                Text(station.displayName)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(station.crs.uppercased())
                    .font(.footnote.weight(.semibold))
                    .monospaced()
                    .foregroundStyle(.secondary)
            } else {
                Text(placeholder)
                    .foregroundStyle(.secondary)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(station.map { "\($0.displayName), \($0.crs.uppercased())" } ?? "No station selected")
    }
}
