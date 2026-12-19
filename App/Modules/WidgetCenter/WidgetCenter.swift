//
//  Widget.swift
//  DOSBTSApp
//

import ActivityKit
import Combine
import Foundation
import WidgetKit

func widgetCenterMiddleware() -> Middleware<DirectState, DirectAction> {
    widgetCenterMiddleware(service: LazyService<ActivityGlucoseService>(initialization: {
        ActivityGlucoseService()
    }))
}

/// Day/night alarm profile snapshot threaded through Live Activity ContentState.
/// Live Activity views compute the active profile at render time using these
/// values, avoiding push churn at the day/night boundary.
struct AlarmProfilePayload {
    let dayAlarmHigh: Int
    let dayAlarmLow: Int
    let nightAlarmHigh: Int
    let nightAlarmLow: Int
    let nightStartHour: Int
    let nightStartMinute: Int
    let nightEndHour: Int
    let nightEndMinute: Int
}

private extension DirectState {
    var liveActivityAlarmProfilePayload: AlarmProfilePayload {
        AlarmProfilePayload(
            dayAlarmHigh: dayAlarmHigh,
            dayAlarmLow: dayAlarmLow,
            nightAlarmHigh: nightAlarmHigh,
            nightAlarmLow: nightAlarmLow,
            nightStartHour: nightStartHour,
            nightStartMinute: nightStartMinute,
            nightEndHour: nightEndHour,
            nightEndMinute: nightEndMinute
        )
    }
}

// Internal (not private), with the service, so the tests can replace it.
func widgetCenterMiddleware(service: LazyService<ActivityGlucoseService>) -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .startup:
            guard state.glucoseLiveActivity else {
                break
            }

            // iOS can launch the app in the background for a reading. A new activity is
            // refused there, so keep the running one; `.active` replaces it when it is due.
            guard !service.value.adoptRunningActivity() else {
                break
            }

            // Pre-upgrade in-flight ContentStates use legacy alarmLow/alarmHigh as
            // a stable day-anchored fallback. We populate those from
            // dayAlarmHigh/dayAlarmLow (NOT the active-profile values) so the
            // legacy path stays predictable and doesn't oscillate at boundaries.
            service.value.start(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)

        case .setGlucoseUnit(unit: _):
            WidgetCenter.shared.reloadAllTimelines()

            guard state.glucoseLiveActivity else {
                break
            }

            guard service.value.isActivated else {
                break
            }

            if service.value.stopRequired {
                service.value.stop()

            } else if service.value.restartRecommended || service.value.startRequired, state.appState == .active {
                service.value.start(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)

            } else if !service.value.startRequired {
                service.value.update(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)
            }

        case .setGlucoseLiveActivity(enabled: let enabled):
            if enabled {
                guard service.value.isActivated else {
                    break
                }

                service.value.start(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)
            } else {
                service.value.stop()
            }

        case .setAppState(appState: let appState):
            guard appState == .active else {
                break
            }
            
            WidgetCenter.shared.reloadAllTimelines()

            guard state.glucoseLiveActivity else {
                break
            }

            guard service.value.isActivated else {
                break
            }

            // Also while the start from launch is still in line: iOS refuses it before the app
            // is in front. This one waits for it and replaces whatever it started.
            if service.value.restartRecommended || service.value.startRequired || service.value.isStarting {
                service.value.start(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)
            }

        case .setConnectionState(connectionState: _):
            guard state.glucoseLiveActivity else {
                break
            }

            guard service.value.isActivated else {
                break
            }

            if service.value.stopRequired {
                service.value.stop()

            } else if service.value.restartRecommended || service.value.startRequired, state.appState == .active {
                service.value.start(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)

            } else if !service.value.startRequired {
                service.value.update(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)
            }

        case _ where action.changesIOBDoses,
             .setIOBDeliveries,
             .setDayAlarmHigh, .setDayAlarmLow,
             .setNightAlarmHigh, .setNightAlarmLow,
             .setNightScheduleStart, .setNightScheduleEnd:
            // IOB: appGroupSharingMiddleware runs first. A changed dose or insulin setting
            // takes the old IOB off the lock screen, and the loaded doses bring back the new.
            //
            // Push the schedule + per-profile thresholds into the in-flight Live
            // Activity ContentState so users see settings changes without waiting
            // for the next sensor tick. Volume setters are intentionally excluded —
            // volume isn't rendered on the lock screen, and slider drags would
            // burn the ActivityKit push budget without user-visible benefit.
            guard state.glucoseLiveActivity, service.value.isActivated, !service.value.startRequired else {
                break
            }
            service.value.update(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)

        case .addSensorGlucose(glucoseValues: _):
            // Home-screen widget reload. Critical that this fires from the
            // middleware (not the view layer) because SwiftUI .onChange
            // handlers don't run when the app is backgrounded, and new
            // sensor readings must refresh the widget on the home screen
            // regardless of scene state.
            WidgetCenter.shared.reloadAllTimelines()

            guard state.glucoseLiveActivity else {
                break
            }

            guard service.value.isActivated else {
                break
            }

            if service.value.stopRequired {
                service.value.stop()

            } else if service.value.restartRecommended || service.value.startRequired, state.appState == .active {
                service.value.start(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)

            } else if !service.value.startRequired {
                service.value.update(alarmLow: state.dayAlarmLow, alarmHigh: state.dayAlarmHigh, sensorState: state.sensor?.state, connectionState: state.connectionState, glucose: state.latestSensorGlucose, glucoseUnit: state.glucoseUnit, profile: state.liveActivityAlarmProfilePayload)
            }

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

/// For a dose logged outside the store (Siri): puts the shared IOB into the running
/// activities and leaves everything else in them as it was.
@MainActor
func refreshLiveActivityIOB() async {
    // After any update under way, or the glucose copied here could replace a newer one.
    let previous = ActivityGlucoseService.lastUpdate
    let update = Task {
        await previous?.value

        for activity in Activity<SensorGlucoseActivityAttributes>.activities {
            await activity.update(activity.content.state.withIOB(UserDefaults.shared.sharedIOBDoses?.iob(at: Date())).activityContent)
        }
    }
    ActivityGlucoseService.lastUpdate = update
    await update.value
}

// MARK: - ActivityGlucoseService

class ActivityGlucoseService {
    /// The end of the line of updates, shared with `refreshLiveActivityIOB`. Main thread only.
    static var lastUpdate: Task<Void, Never>?

    // MARK: Lifecycle

    init() {
        DirectLog.info("Create ActivityGlucoseService")
    }

    // MARK: Internal

    var isActivated: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var isStarting: Bool {
        pendingStarts > 0
    }

    var restartRecommended: Bool {
        if !isStarting, let activityRefresh = activityRestart, Date() > activityRefresh {
            return true
        }

        return false
    }

    var stopRequired: Bool {
        if let activityStop = activityStop, Date() > activityStop {
            return true
        }

        return false
    }

    var startRequired: Bool {
        return activity == nil && !isStarting
    }

    /// Takes over the activity a previous run of the app left on the lock screen.
    func adoptRunningActivity() -> Bool {
        guard let running = Activity<SensorGlucoseActivityAttributes>.activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) else {
            return false
        }

        let status = running.content.state
        activity = running
        activityStart = status.startDate
        activityRestart = status.restartDate ?? Date()
        activityStop = status.stopDate
        return true
    }

    func start(alarmLow: Int, alarmHigh: Int, sensorState: SensorState?, connectionState: SensorConnectionState, glucose: SensorGlucose?, glucoseUnit: GlucoseUnit, profile: AlarmProfilePayload) {
        // In line with the updates, and only once: two starts in a row could each end the
        // old activities and then both request one, leaving one that is never updated.
        pendingStarts += 1
        let previous = Self.lastUpdate
        Self.lastUpdate = Task { @MainActor in
            defer { pendingStarts -= 1 }
            await previous?.value

            let activities = Activity<SensorGlucoseActivityAttributes>.activities
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }

            do {
                activityStart = Date()
                activityRestart = Date() + 5 * 60
                activityStop = Date() + 8 * 60 * 60

                let activityAttributes = SensorGlucoseActivityAttributes()
                let initialContentState = getStatus(alarmLow: alarmLow, alarmHigh: alarmHigh, sensorState: sensorState, connectionState: connectionState, glucose: glucose, glucoseUnit: glucoseUnit, profile: profile)

                activity = try Activity<SensorGlucoseActivityAttributes>.request(
                    attributes: activityAttributes,
                    content: initialContentState.activityContent,
                    pushType: nil
                )
            } catch {
                DirectLog.error("\(error)")

                activityStart = nil
                activityRestart = nil
                activityStop = nil
                activity = nil
            }
        }
    }

    func update(alarmLow: Int, alarmHigh: Int, sensorState: SensorState?, connectionState: SensorConnectionState, glucose: SensorGlucose?, glucoseUnit: GlucoseUnit, profile: AlarmProfilePayload) {
        guard let activity = activity else {
            return
        }

        // In order, and from the values at that time: an update without the IOB must not
        // land after the one that brings it back.
        let previous = Self.lastUpdate
        Self.lastUpdate = Task {
            await previous?.value

            let updatedStatus = getStatus(alarmLow: alarmLow, alarmHigh: alarmHigh, sensorState: sensorState, connectionState: connectionState, glucose: glucose, glucoseUnit: glucoseUnit, profile: profile)
            await activity.update(updatedStatus.activityContent)
        }
    }

    func stop() {
        activityStart = nil
        activityRestart = nil
        activityStop = nil
        activity = nil

        let previous = Self.lastUpdate
        Self.lastUpdate = Task { @MainActor in
            await previous?.value
            // A start that was still in line has set this again.
            activity = nil

            let activities = Activity<SensorGlucoseActivityAttributes>.activities
            for activity in activities {
                await activity.end(ActivityContent(state: getStatus(), staleDate: nil), dismissalPolicy: .immediate)
            }
        }
    }

    // MARK: Private

    private var activity: Activity<SensorGlucoseActivityAttributes>?
    private var pendingStarts = 0
    private var activityStart: Date?
    private var activityRestart: Date?
    private var activityStop: Date?

    private func getStatus() -> SensorGlucoseActivityAttributes.GlucoseStatus {
        return SensorGlucoseActivityAttributes.GlucoseStatus(alarmLow: 0, alarmHigh: 0)
    }

    private func getStatus(alarmLow: Int, alarmHigh: Int, sensorState: SensorState?, connectionState: SensorConnectionState, glucose: SensorGlucose?, glucoseUnit: GlucoseUnit, profile: AlarmProfilePayload) -> SensorGlucoseActivityAttributes.GlucoseStatus {
        return SensorGlucoseActivityAttributes.GlucoseStatus(
            alarmLow: alarmLow,
            alarmHigh: alarmHigh,
            sensorState: sensorState,
            connectionState: connectionState,
            glucose: glucose,
            glucoseUnit: glucoseUnit,
            iob: UserDefaults.shared.sharedIOBDoses?.iob(at: Date()),
            sparkline: UserDefaults.shared.sharedGlucoseSparkline,
            startDate: activityStart,
            restartDate: activityRestart,
            stopDate: activityStop,
            nightStartHour: profile.nightStartHour,
            nightStartMinute: profile.nightStartMinute,
            nightEndHour: profile.nightEndHour,
            nightEndMinute: profile.nightEndMinute,
            dayAlarmHigh: profile.dayAlarmHigh,
            dayAlarmLow: profile.dayAlarmLow,
            nightAlarmHigh: profile.nightAlarmHigh,
            nightAlarmLow: profile.nightAlarmLow
        )
    }
}
