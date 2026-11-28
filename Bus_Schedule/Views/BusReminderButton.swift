import OSLog
import SwiftUI
import UIKit
import BusScheduleCore

struct BusReminderButton: View {
    let location: Location
    let dayType: DayType
    @ObservedObject var scheduler: LocalBusReminderScheduler
    var isCompact: Bool = false
    var referenceDateOverride: Date? = nil

    @Environment(\.openURL) private var openURL
    @State private var isDialogPresented = false
    @State private var alert: ReminderAlert?

    var body: some View {
        if let referenceDateOverride {
            content(for: referenceDateOverride)
        } else {
            TimelineView(.periodic(from: Schedule.alignedTimelineEpoch, by: 1)) { context in
                content(for: context.date)
            }
        }
    }

    @ViewBuilder
    private func content(for referenceDate: Date) -> some View {
        let choices = Schedule.reminderChoices(
            for: location,
            dayType: dayType,
            referenceDate: referenceDate
        )
        let departureDate = choices.compactMap(\.departureDate).first
        let hasScheduledBus = departureDate != nil
        let hasAvailableChoice = choices.contains(where: \.isAvailable)
        let activeReminder = scheduler.activeReminder(
            matching: location,
            departureDate: departureDate,
            referenceDate: referenceDate
        )
        let isReminderActive = activeReminder != nil
        let canInteract = hasScheduledBus && (hasAvailableChoice || isReminderActive)

        if hasScheduledBus {
            Button {
                isDialogPresented = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isReminderActive ? "bell.badge.fill" : "bell")
                        .font(.system(size: isCompact ? 14 : 15, weight: .semibold))

                    Text(labelText(activeReminder: activeReminder, hasScheduledBus: hasScheduledBus))
                        .font(.system(size: isCompact ? 13.5 : 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundColor(canInteract ? .primary : .secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, isCompact ? 8 : 10)
                .background(GlassCapsuleBackground(fallbackStroke: .subtleBorder))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .confirmationDialog(
                activeReminder == nil ? BusScheduleStrings.remindThisBus : BusScheduleStrings.changeReminder,
                isPresented: $isDialogPresented,
                titleVisibility: .visible
            ) {
                ForEach(choices, id: \.leadMinutes) { choice in
                    Button(BusScheduleStrings.reminderLeadOption(choice.leadMinutes)) {
                        schedule(choice)
                    }
                    .disabled(!choice.isAvailable)
                }

                if activeReminder != nil {
                    Button(BusScheduleStrings.cancelReminder, role: .destructive) {
                        scheduler.cancelActiveReminder()
                    }
                }
            } message: {
                if hasScheduledBus && !hasAvailableChoice {
                    Text(BusScheduleStrings.reminderTooClose)
                }
            }
            .alert(item: $alert) { alert in
                switch alert {
                case .notificationsDenied:
                    return Alert(
                        title: Text(BusScheduleStrings.notificationsOff),
                        message: Text(BusScheduleStrings.notificationPermissionMessage),
                        primaryButton: .default(Text(BusScheduleStrings.openSettings)) {
                            openSettings()
                        },
                        secondaryButton: .cancel()
                    )
                case let .schedulingFailed(message):
                    return Alert(
                        title: Text(BusScheduleStrings.notificationSchedulingFailed),
                        message: Text(message),
                        dismissButton: .default(Text(BusScheduleStrings.done))
                    )
                }
            }
        }
    }

    private func labelText(
        activeReminder: LocalBusReminderScheduler.ActiveReminder?,
        hasScheduledBus: Bool
    ) -> String {
        guard hasScheduledBus else { return BusScheduleStrings.reminderUnavailable }
        guard let activeReminder else { return BusScheduleStrings.remindThisBus }
        return BusScheduleStrings.reminderSet(activeReminder.leadMinutes)
    }

    private func schedule(_ choice: BusReminderChoice) {
        Task {
            do {
                try await scheduler.schedule(choice: choice, location: location, dayType: dayType)
            } catch is CancellationError {
                return
            } catch LocalBusReminderScheduler.SchedulingError.operationInProgress {
                return
            } catch LocalBusReminderScheduler.SchedulingError.notificationsDenied {
                alert = .notificationsDenied
            } catch LocalBusReminderScheduler.SchedulingError.unavailableChoice {
                alert = .schedulingFailed(BusScheduleStrings.reminderTooClose)
            } catch {
                Logger(subsystem: "Jerry-Lu.Bus-Schedule", category: "ReminderUI").error(
                    "Unexpected reminder scheduling failure: \(error.localizedDescription, privacy: .public)"
                )
                alert = .schedulingFailed(BusScheduleStrings.reminderUnavailable)
            }
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

private enum ReminderAlert: Identifiable {
    case notificationsDenied
    case schedulingFailed(String)

    var id: String {
        switch self {
        case .notificationsDenied:
            return "notificationsDenied"
        case let .schedulingFailed(message):
            return "schedulingFailed-\(message)"
        }
    }
}

#Preview {
    BusReminderButton(
        location: .phIINewCampus,
        dayType: .weekday,
        scheduler: LocalBusReminderScheduler(defaults: .standard)
    )
    .padding()
}
