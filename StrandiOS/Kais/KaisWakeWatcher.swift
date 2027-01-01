#if os(iOS)
import SwiftUI
import Combine
import UIKit
import UserNotifications

/// Smart wake window (iOS port of NOOP Android's `SleepWindowWatcher` heuristic).
///
/// NOOP already arms the strap's own alarm at the limit time (`AppModel.applySmartAlarm`) plus a backup
/// phone notification. This adds the window on top: during the last N minutes before the limit it
/// watches live heart rate, and the first time HR climbs `riseBpm` above the lowest reading of the
/// window (a sign you are surfacing from deep sleep) it buzzes the strap early. The limit alarm is left
/// armed as a safety net — it is only cancelled if you tap "Je suis réveillé".
@MainActor
final class KaisWakeWatcher: ObservableObject {
    static let shared = KaisWakeWatcher()

    static let enabledKey = "kais.smartWakeEnabled"
    static let windowKey = "kais.smartWakeWindowMin"

    enum Phase: Equatable {
        case off
        case waiting(windowStart: Date, limit: Date)
        case watching(limit: Date, samples: Int, trough: Int?)
        case fired(at: Date, limit: Date)
        case stopped(limit: Date)
    }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var lastHr: Int?

    // Android defaults.
    private let riseBpm = 6
    private let minSamples = 30
    private let troughCeilingBpm = 90

    private weak var model: AppModel?
    private var bag = Set<AnyCancellable>()
    private var timer: Timer?
    private var watchingLimit: Date?
    private var troughBpm = Int.max
    private var sampleCount = 0
    private var firedFor: Date?
    private var stoppedFor: Date?
    private var reapplyAfter: Date?
    private var weStartedRealtime = false

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }
    var windowMinutes: Int {
        let v = UserDefaults.standard.integer(forKey: Self.windowKey)
        return [15, 30, 45].contains(v) ? v : 30
    }

    func attach(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        model.live.$heartRate
            .receive(on: RunLoop.main)
            .sink { [weak self] hr in self?.onHeartRate(hr) }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.onBackground() }
            .store(in: &bag)
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    /// The next limit (hard deadline) the strap alarm is armed for, or nil when the alarm is off.
    func nextLimit(from now: Date = Date()) -> Date? {
        guard let b = model?.behavior, b.smartAlarmEnabled else { return nil }
        return AppModel.nextSmartAlarmDate(minutes: b.smartAlarmMinutes,
                                           weekdays: b.smartAlarmWeekdays,
                                           overrides: WindDownNudge.perDayWakeOverrides,
                                           from: now)
    }

    /// "I'm awake": cancel this morning's limit alarm (strap + backup notification); it is re-armed for the
    /// next day automatically once the limit time has passed.
    func stopThisMorning() {
        guard let model else { return }
        let limit: Date?
        switch phase {
        case .fired(_, let l): limit = l
        case .watching(let l, _, _): limit = l
        case .waiting(_, let l): limit = l
        default: limit = nextLimit()
        }
        guard let limit else { return }
        model.ble.disableStrapAlarm()
        AppModel.cancelSmartAlarmBackupNotification()
        stoppedFor = limit
        reapplyAfter = limit.addingTimeInterval(60)
        endWatching()
        phase = .stopped(limit: limit)
    }

    /// Manual test from the Réveil screen: one strap buzz now.
    func testBuzz() {
        model?.ble.buzzStrapOnce()
    }

    private func onBackground() {
        // iOS only wakes a backgrounded app for Bluetooth events. Keeping the live HR feed on overnight is
        // what lets the window open on time with the screen locked — so when an alarm is due within the
        // next 10 h, start the feed now.
        guard isEnabled, let limit = nextLimit() else { return }
        let windowStart = limit.addingTimeInterval(-Double(windowMinutes) * 60)
        if windowStart.timeIntervalSinceNow < 10 * 3600 { startRealtimeIfNeeded() }
    }

    private func startRealtimeIfNeeded() {
        guard let model, !weStartedRealtime else { return }
        model.ble.startRealtime()
        weStartedRealtime = true
    }

    private func stopRealtimeIfWeStarted() {
        guard let model, weStartedRealtime else { return }
        weStartedRealtime = false
        model.ble.stopRealtime()
    }

    private func tick(now: Date = Date()) {
        if let r = reapplyAfter, now >= r {
            reapplyAfter = nil
            model?.applySmartAlarm()
        }
        guard isEnabled, let limit = nextLimit(from: now) ?? watchingLimit else {
            if watchingLimit != nil { endWatching() }
            if case .fired = phase { return }
            if case .stopped = phase { return }
            phase = .off
            return
        }
        if let w = watchingLimit, now >= w {
            endWatching()
        }
        if firedFor == limit || stoppedFor == limit { return }
        let windowStart = limit.addingTimeInterval(-Double(windowMinutes) * 60)
        if now >= windowStart && now < limit {
            if watchingLimit != limit {
                watchingLimit = limit
                troughBpm = Int.max
                sampleCount = 0
                startRealtimeIfNeeded()
            }
            phase = .watching(limit: limit, samples: sampleCount, trough: troughBpm == Int.max ? nil : troughBpm)
        } else if now < windowStart {
            if case .fired(let at, _) = phase, now.timeIntervalSince(at) < 3 * 3600 { return }
            if case .stopped = phase, let s = stoppedFor, now < s.addingTimeInterval(3 * 3600) { return }
            phase = .waiting(windowStart: windowStart, limit: limit)
        }
    }

    private func onHeartRate(_ hr: Int?) {
        lastHr = hr
        tick()
        guard let hr, hr > 0, let limit = watchingLimit, firedFor != limit else { return }
        sampleCount += 1
        if hr <= troughCeilingBpm && hr < troughBpm { troughBpm = hr }
        phase = .watching(limit: limit, samples: sampleCount, trough: troughBpm == Int.max ? nil : troughBpm)
        guard sampleCount >= minSamples, troughBpm != Int.max else { return }
        if hr >= troughBpm + riseBpm {
            fire(limit: limit)
        }
    }

    private func fire(limit: Date) {
        firedFor = limit
        let now = Date()
        phase = .fired(at: now, limit: limit)
        // Three strap buzzes a few seconds apart, then a phone notification.
        model?.ble.buzzStrapOnce()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.model?.ble.buzzStrapOnce() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.model?.ble.buzzStrapOnce() }
        let content = UNMutableNotificationContent()
        content.title = "Réveil intelligent"
        content.body = "Tu remontes d'un cycle de sommeil : c'est le bon moment pour te lever."
        content.sound = .default
        let req = UNNotificationRequest(identifier: "kais.smartwake.fired", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
        endWatching()
        phase = .fired(at: now, limit: limit)
    }

    private func endWatching() {
        watchingLimit = nil
        stopRealtimeIfWeStarted()
    }
}
#endif
