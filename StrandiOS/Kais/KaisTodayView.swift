#if os(iOS)
import SwiftUI
import StrandAnalytics
import WhoopStore

/// Kaïs redesign — "Aujourd'hui". Reads the same Repository / LiveState / BLEManager objects as NOOP's
/// own Today screen; only the presentation is new.
struct KaisTodayView: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var live: LiveState
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var router: NavRouter
    @EnvironmentObject var behavior: BehaviorStore
    @EnvironmentObject var model: AppModel

    @StateObject private var series = KaisSeriesCache()
    @ObservedObject private var wake = KaisWakeWatcher.shared

    @State private var nights: [KaisNight] = []
    @State private var stress: [DaytimeStress.HourPoint] = []
    @State private var hrToday: [HRBucket] = []
    @State private var customizing = false
    @State private var chartMetric: KaisChartMetric = .hr
    @State private var chartRange = 0
    @State private var chartHr: [HRBucket] = []
    @State private var syncing = false

    @AppStorage("kais.dashboard") private var dashboardRaw = "hrv,restingHr,resp,skinTemp,steps,calories"
    @AppStorage(KaisWakeWatcher.enabledKey) private var smartWake = true
    @AppStorage(KaisWakeWatcher.windowKey) private var windowMin = 30

    private var days: [DailyMetric] { repo.days }
    private var todayKey: String { Repository.localDayKey(Date()) }

    var body: some View {
        KaisScreen("Aujourd'hui", subtitle: KaisFormat.longDate(Date()),
                   aura: KaisColor.recovery(series.latest(.recovery, days: days)?.value),
                   onRefresh: { await refresh(sync: true) }) {
            batteryRow
            ringsCard
            alarmCard
            dayPointCard
            workoutButton
            vitalsCard
            nightCard
            stressCard
            weekCard
            dashboardCard
            chartsCard
            linkCard
        }
        .task { await refresh(sync: false) }
        .task(id: "\(chartMetric.rawValue)-\(chartRange)") { await loadChartHr() }
        .onChange(of: repo.refreshSeq) { _, _ in Task { await refresh(sync: false) } }
    }

    // MARK: - Loading

    private func refresh(sync: Bool) async {
        if sync {
            ble.syncNow()
            await repo.refresh()
        }
        await series.load(repo)
        let sessions = await repo.allSleepSessions(days: 30)
        nights = KaisData.nights(sessions)
        let startOfDay = Calendar.current.startOfDay(for: Date())
        hrToday = await repo.hrBuckets(from: Int(startOfDay.timeIntervalSince1970),
                                       to: Int(Date().timeIntervalSince1970), bucketSeconds: 300)
        let result = await StressDayCurve.today(repo: repo,
                                                personalBaseline: PuffinExperiment.stressPersonalBaselineEnabled)
        stress = result?.result.timeline ?? []
        await loadChartHr()
    }

    private func loadChartHr() async {
        guard chartMetric == .hr else { return }
        let now = Date()
        let span: TimeInterval = [86_400.0, 7 * 86_400.0, 30 * 86_400.0][chartRange]
        let from = chartRange == 0 ? Calendar.current.startOfDay(for: now) : now.addingTimeInterval(-span)
        let bucket = [300, 3600, 4 * 3600][chartRange]
        chartHr = await repo.hrBuckets(from: Int(from.timeIntervalSince1970),
                                       to: Int(now.timeIntervalSince1970), bucketSeconds: bucket)
    }

    // MARK: - Header battery

    private var batteryRow: some View {
        HStack {
            Spacer()
            Button {
                ble.syncNow()
                Task { await repo.refresh() }
            } label: {
                KaisSyncPill(batteryPct: live.batteryPct, charging: live.charging == true,
                             connected: live.connected, syncing: live.backfilling,
                             chunks: live.syncChunksThisSession)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, -50)
    }

    // MARK: - Rings

    private var ringsCard: some View {
        let recL = series.latest(.recovery, days: days)
        let slpL = series.latest(.sleepPerf, days: days)
        let rec = recL?.value
        let eff = series.value(.strain, days: days, key: todayKey)
        let slp = slpL?.value
        let staleKeys = [recL?.day, slpL?.day].compactMap { $0 }.filter { !KaisFormat.isRecent($0) }
        return KaisCard(nil, info: KaisInfo(
            text: "Récupération : ton état de forme du jour (0–100 %). Effort : la charge cardio de ta journée (0–21). Sommeil : ce que tu as dormi par rapport à ton besoin. Calculés par NOOP sur le bracelet, sans abonnement.",
            reliability: 6,
            reliabilityNote: "Récup. 6/10 · Effort 7/10 · Sommeil 5/10 — le 5.0 est encore expérimental dans NOOP.")) {
            HStack(spacing: 0) {
                KaisRing(fraction: rec.map { $0 / 100 }, value: KaisFormat.num(rec), unit: "%",
                         label: "Récup.", color: KaisColor.recovery(rec), size: 98, delay: 0)
                    .frame(maxWidth: .infinity)
                KaisRing(fraction: eff.map { $0 / 21 }, value: KaisFormat.num(eff, 1), unit: "/21",
                         label: "Effort", color: KaisColor.orange, size: 98, delay: 0.12)
                    .frame(maxWidth: .infinity)
                KaisRing(fraction: slp.map { $0 / 100 }, value: KaisFormat.num(slp), unit: "%",
                         label: "Sommeil", color: KaisColor.lavender, size: 98, delay: 0.24)
                    .frame(maxWidth: .infinity)
            }
            if let oldest = staleKeys.min() {
                Text("Pas de nuit récente : dernières valeurs connues (\(KaisFormat.since(oldest))).")
                    .font(KaisFont.tiny)
                    .foregroundStyle(KaisColor.amber)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Alarm

    private var alarmCard: some View {
        NavigationLink {
            KaisAlarmView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "alarm.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(behavior.smartAlarmEnabled ? KaisColor.lavender : KaisColor.text3)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Réveil programmé")
                        .font(KaisFont.label)
                        .foregroundStyle(KaisColor.text3)
                    Text(alarmLine)
                        .font(KaisFont.section)
                        .foregroundStyle(KaisColor.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(KaisColor.text3)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(KaisColor.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(KaisColor.cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var alarmLine: String {
        guard behavior.smartAlarmEnabled, let limit = wake.nextLimit() else { return "Aucun réveil" }
        let dayWord = Calendar.current.isDateInToday(limit) ? "Aujourd'hui"
            : Calendar.current.isDateInTomorrow(limit) ? "Demain" : KaisFormat.longDate(limit).capitalized
        if smartWake {
            let start = limit.addingTimeInterval(-Double(windowMin) * 60)
            return "\(dayWord) · \(KaisFormat.clock(start)) – \(KaisFormat.clock(limit))"
        }
        return "\(dayWord) · \(KaisFormat.clock(limit))"
    }

    // MARK: - Day summary

    private var dayPointCard: some View {
        KaisCard("Le point du jour", info: KaisInfo(
            text: "Un résumé en une phrase, fabriqué à partir de tes chiffres du jour comparés à tes 14 derniers jours. Ce n'est pas un avis médical.",
            reliability: 6)) {
            Text(daySummary)
                .font(KaisFont.body)
                .foregroundStyle(KaisColor.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var daySummary: String {
        var parts: [String] = []
        if let recL = series.latest(.recovery, days: days), !KaisFormat.isRecent(recL.day) {
            parts.append("Pas encore de récupération pour aujourd'hui (dernière connue : \(KaisFormat.num(recL.value)) %, \(KaisFormat.since(recL.day))). Garde le bracelet cette nuit et ouvre l'appli au réveil.")
        } else if let rec = series.latest(.recovery, days: days)?.value {
            if rec >= 67 { parts.append("Récupération haute (\(KaisFormat.num(rec)) %) : ton corps est prêt, c'est un bon jour pour pousser.") }
            else if rec >= 34 { parts.append("Récupération moyenne (\(KaisFormat.num(rec)) %) : entraîne-toi normalement, sans forcer.") }
            else { parts.append("Récupération basse (\(KaisFormat.num(rec)) %) : privilégie le repos et une séance légère.") }
        } else {
            parts.append("Pas encore de récupération pour aujourd'hui : ouvre l'appli au réveil et laisse la synchro finir.")
        }
        if let n = nights.last, KaisFormat.isRecent(n.day) {
            let asleep = n.asleepMinutes > 0 ? n.asleepMinutes : (KaisData.value(days, n.day) { $0.totalSleepMin } ?? 0)
            if asleep > 0 { parts.append("Tu as dormi \(KaisFormat.hm(minutes: asleep)).") }
        }
        let hrvLatest = KaisData.latest(days, maxAgeDays: 2, { $0.avgHrv })?.value
        let hrvBase = KaisData.baseline(days, beforeDay: todayKey, { $0.avgHrv })
        if let hrv = hrvLatest, let base = hrvBase {
            let diff = hrv - base
            if abs(diff) >= 3 {
                parts.append("VFC \(diff > 0 ? "au-dessus" : "en dessous") de ta moyenne (\(KaisFormat.signed(diff, 0)) ms).")
            }
        }
        return parts.joined(separator: " ")
    }

    private var workoutButton: some View {
        Button {
            router.requestedDestination = .activeWorkout
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "figure.run")
                    .font(.system(size: 15, weight: .semibold))
                Text("Démarrer un entraînement")
                    .font(KaisFont.section)
            }
            .foregroundStyle(Color.black.opacity(0.85))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KaisColor.green))
            .shadow(color: KaisColor.green.opacity(0.35), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Vitals

    private var vitalsCard: some View {
        KaisCard("Signes vitaux", info: KaisInfo(
            text: "Mesurés pendant ta dernière nuit. La petite ligne compare à ta moyenne des 14 nuits d'avant.",
            reliability: 7,
            reliabilityNote: "VFC 8/10 · Cœur au repos 8/10 · Respiration 5/10 · Température 7/10")) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                vitalTile(.hrv)
                vitalTile(.restingHr)
                vitalTile(.resp)
                vitalTile(.skinTemp)
            }
        }
    }

    private func vitalTile(_ m: KaisMetric) -> some View {
        let latest = KaisData.latest(days) { m.value($0) }
        let base = KaisData.baseline(days, beforeDay: latest?.day) { m.value($0) }
        var note: String? = nil
        if let l = latest, !KaisFormat.isRecent(l.day) {
            note = "mesure du \(KaisFormat.dayLabel(l.day, format: "d MMM"))"
        } else if let v = latest?.value, let b = base, m != .skinTemp {
            note = "moy. \(m.format(b)) (\(KaisFormat.signed(v - b, m.digits)))"
        } else if latest == nil {
            note = "aucune mesure"
        }
        return KaisTile(label: m.name, value: m.format(latest?.value), unit: m == .skinTemp ? "°C" : m.unit,
                        note: note, color: latest == nil ? KaisColor.text3 : KaisColor.text)
    }

    // MARK: - Night

    private var nightCard: some View {
        let n = nights.last
        return KaisCard(n.map { KaisFormat.isRecent($0.day) ? "Ta nuit" : "Dernière nuit · \(KaisFormat.since($0.day))" } ?? "Ta nuit", info: KaisInfo(
            text: "Heure de coucher, de réveil et le temps passé dans chaque phase. Les phases sont estimées par NOOP à partir du cœur et des mouvements.",
            reliability: 5,
            reliabilityNote: "Sur le 5.0 le découpage des phases est encore approximatif : fie-toi surtout à la durée.")) {
            if let n {
                HStack {
                    KaisTile(label: "Coucher", value: KaisFormat.clock(n.inBed))
                    KaisTile(label: "Réveil", value: KaisFormat.clock(n.wake))
                    KaisTile(label: "Endormi", value: KaisFormat.hm(minutes: n.asleepMinutes > 0 ? n.asleepMinutes : nil))
                }
                KaisStageBar(night: n)
                NavigationLink {
                    KaisSleepView()
                } label: {
                    HStack {
                        Text("Voir le détail de la nuit")
                            .font(KaisFont.label)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(KaisColor.lavender)
                }
                .buttonStyle(.plain)
            } else {
                Text("Aucune nuit enregistrée. Garde le bracelet la nuit et ouvre NOOP le matin pour qu'il récupère l'historique.")
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Stress

    private var stressCard: some View {
        let pts: [KaisPoint] = stress.map { h in
            KaisPoint(x: Double(h.startTs), y: h.level,
                      label: KaisFormat.clock(Date(timeIntervalSince1970: TimeInterval(h.startTs))))
        }
        let start = Calendar.current.startOfDay(for: Date())
        let labels: [(x: Double, text: String)] = stride(from: 6, through: 21, by: 3).map { hour in
            (x: start.addingTimeInterval(Double(hour) * 3600).timeIntervalSince1970, text: String(format: "%02dh", hour))
        }
        let current = stress.last(where: { $0.level != nil })?.level
        return KaisCard("Stress", info: KaisInfo(
            text: "Niveau de stress heure par heure, de 0 (calme) à 3 (très stressé), estimé à partir de ton cœur au repos et de ta VFC. Les heures où tu bouges ne sont pas comptées. Glisse ton doigt sur la courbe pour voir l'heure exacte.",
            reliability: 6), accessory: {
            Text(current.map { KaisFormat.num($0, 1) } ?? "—")
                .font(KaisFont.number(15))
                .foregroundStyle(stressColor(current))
        }) {
            if pts.contains(where: { $0.y != nil }) {
                KaisLineChart(points: pts, color: KaisColor.amber, yMin: 0, yMax: 3, gridSteps: 3,
                              xLabels: labels, format: { KaisFormat.num($0, 1) }, height: 130,
                              colorFor: { stressColor($0) })
            } else {
                Text("Pas encore assez de mesures aujourd'hui (le stress est calculé entre 6 h et 22 h).")
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text3)
            }
        }
    }

    private func stressColor(_ v: Double?) -> Color {
        guard let v else { return KaisColor.text3 }
        if v < 1 { return KaisColor.teal }
        if v < 2 { return KaisColor.amber }
        return KaisColor.coral
    }

    // MARK: - Week

    private var weekCard: some View {
        let keys = KaisData.lastDayKeys(7)
        let vals = keys.map { series.value(.recovery, days: days, key: $0) }
        return KaisCard("Cette semaine", info: KaisInfo(
            text: "Ta récupération des 7 derniers jours. Touche une barre pour voir la valeur.",
            reliability: 6)) {
            KaisBarChart(values: vals, labels: keys.map { KaisFormat.dayLabel($0) }, maxValue: 100,
                         axis: [0, 50, 100], format: { KaisFormat.num($0) },
                         colorFor: { KaisColor.recovery($0) }, height: 110)
        }
    }

    // MARK: - Dashboard

    private var dashboard: [KaisMetric] {
        dashboardRaw.split(separator: ",").compactMap { KaisMetric(rawValue: String($0)) }
    }

    private func toggleDashboard(_ m: KaisMetric) {
        var cur = dashboard
        if let i = cur.firstIndex(of: m) { cur.remove(at: i) } else { cur.append(m) }
        dashboardRaw = cur.map(\.rawValue).joined(separator: ",")
    }

    private var dashboardCard: some View {
        KaisCard("Mon tableau de bord", info: KaisInfo(
            text: "Tes métriques préférées. Touche « Personnaliser » pour choisir ce qui s'affiche. La fiabilité de chaque métrique est indiquée sur sa tuile.",
            reliability: 7), accessory: {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { customizing.toggle() }
            } label: {
                Text(verbatim: customizing ? "OK" : "Personnaliser")
                    .font(KaisFont.label)
                    .foregroundStyle(KaisColor.green)
            }
            .buttonStyle(.plain)
        }) {
            if customizing {
                KaisFlow(spacing: 6) {
                    ForEach(KaisData.metricChoices) { m in
                        KaisChip(text: m.name, selected: dashboard.contains(m), color: m.color) { toggleDashboard(m) }
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(dashboard) { m in dashboardTile(m) }
            }
            if dashboard.isEmpty {
                Text("Aucune métrique choisie.").font(KaisFont.small).foregroundStyle(KaisColor.text3)
            }
        }
    }

    private func dashboardTile(_ m: KaisMetric) -> some View {
        let v: Double?
        var note: String
        switch m {
        case .spo2:
            v = nil; note = "non mesurée par le 5.0"
        case .weight:
            v = nil; note = "à saisir dans Apple Santé"
        case .recovery, .strain, .sleepPerf:
            let l = series.latest(m, days: days)
            v = l?.value
            note = l.map { KaisFormat.isRecent($0.day) ? "fiabilité \(m.reliability)/10" : "du \(KaisFormat.dayLabel($0.day, format: "d MMM"))" } ?? "fiabilité \(m.reliability)/10"
        default:
            let l = KaisData.latest(days, maxAgeDays: m == .steps || m == .calories ? 0 : 3650) { m.value($0) }
            v = l?.value
            note = l.map { KaisFormat.isRecent($0.day) ? "fiabilité \(m.reliability)/10" : "du \(KaisFormat.dayLabel($0.day, format: "d MMM"))" } ?? "fiabilité \(m.reliability)/10"
        }
        return KaisTile(label: m.name, value: m.format(v), unit: m == .sleepTime ? nil : m.unit, note: note,
                        color: v == nil ? KaisColor.text3 : m.color)
    }

    // MARK: - Charts

    private var chartsCard: some View {
        let pts = chartPoints
        let ys = pts.compactMap(\.y)
        let digits = chartMetric.metric?.digits ?? 0
        return KaisCard("Graphiques", info: KaisInfo(
            text: "Choisis une métrique et une période. Glisse le doigt sur la courbe pour lire chaque point.",
            reliability: chartMetric.metric?.reliability ?? 8)) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(KaisChartMetric.allCases) { c in
                        KaisChip(text: c.name, selected: chartMetric == c, color: c.color) {
                            chartMetric = c
                            if c != .hr && chartRange == 0 { chartRange = 1 }
                        }
                    }
                }
            }
            KaisSegmented(options: ["Jour", "Semaine", "Mois"], selection: Binding(
                get: { chartRange },
                set: { chartRange = (chartMetric != .hr && $0 == 0) ? 1 : $0 }))
            if ys.isEmpty {
                Text("Pas de données sur cette période.")
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text3)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                KaisLineChart(points: pts, color: chartMetric.color, gridSteps: 3,
                              xLabels: chartXLabels(pts), format: { KaisFormat.num($0, digits) }, height: 150)
                HStack {
                    KaisTile(label: "Moyenne", value: KaisFormat.num(ys.reduce(0, +) / Double(ys.count), digits))
                    KaisTile(label: "Min", value: KaisFormat.num(ys.min(), digits))
                    KaisTile(label: "Max", value: KaisFormat.num(ys.max(), digits))
                }
            }
            if chartMetric != .hr {
                Text("« Jour » n'existe que pour la fréquence cardiaque : les autres métriques ont une valeur par jour.")
                    .font(KaisFont.tiny)
                    .foregroundStyle(KaisColor.text3)
            }
        }
    }

    private var chartPoints: [KaisPoint] {
        if chartMetric == .hr {
            let fmt = chartRange == 0 ? "HH:mm" : "EEE HH'h'"
            let f = DateFormatter()
            f.locale = KaisFormat.fr
            f.dateFormat = fmt
            return chartHr.map { b in
                KaisPoint(x: Double(b.ts), y: b.bpm, label: f.string(from: Date(timeIntervalSince1970: TimeInterval(b.ts))))
            }
        }
        guard let m = chartMetric.metric else { return [] }
        let n = chartRange == 2 ? 30 : 7
        return KaisData.lastDayKeys(n).enumerated().map { i, key in
            KaisPoint(x: Double(i), y: series.value(m, days: days, key: key), label: KaisFormat.dayLabel(key, format: "EEE d"))
        }
    }

    private func chartXLabels(_ pts: [KaisPoint]) -> [(x: Double, text: String)] {
        guard pts.count > 1 else { return [] }
        let idx = [0, pts.count / 3, 2 * pts.count / 3, pts.count - 1]
        return idx.map { i -> (x: Double, text: String) in
            let p = pts[i]
            if chartMetric == .hr && chartRange == 0 {
                return (x: p.x, text: String(p.label.prefix(2)) + "h")
            }
            return (x: p.x, text: p.label)
        }
    }

    // MARK: - Strap link

    private var linkCard: some View {
        let lastSync = live.lastSyncedAt.map { Date(timeIntervalSince1970: $0) }
        let status: (String, Color) = !live.connected ? ("Déconnecté", KaisColor.coral)
            : live.bonded ? ("Connecté · associé", KaisColor.green) : ("Connecté · association incomplète", KaisColor.amber)
        let history: String = live.backfilling ? "synchro en cours…"
            : (live.historyPendingSync ? "en attente" : (live.lastSyncError != nil ? "erreur à la dernière synchro" : "à jour"))
        return KaisCard("Liaison avec le bracelet", info: KaisInfo(
            text: "L'état de la connexion Bluetooth entre ton iPhone et le bracelet. NOOP récupère l'historique toutes les 15 minutes environ quand l'appli est ouverte.",
            reliability: 9)) {
            VStack(spacing: 0) {
                linkRow("État", status.0, status.1)
                linkRow("Dernière synchro", KaisFormat.relative(lastSync), KaisColor.text)
                linkRow("Historique", history, live.lastSyncError != nil ? KaisColor.amber : KaisColor.text)
                linkRow("Batterie", live.batteryPct.map { "\(Int($0.rounded())) %" } ?? "—", KaisColor.battery(live.batteryPct))
                linkRow("Fréquence cardiaque", live.heartRate.map { "\($0) bpm en direct" } ?? "pas de flux en direct", KaisColor.text)
            }
            Button {
                syncing = true
                Task {
                    await refresh(sync: true)
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    syncing = false
                }
            } label: {
                HStack(spacing: 8) {
                    if syncing || live.backfilling {
                        ProgressView().tint(KaisColor.text)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(live.backfilling ? "Synchronisation…" : "Synchroniser maintenant")
                        .font(KaisFont.section)
                }
                .foregroundStyle(KaisColor.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.09)))
            }
            .buttonStyle(.plain)
            .disabled(!live.connected)
        }
    }

    private func linkRow(_ k: String, _ v: String, _ c: Color) -> some View {
        HStack {
            Text(k).font(KaisFont.small).foregroundStyle(KaisColor.text3)
            Spacer()
            Text(v).font(KaisFont.small.weight(.semibold)).foregroundStyle(c).lineLimit(1)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(KaisColor.hair).frame(height: 1) }
    }
}

/// Chart choices for the "Graphiques" card.
enum KaisChartMetric: String, CaseIterable, Identifiable {
    case hr, hrv, restingHr, recovery, strain, sleepPerf, resp
    var id: String { rawValue }
    var metric: KaisMetric? {
        switch self {
        case .hr: return nil
        case .hrv: return .hrv
        case .restingHr: return .restingHr
        case .recovery: return .recovery
        case .strain: return .strain
        case .sleepPerf: return .sleepPerf
        case .resp: return .resp
        }
    }
    var name: String { self == .hr ? "BPM" : (metric?.short ?? "") }
    var color: Color { self == .hr ? KaisColor.coral : (metric?.color ?? KaisColor.green) }
}

/// Battery pill that turns into a sync indicator while NOOP downloads the strap's history, then
/// confirms "À jour" when it is done. Tap = sync now.
struct KaisSyncPill: View {
    let batteryPct: Double?
    let charging: Bool
    let connected: Bool
    let syncing: Bool
    let chunks: Int

    @State private var spin = false
    @State private var justFinished = false

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 2.2)
                if syncing {
                    Circle()
                        .trim(from: 0, to: 0.28)
                        .stroke(KaisColor.teal, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spin)
                } else {
                    Circle()
                        .trim(from: 0, to: max(0.02, min(1, (batteryPct ?? 0) / 100)))
                        .stroke(KaisColor.battery(batteryPct), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                KaisBandIcon().frame(width: 9, height: 15)
            }
            .frame(width: 28, height: 28)

            if syncing {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Synchro…")
                        .font(KaisFont.label)
                        .foregroundStyle(KaisColor.teal)
                    Text(chunks > 0 ? "\(chunks) bloc\(chunks > 1 ? "s" : "") reçu\(chunks > 1 ? "s" : "")" : "connexion")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(KaisColor.text3)
                }
            } else if justFinished {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12))
                    Text("À jour").font(KaisFont.label)
                }
                .foregroundStyle(KaisColor.green)
            } else {
                Text(connected ? (batteryPct.map { "\(Int($0.rounded())) %" } ?? "—") : "Hors ligne")
                    .font(KaisFont.number(14))
                    .foregroundStyle(connected ? KaisColor.text : KaisColor.text3)
                Circle()
                    .fill(connected ? KaisColor.battery(batteryPct) : KaisColor.coral)
                    .frame(width: 7, height: 7)
                    .shadow(color: KaisColor.battery(batteryPct).opacity(0.8), radius: 4)
                if charging {
                    Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(KaisColor.amber)
                }
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: syncing)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: justFinished)
        .onAppear { if syncing { spin = true } }
        .onChange(of: syncing) { was, now in
            if now {
                spin = true
                justFinished = false
            } else {
                spin = false
                if was {
                    justFinished = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { justFinished = false }
                }
            }
        }
        .accessibilityLabel(Text(syncing ? "Synchronisation en cours" : "Batterie du bracelet, toucher pour synchroniser"))
    }
}

/// Stage proportions of one night as a single rounded bar with a legend.
struct KaisStageBar: View {
    let night: KaisNight
    var body: some View {
        let order = ["deep", "rem", "light", "wake"]
        let mins = order.map { night.minutes($0) }
        let total = max(mins.reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(order.indices, id: \.self) { i in
                        if mins[i] > 0 {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(KaisStage.color(order[i]))
                                .frame(width: max(geo.size.width * CGFloat(mins[i] / total) - 2, 2))
                        }
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            HStack(spacing: 10) {
                ForEach(order.indices, id: \.self) { i in
                    HStack(spacing: 4) {
                        Circle().fill(KaisStage.color(order[i])).frame(width: 6, height: 6)
                        Text("\(KaisStage.name(order[i])) \(KaisFormat.hm(minutes: mins[i] > 0 ? mins[i] : nil))")
                            .font(KaisFont.tiny)
                            .foregroundStyle(KaisColor.text2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
    }
}

/// The strap outline used next to the battery level (original drawing).
struct KaisBandIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let body = CGRect(x: w * 0.12, y: h * 0.14, width: w * 0.76, height: h * 0.72)
            ctx.stroke(Path(roundedRect: body, cornerRadius: w * 0.34), with: .color(.white.opacity(0.9)), lineWidth: 1.6)
            var strap = Path()
            strap.move(to: CGPoint(x: w * 0.32, y: 0))
            strap.addQuadCurve(to: CGPoint(x: w * 0.68, y: 0), control: CGPoint(x: w * 0.5, y: h * 0.08))
            strap.move(to: CGPoint(x: w * 0.32, y: h))
            strap.addQuadCurve(to: CGPoint(x: w * 0.68, y: h), control: CGPoint(x: w * 0.5, y: h * 0.92))
            ctx.stroke(strap, with: .color(.white.opacity(0.6)), lineWidth: 1.4)
            let clasp = CGRect(x: w * 0.36, y: h * 0.44, width: w * 0.28, height: h * 0.12)
            ctx.fill(Path(roundedRect: clasp, cornerRadius: 1.5), with: .color(.white.opacity(0.8)))
        }
    }
}

/// Minimal wrapping layout for chips.
struct KaisFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: maxW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}
#endif
