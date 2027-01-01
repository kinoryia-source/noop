#if os(iOS)
import SwiftUI
import WhoopStore

// Read-only helpers that turn NOOP's existing Repository data into what the Kaïs screens draw.
// Nothing here computes a new score or writes anything back.

struct KaisStageSeg: Identifiable {
    let id = UUID()
    let start: Date
    let end: Date
    /// "wake" | "light" | "deep" | "rem"
    let stage: String
}

struct KaisNight {
    let day: String
    let inBed: Date
    let wake: Date
    let segments: [KaisStageSeg]
    let efficiencyPct: Double?
    let restingHr: Int?
    let avgHrv: Double?

    var asleepOnset: Date? { segments.first(where: { $0.stage != "wake" })?.start }

    func minutes(_ stage: String) -> Double {
        segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
    }
    var asleepMinutes: Double { minutes("light") + minutes("deep") + minutes("rem") }
}

enum KaisStage {
    static func color(_ s: String) -> Color {
        switch s {
        case "deep": return KaisColor.lavender
        case "rem": return KaisColor.teal
        case "light": return KaisColor.blue
        default: return KaisColor.orange
        }
    }
    static func name(_ s: String) -> String {
        switch s {
        case "deep": return "Profond"
        case "rem": return "Paradoxal"
        case "light": return "Léger"
        default: return "Éveillé"
        }
    }
    /// Hypnogram row (0 = top).
    static func row(_ s: String) -> Int {
        switch s {
        case "wake": return 0
        case "rem": return 1
        case "light": return 2
        default: return 3
        }
    }
}

@MainActor
enum KaisData {
    static func efficiencyPct(_ e: Double?) -> Double? {
        guard let e, e.isFinite, e > 0 else { return nil }
        return e > 1.5 ? e : e * 100
    }

    /// Decode NOOP's computed stage timeline: [{"start":epoch,"end":epoch,"stage":"wake|light|deep|rem"}].
    static func segments(_ json: String?, sessionStart: Int) -> [KaisStageSeg] {
        guard let json, let data = json.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        var out: [KaisStageSeg] = []
        for seg in arr {
            guard let rawStart = (seg["start"] as? NSNumber)?.intValue,
                  let end = (seg["end"] as? NSNumber)?.intValue,
                  let name = seg["stage"] as? String else { continue }
            let start = max(rawStart, sessionStart)
            guard end > start else { continue }
            var stage = name.lowercased()
            if stage == "awake" { stage = "wake" }
            guard ["wake", "light", "deep", "rem"].contains(stage) else { continue }
            out.append(KaisStageSeg(start: Date(timeIntervalSince1970: TimeInterval(start)),
                                    end: Date(timeIntervalSince1970: TimeInterval(end)),
                                    stage: stage))
        }
        return out.sorted { $0.start < $1.start }
    }

    /// The main (longest) sleep session per wake-day, newest last.
    static func nights(_ sessions: [CachedSleepSession]) -> [KaisNight] {
        var byDay: [String: CachedSleepSession] = [:]
        for s in sessions {
            let key = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(s.endTs)))
            if let cur = byDay[key] {
                if (s.endTs - s.effectiveStartTs) > (cur.endTs - cur.effectiveStartTs) { byDay[key] = s }
            } else {
                byDay[key] = s
            }
        }
        return byDay.keys.sorted().compactMap { key in
            guard let s = byDay[key], s.endTs - s.effectiveStartTs >= 3 * 3600 else { return nil }
            return KaisNight(day: key,
                             inBed: Date(timeIntervalSince1970: TimeInterval(s.effectiveStartTs)),
                             wake: Date(timeIntervalSince1970: TimeInterval(s.endTs)),
                             segments: segments(s.stagesJSON, sessionStart: s.effectiveStartTs),
                             efficiencyPct: efficiencyPct(s.efficiency),
                             restingHr: s.restingHr,
                             avgHrv: s.avgHrv)
        }
    }

    /// Latest non-nil value of a metric from the daily rows, if it is at most `maxAgeDays` old.
    static func latest(_ days: [DailyMetric], maxAgeDays: Int = 3650,
                       _ pick: (DailyMetric) -> Double?) -> (value: Double, day: String)? {
        let cutoff = Repository.localDayKey(Date().addingTimeInterval(-Double(maxAgeDays) * 86_400))
        for d in days.reversed() {
            if d.day < cutoff { break }
            if let v = pick(d), v.isFinite { return (v, d.day) }
        }
        return nil
    }

    /// Mean of a metric over the `n` days before `beforeDay` (baseline).
    static func baseline(_ days: [DailyMetric], n: Int = 14, beforeDay: String? = nil,
                         _ pick: (DailyMetric) -> Double?) -> Double? {
        let rows = days.filter { beforeDay == nil || $0.day < beforeDay! }.suffix(n)
        let vs = rows.compactMap(pick).filter { $0.isFinite }
        guard vs.count >= 3 else { return nil }
        return vs.reduce(0, +) / Double(vs.count)
    }

    /// Last `n` calendar days (oldest first) as keys.
    static func lastDayKeys(_ n: Int, endingAt end: Date = Date()) -> [String] {
        (0..<n).reversed().map { Repository.localDayKey(end.addingTimeInterval(-Double($0) * 86_400)) }
    }

    static func value(_ days: [DailyMetric], _ key: String, _ pick: (DailyMetric) -> Double?) -> Double? {
        guard let d = days.last(where: { $0.day == key }) else { return nil }
        return pick(d)
    }

    static func mean(_ vs: [Double?]) -> Double? {
        let v = vs.compactMap { $0 }.filter { $0.isFinite }
        guard !v.isEmpty else { return nil }
        return v.reduce(0, +) / Double(v.count)
    }

    /// Minutes after 18:00 (so 23:30 → 330, 01:10 → 430): makes bedtimes comparable across midnight.
    static func eveningMinutes(_ d: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        var m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) - 18 * 60
        if m < 0 { m += 1440 }
        return m
    }

    /// 0–100 regularity from the spread of bedtimes and wake times over recent nights.
    /// Our own simple estimate (not NOOP's): 100 = same times every night, −1 point per ~1.5 min of spread.
    static func regularity(_ nights: [KaisNight]) -> Double? {
        let recent = nights.suffix(7)
        guard recent.count >= 4 else { return nil }
        func sd(_ xs: [Double]) -> Double {
            let m = xs.reduce(0, +) / Double(xs.count)
            return sqrt(xs.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(xs.count))
        }
        let bed = sd(recent.map { eveningMinutes($0.inBed) })
        let wake = sd(recent.map { eveningMinutes($0.wake) })
        return max(0, min(100, 100 - (bed + wake) / 2 / 1.5))
    }

    static let metricChoices: [KaisMetric] = [
        .recovery, .strain, .sleepPerf, .sleepTime, .hrv, .restingHr, .resp, .skinTemp, .steps, .calories, .spo2, .weight,
    ]
}

/// The metrics the dashboard, charts and trends can show.
enum KaisMetric: String, CaseIterable, Identifiable {
    case recovery, strain, sleepPerf, sleepTime, hrv, restingHr, resp, skinTemp, steps, calories, spo2, weight
    var id: String { rawValue }

    var name: String {
        switch self {
        case .recovery: return "Récupération"
        case .strain: return "Effort"
        case .sleepPerf: return "Sommeil"
        case .sleepTime: return "Durée de sommeil"
        case .hrv: return "VFC"
        case .restingHr: return "Cœur au repos"
        case .resp: return "Respiration"
        case .skinTemp: return "Temp. peau"
        case .steps: return "Pas"
        case .calories: return "Calories actives"
        case .spo2: return "SpO₂"
        case .weight: return "Poids"
        }
    }

    var short: String {
        switch self {
        case .recovery: return "Récup."
        case .strain: return "Effort"
        case .sleepPerf: return "Sommeil"
        case .sleepTime: return "Durée"
        case .hrv: return "VFC"
        case .restingHr: return "FC repos"
        case .resp: return "Resp."
        case .skinTemp: return "Temp."
        case .steps: return "Pas"
        case .calories: return "Kcal"
        case .spo2: return "SpO₂"
        case .weight: return "Poids"
        }
    }

    var unit: String {
        switch self {
        case .recovery, .sleepPerf, .spo2: return "%"
        case .strain: return "/21"
        case .sleepTime: return ""
        case .hrv: return "ms"
        case .restingHr: return "bpm"
        case .resp: return "/min"
        case .skinTemp: return "°C"
        case .steps: return "pas"
        case .calories: return "kcal"
        case .weight: return "kg"
        }
    }

    var color: Color {
        switch self {
        case .recovery: return KaisColor.green
        case .strain: return KaisColor.orange
        case .sleepPerf, .sleepTime: return KaisColor.lavender
        case .hrv: return KaisColor.teal
        case .restingHr: return KaisColor.coral
        case .resp: return KaisColor.blue
        case .skinTemp: return KaisColor.amber
        case .steps, .calories: return KaisColor.pink
        case .spo2, .weight: return KaisColor.blue
        }
    }

    var digits: Int {
        switch self {
        case .strain, .resp, .skinTemp, .weight: return 1
        default: return 0
        }
    }

    /// Reliability out of 10 for NOOP's value on a WHOOP 5.0 — our own estimate, shown in the "i" panels.
    var reliability: Int {
        switch self {
        case .recovery: return 6
        case .strain: return 7
        case .sleepPerf: return 5
        case .sleepTime: return 6
        case .hrv: return 8
        case .restingHr: return 8
        case .resp: return 5
        case .skinTemp: return 7
        case .steps: return 6
        case .calories: return 5
        case .spo2: return 1
        case .weight: return 9
        }
    }

    var explanation: String {
        switch self {
        case .recovery: return "À quel point ton corps est prêt aujourd'hui. Calculé par NOOP à partir de ta VFC, de ton cœur au repos et de ta nuit, comparés à tes habitudes."
        case .strain: return "La charge cardio de ta journée, de 0 à 21. Plus ton cœur passe de temps haut, plus ça monte — et c'est de plus en plus dur de gagner des points."
        case .sleepPerf: return "Combien tu as dormi par rapport à ce dont ton corps avait besoin cette nuit."
        case .sleepTime: return "Le temps réellement endormi (sans les moments éveillés)."
        case .hrv: return "Variabilité de la fréquence cardiaque, mesurée la nuit. Plus haut que d'habitude = bien récupéré."
        case .restingHr: return "Ton pouls le plus calme de la nuit. Plus bas que d'habitude = bon signe."
        case .resp: return "Respirations par minute pendant le sommeil. Très stable d'habitude : une hausse peut annoncer fatigue ou maladie."
        case .skinTemp: return "Écart de température de ta peau par rapport à ta normale, la nuit."
        case .steps: return "Pas comptés par le bracelet sur la journée."
        case .calories: return "Estimation des calories dépensées par l'activité, à partir du cœur seulement."
        case .spo2: return "Oxygène dans le sang. Le WHOOP 5.0 ne le mesure pas avec NOOP pour l'instant."
        case .weight: return "Vient d'Apple Santé ou de ton profil NOOP."
        }
    }

    func value(_ d: DailyMetric) -> Double? {
        switch self {
        case .recovery: return d.recovery
        case .strain: return d.strain
        case .sleepPerf: return nil   // comes from the sleep_performance series
        case .sleepTime: return d.totalSleepMin
        case .hrv: return d.avgHrv
        case .restingHr: return d.restingHr.map { Double($0) }
        case .resp: return d.respRateBpm
        case .skinTemp: return d.skinTempDevC
        case .steps: return d.steps.map { Double($0) }
        case .calories: return d.activeKcalEst
        case .spo2: return d.spo2Pct
        case .weight: return nil
        }
    }

    func format(_ v: Double?) -> String {
        guard let v else { return "—" }
        switch self {
        case .sleepTime: return KaisFormat.hm(minutes: v)
        case .skinTemp: return KaisFormat.signed(v, 1)
        default: return KaisFormat.num(v, digits)
        }
    }

    /// Higher is better?
    var higherIsBetter: Bool? {
        switch self {
        case .restingHr: return false
        case .resp, .skinTemp, .weight, .strain: return nil
        default: return true
        }
    }
}

/// NOOP's own resolved daily scores (the same series its Today screen uses), as day → value maps.
@MainActor
final class KaisSeriesCache: ObservableObject {
    @Published var recovery: [String: Double] = [:]
    @Published var strain: [String: Double] = [:]
    @Published var sleepPerf: [String: Double] = [:]

    func load(_ repo: Repository) async {
        async let r = repo.resolvedSeries(key: "recovery", source: Repository.whoopSource, days: 200)
        async let e = repo.resolvedSeries(key: "strain", source: Repository.whoopSource, days: 200)
        async let s = repo.resolvedSeries(key: "sleep_performance", source: Repository.whoopSource, days: 200)
        recovery = Self.map((await r).values)
        strain = Self.map((await e).values)
        sleepPerf = Self.map((await s).values)
    }

    private static func map(_ rows: [(day: String, value: Double)]) -> [String: Double] {
        var m: [String: Double] = [:]
        for row in rows where row.value.isFinite { m[row.day] = row.value }
        return m
    }

    func value(_ metric: KaisMetric, _ d: DailyMetric) -> Double? {
        switch metric {
        case .recovery: return recovery[d.day] ?? d.recovery
        case .strain: return strain[d.day] ?? d.strain
        case .sleepPerf: return sleepPerf[d.day]
        default: return metric.value(d)
        }
    }

    func value(_ metric: KaisMetric, days: [DailyMetric], key: String) -> Double? {
        if let d = days.last(where: { $0.day == key }) { return value(metric, d) }
        switch metric {
        case .recovery: return recovery[key]
        case .strain: return strain[key]
        case .sleepPerf: return sleepPerf[key]
        default: return nil
        }
    }

    /// Latest value no older than `maxAgeDays` (default: any age).
    func latest(_ metric: KaisMetric, days: [DailyMetric], maxAgeDays: Int = 3650) -> (value: Double, day: String)? {
        let cutoff = Repository.localDayKey(Date().addingTimeInterval(-Double(maxAgeDays) * 86_400))
        let today = Repository.localDayKey(Date())
        var best: (value: Double, day: String)?
        let map: [String: Double]?
        switch metric {
        case .recovery: map = recovery
        case .strain: map = strain
        case .sleepPerf: map = sleepPerf
        default: map = nil
        }
        if let map {
            for (k, v) in map where k >= cutoff && k <= today {
                if best == nil || k > best!.day { best = (v, k) }
            }
        }
        if metric != .sleepPerf {
            for d in days.reversed() where d.day >= cutoff && d.day <= today {
                if let v = metric.value(d), v.isFinite {
                    if best == nil || d.day > best!.day { best = (v, d.day) }
                    break
                }
            }
        }
        return best
    }
}
#endif
