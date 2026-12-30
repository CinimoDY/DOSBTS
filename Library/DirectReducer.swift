//
//  DefaultAppReducer.swift
//  DOSBTS
//

import Combine
import Foundation
import UIKit

// MARK: - directReducer

func directReducer(state: inout DirectState, action: DirectAction) {
    if !Thread.isMainThread {
        DirectLog.error("Reducer is not used in main thread, action: \(action), queue: \(OperationQueue.current?.underlyingQueue?.label ?? "None")")
    }
    
    switch action {
    case .addCalibration(bloodGlucoseValue: let bloodGlucoseValue):
        // Not `sensorGlucoseValues`: that is another day's list while one is selected. Not
        // `latestSensorGlucose` either: it can be days old, or a reading that was deleted.
        guard let latestGlucoseValue = state.recentSensorGlucose.last?.rawGlucoseValue else {
            DirectLog.info("Guard: no recent sensor glucose to calibrate with")
            break
        }
        
        state.customCalibration.append(CustomCalibration(x: Double(latestGlucoseValue), y: Double(bloodGlucoseValue)))
        
    case .addBloodGlucose(glucoseValues: let glucoseValues):
        // An entry can be backdated: the latest is the one measured last.
        state.latestBloodGlucose = (glucoseValues + [state.latestBloodGlucose].compactMap { $0 })
            .max { $0.timestamp < $1.timestamp }

    case .deleteBloodGlucose(glucose: let glucose):
        // The store then looks up the one before it.
        if state.latestBloodGlucose?.id == glucose.id {
            state.latestBloodGlucose = nil
        }

    case .setLatestBloodGlucose(glucose: let glucose):
        state.latestBloodGlucose = glucose
        
    case .addInsulinDelivery(insulinDeliveryValues: let insulinDeliveryValues):
        // Most-recent by starts, not array position: a batch commit (DMNC-1413)
        // can contain a backdated entry appended after a current one, and
        // "latest" must mean latest in time, not last staged.
        state.latestInsulinDelivery = insulinDeliveryValues.max(by: { $0.starts < $1.starts })
        // Optimistic append — the marker shows on the chart immediately.
        // The middleware-triggered .loadInsulinDeliveryValues round-trip
        // will subsequently replace this with the canonical DB state.
        state.insulinDeliveryValues.append(contentsOf: insulinDeliveryValues)
        if state.selectedDate == nil {
            let bolusModel = ExponentialInsulinModel.bolus(preset: state.bolusInsulinPreset)
            let basalModel = ExponentialInsulinModel.basal(diaMinutes: state.basalDIAMinutes)
            state.risingDoseIDs = Set(insulinDeliveryValues.filter {
                computeIOB(deliveries: [$0], bolusModel: bolusModel, basalModel: basalModel, at: max(Date(), $0.starts)).total > 0
            }.map(\.id))
        }

    case .addMealEntry(mealEntryValues: let mealEntryValues):
        // Optimistic append — same rationale as .addInsulinDelivery above.
        state.mealEntryValues.append(contentsOf: mealEntryValues)
        // Not for imports, nor for an old meal that UNDO brings back.
        if let meal = mealEntryValues.last, !meal.isImported,
           CarbAbsorption.remaining(of: [meal].carbPortions, at: Date()) > 0 {
            state.droppingMealID = meal.id
        }

    case .addSensorGlucose(glucoseValues: let glucoseValues):
        state.recentSensorGlucose = RecentGlucose.adding(glucoseValues, to: state.recentSensorGlucose, now: Date())
        // What every arrow shows, so it can't contradict the dashed line and the predictive alarm.
        state.latestSensorGlucose = glucoseValues.last?.populateChange(recent: state.recentSensorGlucose)
        state.connectionError = nil
        state.connectionErrorTimestamp = nil
        // The same margin ends the predictive low, so hovering at the threshold is one low.
        if let glucose = glucoseValues.last, glucose.glucoseValue >= state.alarmLow + predictiveLowClearMargin {
            state.treatmentPromptedForLow = false
        }
        // If the clock was set back, the mute must still end within one wait from now.
        if state.treatmentCycleActive, let expiry = state.treatmentCycleCountdownExpiry {
            let latestExpiry = treatmentRecheckExpiry(eatenAt: nil, now: Date(), waitMinutes: state.hypoTreatmentWaitMinutes)
            if expiry > latestExpiry {
                state.treatmentCycleCountdownExpiry = latestExpiry
                state.treatmentCycleSnoozeUntil = latestExpiry
            }
        }
        
    case .addSensorError(errorValues: let errorValues):
        state.latestSensorError = errorValues.last
        
    case .clearCalibrations:
        state.customCalibration = []
        
    case .clearBloodGlucoseValues:
        state.latestBloodGlucose = nil
        
    case .clearSensorGlucoseValues:
        state.latestSensorGlucose = nil
        state.recentSensorGlucose = []

    case .deleteSensorGlucose(glucose: let glucose):
        state.recentSensorGlucose.removeAll { $0.id == glucose.id }
        
    case .clearSensorErrorValues:
        state.latestSensorError = nil
        
    case .registerConnectionInfo(infos: let infos):
        state.connectionInfos.append(contentsOf: infos)
        
    case .deleteCalibration(calibration: let calibration):
        state.customCalibration = state.customCalibration.filter { item in
            item.id != calibration.id
        }
        
    case .resetSensor:
        // Bubble sends this for a single failed read, so the calibrations stay until
        // `.setSensor` shows whether it is still the same sensor.
        if let sensor = state.sensor {
            state.calibratedSensorSerial = sensor.serial
            if sensor.serial == nil {
                state.customCalibration = []
            }
        }
        state.sensor = nil
        state.connectionError = nil
        state.connectionErrorTimestamp = nil
        
    case .resetError:
        state.connectionError = nil
        state.connectionErrorTimestamp = nil
        
    case .selectCalendarTarget(id: let id):
        state.selectedCalendarTarget = id
        
    case .selectConnection(id: let id, connection: let connection):
        if id != state.selectedConnectionID || state.selectedConnection == nil {
            state.selectedConnectionID = id
            state.selectedConnection = connection
            
            if let sensor = state.sensor {
                state.selectedConfiguration = connection.getConfiguration(sensor: sensor)
            }
        }
        
    case .selectConnectionID(id: _):
        state.isConnectionPaired = false
        state.sensor = nil
        state.transmitter = nil
        state.selectedConfiguration = []
        state.customCalibration = []
        state.calibratedSensorSerial = nil
        state.connectionError = nil
        state.connectionErrorTimestamp = nil
        
    case .selectView(viewTag: let viewTag):
        state.selectedView = viewTag
        
    case .setDayAlarmHigh(value: let value):
        state.dayAlarmHigh = value

    case .setDayAlarmLow(value: let value):
        state.dayAlarmLow = value

    case .setDayAlarmVolume(value: let value):
        state.dayAlarmVolume = value

    case .setNightAlarmHigh(value: let value):
        state.nightAlarmHigh = value

    case .setNightAlarmLow(value: let value):
        state.nightAlarmLow = value

    case .setNightAlarmVolume(value: let value):
        state.nightAlarmVolume = value

    case .setNightScheduleStart(hour: let hour, minute: let minute):
        state.nightStartHour = hour
        state.nightStartMinute = minute

    case .setNightScheduleEnd(hour: let hour, minute: let minute):
        state.nightEndHour = hour
        state.nightEndMinute = minute
        
    case .setAlarmSnoozeUntil(untilDate: let untilDate, autosnooze: let autosnooze):
        if let untilDate = untilDate {
            // Counted from the reading the user saw, or a 5-minute sensor would skip one more.
            let quietFrom = autosnooze ? Date() : min(Date(), state.latestSensorGlucose?.timestamp ?? Date())
            state.criticalLowQuietUntil = min(untilDate, quietFrom.addingTimeInterval(criticalLowRepeatInterval))

            // A very low reading broke through a longer snooze, which stays for milder lows.
            if autosnooze, let current = state.alarmSnoozeUntil, current > untilDate,
               let glucose = state.latestSensorGlucose,
               state.isSnoozed(alarm: state.isAlarm(glucoseValue: glucose.glucoseValue)) {
                break
            }

            state.alarmSnoozeUntil = untilDate
            
            if let glucose = state.latestSensorGlucose {
                let alarm = state.isAlarm(glucoseValue: glucose.glucoseValue)
                
                if alarm != .none {
                    state.alarmSnoozeKind = alarm
                }
            }
            
            if !autosnooze {
                DirectNotifications.shared.stopSound()
            }
        } else {
            state.alarmSnoozeUntil = nil
            state.alarmSnoozeKind = nil
            state.criticalLowQuietUntil = nil
        }

    case .setAppleCalendarExport(enabled: let enabled):
        state.appleCalendarExport = enabled
        
    case .setAppleHealthExport(enabled: let enabled):
        state.appleHealthExport = enabled

    case .setAppleHealthImport(enabled: let enabled):
        state.appleHealthImport = enabled
        
    case .setAppState(appState: let appState):
        state.appState = appState
        // Hours later it would look like a new meal.
        if appState != .active {
            state.droppingMealID = nil
            state.risingDoseIDs = []
        }
        
    case .setBellmanConnectionState(connectionState: let connectionState):
        state.bellmanConnectionState = connectionState
        
    case .setBellmanNotification(enabled: let enabled):
        state.bellmanAlarm = enabled
           
    case .setChartShowLines(enabled: let enabled):
        state.chartShowLines = enabled
        
    case .setChartZoomLevel(level: let level):
        state.chartZoomLevel = level
        
    case .setConnectionAlarmSound(sound: let sound):
        state.connectionAlarmSound = sound
        
    case .setIgnoreMute(enabled: let enabled):
        state.ignoreMute = enabled
        
    case .setConnectionError(errorMessage: let errorMessage, errorTimestamp: let errorTimestamp):
        state.connectionError = errorMessage
        state.connectionErrorTimestamp = errorTimestamp
        
    case .setConnectionPaired(isPaired: let isPaired):
        state.isConnectionPaired = isPaired
        
    case .setConnectionPeripheralUUID(peripheralUUID: let peripheralUUID):
        state.connectionPeripheralUUID = peripheralUUID
        
    case .setConnectionState(connectionState: let connectionState):
        state.connectionState = connectionState

        if resetableStates.contains(connectionState) {
            state.connectionError = nil
            state.connectionErrorTimestamp = nil
        }
        
    case .setExpiringAlarmSound(sound: let sound):
        state.expiringAlarmSound = sound
               
    case .setNormalGlucoseNotification(enabled: let enabled):
        state.normalGlucoseNotification = enabled
        
    case .setAlarmGlucoseNotification(enabled: let enabled):
        state.alarmGlucoseNotification = enabled
        
    case .setGlucoseLiveActivity(enabled: let enabled):
        state.glucoseLiveActivity = enabled
        
    case .setGlucoseUnit(unit: let unit):
        state.glucoseUnit = unit

    case .setBloodGlucoseValues(glucoseValues: let glucoseValues):
        state.bloodGlucoseValues = glucoseValues
        
    case .setInsulinDeliveryValues(insulinDeliveryValues: let insulinDeliveryValues):
        state.insulinDeliveryValues = insulinDeliveryValues

    case .setExerciseEntryValues(exerciseEntryValues: let exerciseEntryValues):
        state.exerciseEntryValues = exerciseEntryValues

    case .setHeartRateSeries(heartRateSeries: let heartRateSeries):
        state.heartRateSeries = heartRateSeries

    case .setHealthImportExcludedSources(excludedSources: let excludedSources):
        state.healthImportExcludedSources = excludedSources

    case .setFavoriteFoodValues(favoriteFoodValues: let favoriteFoodValues):
        state.favoriteFoodValues = favoriteFoodValues

    case .setPersonalFoods(personalFoods: let personalFoods):
        state.personalFoodValues = personalFoods

    case .setScoredPersonalFoods(scoredPersonalFoods: let scoredPersonalFoods):
        state.scoredPersonalFoodValues = scoredPersonalFoods

    case .setRecentFoodCorrections(recentFoodCorrections: let recentFoodCorrections):
        state.recentFoodCorrections = recentFoodCorrections

    case .setServingPresets(servingPresets: let servingPresets):
        state.servingPresets = servingPresets

    case .setRecentMealEntries(recentMealEntries: let recentMealEntries):
        state.recentMealEntries = recentMealEntries

    case .setFoodsAroundNow(foods: let foods):
        state.foodsAroundNow = foods

    case .setFoodEntryRequest(request: let request):
        state.foodEntryRequest = request

    case .setMealEntryValues(mealEntryValues: let mealEntryValues):
        state.mealEntryValues = mealEntryValues

    case .setJournalNoteValues(journalNoteValues: let journalNoteValues):
        state.journalNoteValues = journalNoteValues

    case .setSensorGlucoseValues(glucoseValues: let glucoseValues):
        state.sensorGlucoseValues = glucoseValues
        state.recentSensorGlucose = RecentGlucose.merging(loaded: glucoseValues, into: state.recentSensorGlucose, now: Date())
        // After a background relaunch the first reading came without the ones before it.
        if let newest = state.recentSensorGlucose.last, newest.id == state.latestSensorGlucose?.id {
            state.latestSensorGlucose = newest.populateChange(recent: state.recentSensorGlucose)
        }
        
        #if targetEnvironment(simulator)
        if state.latestSensorGlucose == nil {
            state.latestSensorGlucose = glucoseValues.last
        }
        #endif
        
    case .setSensorErrorValues(errorValues: let errorValues):
        state.sensorErrorValues = errorValues
        
    case .setHighGlucoseAlarmSound(sound: let sound):
        state.highGlucoseAlarmSound = sound

    case .setLowGlucoseAlarmSound(sound: let sound):
        state.lowGlucoseAlarmSound = sound

    case .setNightscoutSecret(apiSecret: let apiSecret):
        state.nightscoutApiSecret = apiSecret

    case .setNightscoutUpload(enabled: let enabled):
        state.nightscoutUpload = enabled
        
    case .setNightscoutURL(url: let url):
        state.nightscoutURL = url
        
    case .setPreventScreenLock(enabled: let enabled):
        state.preventScreenLock = enabled

    case .setReadGlucose(enabled: let enabled):
        state.readGlucose = enabled
        
    case .setMinSelectedDate(minSelectedDate: let minSelectedDate):
        state.minSelectedDate = min(minSelectedDate, state.minSelectedDate)
        
    case .setSelectedDate(selectedDate: let date):
        if let date = date, date < Date().startOfDay {
            state.selectedDate = date
        } else {
            state.selectedDate = nil
        }
        
    case .setSensor(sensor: let sensor, keepDevice: let keepDevice):
        if let sensorSerial = state.sensor?.serial, sensorSerial != sensor.serial {
            state.customCalibration = []
            
            if !keepDevice {
                state.connectionPeripheralUUID = nil
            }
        } else if state.sensor == nil, let calibratedSerial = state.calibratedSensorSerial, calibratedSerial != sensor.serial {
            state.customCalibration = []
        }
        state.calibratedSensorSerial = nil
        
        state.sensor = sensor
        state.connectionError = nil
        state.connectionErrorTimestamp = nil
        
        if let selectedConnection = state.selectedConnection {
            state.selectedConfiguration = selectedConnection.getConfiguration(sensor: sensor)
        }
        
    case .setSensorInterval(interval: let interval):
        state.sensorInterval = interval

    case .setSensorState(sensorAge: let sensorAge, sensorState: let sensorState):
        guard state.sensor != nil else {
            DirectLog.info("Guard: state.sensor is nil")
            break
        }
        
        state.sensor!.age = sensorAge
        
        if let sensorState = sensorState {
            state.sensor!.state = sensorState
        }
        
        if state.sensor!.startTimestamp == nil, sensorAge > state.sensor!.warmupTime {
            state.sensor!.startTimestamp = Date().toRounded(on: 1, .minute) - Double(sensorAge * 60)
        }
        
        state.connectionError = nil
        state.connectionErrorTimestamp = nil
        
        
    case .setGlucoseStatistics(statistics: let statistics):
        state.glucoseStatistics = statistics

    case .setTransmitter(transmitter: let transmitter):
        state.transmitter = transmitter
        
    case .setStatisticsDays(days: let days):
        state.statisticsDays = days

    case .exportToUnknown:
        state.appIsBusy = true

    case .exportToTidepool:
        state.appIsBusy = true
        
    case .exportToGlooko:
        state.appIsBusy = true

    case .generateClinicReport:
        state.appIsBusy = true

    case .sendFile(fileURL: _):
        state.appIsBusy = false
        
    case .setAppIsBusy(isBusy: let isBusy):
        state.appIsBusy = isBusy
        
    case .setShowSmoothedGlucose(enabled: let enabled):
        state.showSmoothedGlucose = enabled
        
    case .setShowInsulinInput(enabled: let enabled):
        state.showInsulinInput = enabled

    case .setShowBloodGlucoseInput(enabled: let enabled):
        state.showBloodGlucoseInput = enabled

    case .setShowScanlines(enabled: let enabled):
        state.showScanlines = enabled

    case .setAIConsentFoodPhoto(enabled: let enabled):
        state.aiConsentFoodPhoto = enabled

    case .setHasSeenBGRelocationHint(seen: let seen):
        state.hasSeenBGRelocationHint = seen

    case .incrementAppOpenCount:
        state.appOpenCount += 1
        if state.appOpenCountFirstRecordedAt == nil {
            state.appOpenCountFirstRecordedAt = Date()
        }

    case .validateClaudeAPIKey:
        state.claudeAPIKeyError = nil

    case .setClaudeAPIKeyValid(isValid: let isValid, error: let error):
        state.claudeAPIKeyValid = isValid
        state.claudeAPIKeyError = error

    case .analyzeFood, .analyzeFoodText, .analyzeFoodBarcode:
        state.foodAnalysisRequestID = UUID()
        state.foodAnalysisError = nil

    case .receiveFoodAnalysis(requestID: let requestID, answer: let answer):
        guard let requestID, requestID == state.foodAnalysisRequestID else { break }
        state.foodAnalysisRequestID = nil
        state.foodAnalysisLoading = false
        switch answer {
        case .estimate(let estimate):
            state.foodAnalysisResult = estimate
            state.foodAnalysisError = nil
        case .failure(let error):
            state.foodAnalysisError = error
        }

    case .setFoodAnalysisResult(result: let result):
        state.foodAnalysisRequestID = nil
        state.foodAnalysisResult = result
        state.foodAnalysisLoading = false
        state.foodAnalysisError = nil

    case .setFoodAnalysisError(error: let error):
        state.foodAnalysisError = error
        state.foodAnalysisLoading = false

    case .setFoodAnalysisLoading(isLoading: let isLoading):
        state.foodAnalysisLoading = isLoading
        state.foodAnalysisRequestID = nil
        if isLoading {
            state.foodAnalysisResult = nil
            state.foodAnalysisError = nil
        }

    case .setThumbCalibration(widthMM: let widthMM):
        state.thumbCalibrationMM = widthMM

    // MARK: Treatment Cycle
    case .showTreatmentPrompt(alarmFiredAt: let alarmFiredAt):
        state.showTreatmentPrompt = true
        state.alarmFiredAt = alarmFiredAt
        // A Trending Low prompt comes before the low and doesn't count for it.
        if state.isLatestReadingLow {
            state.treatmentPromptedForLow = true
        }

    case .setShowTreatmentPrompt(show: let show):
        state.showTreatmentPrompt = show

    case .clearStaleTreatmentPrompt:
        state.showTreatmentPrompt = false
        // The low it was about is over (or was never seen), so the next one prompts again.
        state.treatmentPromptedForLow = false
        // alarmFiredAt anchors the TreatmentEvent of an active cycle — keep it.
        if !state.treatmentCycleActive {
            state.alarmFiredAt = nil
        }

    case .logHypoTreatment(favorite: _, alarmFiredAt: _, overrideTimestamp: let overrideTimestamp, mealEntryId: _):
        // While a cycle is active the wait counts from the food eaten last: an earlier
        // one added afterwards must not cut the later food's wait short.
        let now = Date()
        let eatenAt = min(overrideTimestamp ?? now, now)
        let runningSince = state.treatmentCycleActive ? state.treatmentLoggedAt : nil
        state.treatmentLoggedAt = max(eatenAt, runningSince ?? eatenAt)
        state.showTreatmentPrompt = false
        // From here the recheck asks, also when the treatment came before the low.
        state.treatmentPromptedForLow = true
        state.recheckDispatched = false
        // Clear stale countdown expiry to prevent race: next addSensorGlucose arriving before
        // startTreatmentCycle could see the old (expired) expiry and fire a premature recheck.
        state.treatmentCycleCountdownExpiry = nil

    case .startTreatmentCycle:
        state.treatmentCycleActive = true
        state.recheckDispatched = false
        // treatmentLoggedAt was set by .logHypoTreatment: the time the user last ate.
        state.treatmentCycleCountdownExpiry = treatmentRecheckExpiry(
            eatenAt: state.treatmentLoggedAt,
            now: Date(),
            waitMinutes: state.hypoTreatmentWaitMinutes
        )
        state.treatmentCycleSnoozeUntil = state.treatmentCycleCountdownExpiry

    case .resumeTreatmentCycle(loggedAt: let loggedAt, expiry: let expiry):
        state.treatmentCycleActive = true
        state.recheckDispatched = false
        state.treatmentLoggedAt = loggedAt
        state.treatmentCycleCountdownExpiry = expiry
        state.treatmentCycleSnoozeUntil = expiry

    case .endTreatmentCycle:
        if !state.isLatestReadingLow {
            state.treatmentPromptedForLow = false
        }
        state.treatmentCycleActive = false
        state.alarmFiredAt = nil
        state.treatmentLoggedAt = nil
        state.treatmentCycleCountdownExpiry = nil
        state.treatmentCycleSnoozeUntil = nil
        state.recheckDispatched = false

    case .dismissTreatmentCycle:
        if !state.isLatestReadingLow {
            state.treatmentPromptedForLow = false
        }
        state.treatmentCycleActive = false
        state.showTreatmentPrompt = false
        state.alarmFiredAt = nil
        state.treatmentLoggedAt = nil
        state.treatmentCycleCountdownExpiry = nil
        state.treatmentCycleSnoozeUntil = nil
        state.recheckDispatched = false

    case .treatmentCycleRecovered(glucoseValue: _):
        state.treatmentPromptedForLow = false
        state.recheckDispatched = true

    case .treatmentCycleStillLow(glucoseValue: _):
        // Recheck sheet is the sole surface for a still-low recheck
        // (DMNC-1560); setting showTreatmentPrompt here left a flag that
        // resurfaced as a stale "LOW GLUCOSE DETECTED" prompt after recovery.
        state.recheckDispatched = true

    case .setHypoTreatmentWaitMinutes(minutes: let minutes):
        state.hypoTreatmentWaitMinutes = minutes

    // MARK: Predictive Low Alarm
    case .setShowPredictiveLowAlarm(enabled: let enabled):
        state.showPredictiveLowAlarm = enabled

    case .setPredictiveLowAlarmFired(fired: let fired):
        state.predictiveLowAlarmFired = fired

    // MARK: Missed-Bolus Nudge (DMNC-1300)
    case .setShowMissedBolusNudge(enabled: let enabled):
        state.showMissedBolusNudge = enabled

    // MARK: Celebrations (DMNC-772)
    case .setShowCelebrations(enabled: let enabled):
        state.showCelebrations = enabled

    case .tightControlStreakCelebrated(streakStart: let streakStart, deferred: let deferred):
        state.tightControlStreakCount += 1
        state.tightControlLastCelebratedStreakStart = streakStart
        if deferred {
            state.tightControlPendingCelebrationCount += 1
        }

    case .setTightControlLastCelebratedStreakStart(start: let start):
        state.tightControlLastCelebratedStreakStart = start

    case .clearTightControlPendingCelebrations:
        state.tightControlPendingCelebrationCount = 0

    case .presentTightControlCelebration(celebration: let celebration):
        state.tightControlCelebration = celebration

    case .clearTightControlCelebration:
        state.tightControlCelebration = nil

    // MARK: View State Persistence (DMNC-1293)
    case .setSelectedReportType(reportType: let reportType):
        // Seen again later, a meal logged on another report would drop in as if it were new.
        state.droppingMealID = nil
        state.risingDoseIDs = []

        // The Chart Lab gate is the single authority: a lab tab can never be
        // selected while the lab is off, whichever surface dispatches it
        // (P1-P5 add dispatch sites).
        state.selectedReportType = (reportType.isLab && !state.showChartLab) ? .glucose : reportType

    // MARK: What's New / changelog (DMNC-1147)
    case .setLastSeenBuild(build: let build):
        state.lastSeenBuild = build

    case .setSettingsCategory(category: let category):
        state.selectedSettingsCategory = category

    // MARK: Heart Rate Overlay (DMNC-848)
    case .setShowHeartRateOverlay(enabled: let enabled):
        state.showHeartRateOverlay = enabled

    // MARK: Chart Lab (DMNC-1500)
    case .setShowChartLab(enabled: let enabled):
        state.showChartLab = enabled
        // Turning the lab off must not strand a persisted lab selection —
        // the row would hide the tab the chart is still rendering.
        if !enabled, state.selectedReportType.isLab {
            state.selectedReportType = .glucose
        }

    // MARK: Meal sweep (DMNC-1503)
    case .setLabSweeps(evidence: let evidence):
        state.labSweeps = evidence

    // MARK: Marker Lane Position (DMNC-848 D7)
    case .setMarkerLanePosition(position: let position):
        state.markerLanePosition = position

    // MARK: IOB
    case .setBolusInsulinPreset(preset: let preset):
        state.bolusInsulinPreset = preset

    case .setBasalDIAMinutes(minutes: let minutes):
        state.basalDIAMinutes = minutes

    case .setShowSplitIOB(enabled: let enabled):
        state.showSplitIOB = enabled

    case .setIOBDeliveries(deliveries: let deliveries):
        state.iobDeliveries = deliveries

    // MARK: Food History Search (DMNC-1484)
    case .setMealHistoryResults(results: let results):
        state.mealHistoryResults = results

    // MARK: Food and sleep on the chart (DMNC-1888)
    case .setMealLeadIn(meals: let meals):
        state.mealLeadIn = meals

    case .setSleepSpans(spans: let spans, selectedDate: let selectedDate):
        guard selectedDate == state.selectedDate else { break }
        state.sleepSpans = spans

    case .mealDropPlayed:
        state.droppingMealID = nil

    case .doseRisePlayed:
        state.risingDoseIDs = []

    // MARK: Staging plate item replace (DMNC-1561)
    case .setPlateItemSearchResults(results: let results):
        state.plateItemSearchResults = results

    case .analyzeFoodItem(itemID: let itemID, query: _):
        state.foodItemAnalysisLoadingItemID = itemID
        state.foodItemAnalysisResult = nil
        state.foodItemAnalysisError = nil

    // Only the row that is waiting may receive an answer — same key-echo rule
    // as the search path: a late answer for a row the user has since closed,
    // reset or re-asked about is dropped, never merged.
    case .setFoodItemAnalysisResult(itemID: let itemID, estimate: let estimate):
        guard itemID == state.foodItemAnalysisLoadingItemID else { break }
        state.foodItemAnalysisResult = FoodItemAnalysisResult(itemID: itemID, estimate: estimate)
        state.foodItemAnalysisError = nil
        state.foodItemAnalysisLoadingItemID = nil

    case .setFoodItemAnalysisError(itemID: let itemID, error: let error):
        guard itemID == state.foodItemAnalysisLoadingItemID else { break }
        state.foodItemAnalysisError = FoodItemAnalysisError(itemID: itemID, message: error)
        state.foodItemAnalysisLoadingItemID = nil

    case .resetFoodItemAnalysis:
        state.foodItemAnalysisLoadingItemID = nil
        state.foodItemAnalysisResult = nil
        state.foodItemAnalysisError = nil

    // MARK: Chart Lab window (DMNC-1506)
    case .loadLabWindow(interval: let interval, streams: _):
        state.labWindowRequest = interval

    case .setLabWindow(snapshot: let snapshot):
        // Drop a snapshot the user has already paged away from. Nothing cancels
        // an in-flight load, and the two HealthKit reads are concurrent, so
        // pressing `<` twice quickly can land night N-1 AFTER night N-2 — which
        // would draw N-1's hours under N-2's pager date, with nothing left to
        // reload it. A nil snapshot always lands: that is an explicit clear.
        if let snapshot, let request = state.labWindowRequest, snapshot.interval != request {
            break
        }
        state.labWindow = snapshot

    // MARK: Hypo Recap
    case .setHypoLows(lows: let lows):
        state.hypoLows = lows

    // MARK: Ratio Lab
    case .setRatioEvidence(evidence: let evidence):
        state.ratioEvidence = evidence

    case .setConfirmedICR(icr: let icr):
        state.confirmedICR = icr

    // MARK: Usual range band
    case .setShowUsualRange(enabled: let enabled):
        state.showUsualRange = enabled
        if !enabled {
            state.usualRange = nil
        }

    case .setUsualRange(evidence: let evidence):
        // A read that was still running when the band was switched off.
        guard state.showUsualRange else { break }
        state.usualRange = evidence

    // MARK: Daily Digest
    case .loadDailyDigest(date: let date):
        state.dailyDigestDate = date
        // The day already on screen is refreshed in place.
        state.dailyDigestLoading = state.currentDailyDigest?.isFor(date) != true

    case .setDailyDigest(digest: let digest):
        if let digest, let requested = state.dailyDigestDate, !digest.isFor(requested) { break }
        let previous = state.currentDailyDigest
        state.currentDailyDigest = digest
        // An insight that arrived while this count was running is paid for: keep it.
        if let digest, digest.aiInsight == nil,
           let previous, previous.isFor(digest.date),
           let generatedAt = previous.generatedAt, Date().timeIntervalSince(generatedAt) < 60 {
            state.currentDailyDigest?.aiInsight = previous.aiInsight
            state.currentDailyDigest?.generatedAt = generatedAt
        }
        state.dailyDigestLoading = false

    case .setDailyDigestError:
        state.dailyDigestLoading = false

    case .generateDailyDigestInsight:
        state.dailyDigestInsightLoading = true

    case .setDailyDigestInsight(date: let date, insight: let insight):
        state.dailyDigestInsightLoading = false
        if state.currentDailyDigest?.isFor(date) == true {
            state.currentDailyDigest?.aiInsight = insight
            state.currentDailyDigest?.generatedAt = Date()
        }

    case .setDailyDigestInsightError:
        state.dailyDigestInsightLoading = false

    case .setDailyDigestEvents(date: let date, events: let events):
        if state.currentDailyDigest?.isFor(date) == true {
            state.dailyDigestEvents = events
        }

    case .setDigestFood(food: let food, events: let events):
        state.digestFood = food
        if let events {
            state.dailyDigestEvents = events
        }

    case .setAIConsentDailyDigestV2(enabled: let enabled):
        state.aiConsentDailyDigestV2 = enabled

    case .setDailyDigestReminderTime(hour: let hour, minute: let minute):
        state.dailyDigestReminderHour = hour
        state.dailyDigestReminderMinute = minute

    // MARK: Update + Delete Actions — optimistic in-memory mutation so chart
    // markers and entry rows refresh in the same runloop tick as the dispatch.
    // The middleware-triggered .load*Values round-trip will subsequently
    // re-sync from GRDB (defensive) but the UI no longer waits on the
    // write+read latency for the marker to appear / update / disappear (DMNC-905).
    case .updateMealEntry(mealEntry: let updated):
        if let idx = state.mealEntryValues.firstIndex(where: { $0.id == updated.id }) {
            state.mealEntryValues[idx] = updated
        } else {
            state.mealEntryValues.append(updated)
        }

    case .updateInsulinDelivery(insulinDelivery: let updated):
        if let idx = state.insulinDeliveryValues.firstIndex(where: { $0.id == updated.id }) {
            state.insulinDeliveryValues[idx] = updated
        } else {
            state.insulinDeliveryValues.append(updated)
        }

    case .deleteMealEntry(mealEntry: let toDelete):
        state.mealEntryValues.removeAll(where: { $0.id == toDelete.id })

    case .deleteInsulinDelivery(insulinDelivery: let toDelete):
        state.insulinDeliveryValues.removeAll(where: { $0.id == toDelete.id })

    default:
        break
    }

    if let alarmSnoozeUntil = state.alarmSnoozeUntil, Date() > alarmSnoozeUntil {
        state.alarmSnoozeUntil = nil
        state.alarmSnoozeKind = nil
    }
}

// MARK: - private

private var resetableStates: Set<SensorConnectionState> = [.connected, .powerOff, .scanning]
private var disconnectedStates: Set<SensorConnectionState> = [.disconnected, .scanning]

private extension DirectState {
    var isLatestReadingLow: Bool {
        latestSensorGlucose.map { $0.glucoseValue < alarmLow } ?? false
    }
}
