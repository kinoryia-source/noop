#if os(iOS)
import SwiftUI
import WhoopStore

/// Kaïs redesign — "Sommeil". Built from NOOP's stored sleep sessions and daily rows.
struct KaisSleepView: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var behavior: BehaviorStore
    @StateObject private var series = KaisSeriesCache()

    @State private var nights: [KaisNight] = []
    @State private var nightHr: [HRBucket] = []
    @State private var selected: Int? = nil   // index into nights; nil = latest
    @State private var hypnoScrub: Date?
    @AppStorage("kais.sleepNeedMin") private var needMin = 480

    private var night: KaisNight? {
        guard !nights.isEmpty else { return nil }
        if let s = selected, nights.indices.contains(s) { return nights[s] }
        return nights.last
    }

    var body: some View {
        KaisScreen("Sommeil", subtitle: night.map { KaisFormat.longDate($0.wake) } ?? "Ta nuit",
                   aura: KaisColor.lavender, onRefresh: { await repo.refresh(); await load() }) {
            if nights.count > 1 { nightPicker }
            if let n = night {
                ringsCard(n)
                timesCard(n)
                hypnogramCard(n)
                phasesCard(n)
                heartCard(n)
            } else {
                KaisCard("Aucune nuit") {
                    Text("NOOP n'a pas encore de nuit enregistrée. Dors avec le bracelet, puis ouvre l'appli le matin et laisse la synchronisation se terminer.")
                        .font(KaisFont.small)
                        .foregroundStyle(KaisColor.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            debtCard
            regularityCard
            NavigationLink {
                KaisAlarmView()
            } label: {
                HStack {
                    Image(systemName: "alarm.fill").foregroundStyle(KaisColor.lavender)
                    Text(behavior.smartAlarmEnabled
                         ? "Réveil à \(KaisFormat.clock(minutes: behavior.smartAlarmMinutes))"
                         : "Programmer un réveil")
                        .font(KaisFont.section)
                        .foregroundStyle(KaisColor.text)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(KaisColor.text3)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(KaisColor.card))
            }
            .buttonStyle(.plain)
        }
        .task { await load() }
        .task(id: night?.day ?? "") { await loadHr() }
    }

    private func load() async {
        await series.load(repo)
        nights = KaisData.nights(await repo.allSleepSessions(days: 400))
        await loadHr()
    }

    private func loadHr() async {
        guard let n = night else { nightHr = []; return }
        nightHr = await repo.hrBuckets(from: Int(n.inBed.timeIntervalSince1970),
                                       to: Int(n.wake.timeIntervalSince1970), bucketSeconds: 300)
    }

    // MARK: - Night picker

    private var nightPicker: some View {
        let recent = Array(nights.indices.suffix(7))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(recent, id: \.self) { i in
                    let isSel = (selected ?? (nights.count - 1)) == i
                    KaisChip(text: KaisFormat.dayLabel(nights[i].day, format: "EEE d"), selected: isSel,
                             color: KaisColor.lavender) {
                        selected = i
                        hypnoScrub = nil
                    }
                }
            }
        }
    }

    // MARK: - Rings

    private func ringsCard(_ n: KaisNight) -> some View {
        let perf = series.sleepPerf[n.day]
        let eff: Double? = n.efficiencyPct ?? KaisData.efficiencyPct(KaisData.value(repo.days, n.day, { $0.efficiency }))
        let reg = KaisData.regularity(Array(nights.prefix(through: nights.firstIndex(where: { $0.day == n.day }) ?? (nights.count - 1))))
        return KaisCard(nil, info: KaisInfo(
            text: "Besoin : ce que tu as dormi par rapport à ton besoin (score NOOP). Efficacité : part du temps au lit passée à dormir. Régularité : à quel point tes heures de coucher et de lever sont stables sur 7 nuits (calcul de cette version).",
            reliability: 5,
            reliabilityNote: "Besoin 5/10 · Efficacité 6/10 · Régularité 7/10")) {
            HStack(spacing: 0) {
                KaisRing(fraction: perf.map { $0 / 100 }, value: KaisFormat.num(perf), unit: "%",
                         label: "Besoin", color: KaisColor.lavender, size: 96).frame(maxWidth: .infinity)
                KaisRing(fraction: eff.map { $0 / 100 }, value: KaisFormat.num(eff), unit: "%",
                         label: "Efficacité", color: KaisColor.teal, size: 96, delay: 0.12).frame(maxWidth: .infinity)
                KaisRing(fraction: reg.map { $0 / 100 }, value: KaisFormat.num(reg), unit: "%",
                         label: "Régularité", color: KaisColor.blue, size: 96, delay: 0.24).frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Times

    private func timesCard(_ n: KaisNight) -> some View {
        let fallback: Double? = KaisData.value(repo.days, n.day, { $0.totalSleepMin })
        let asleep: Double? = n.asleepMinutes > 0 ? n.asleepMinutes : fallback
        return KaisCard("Horaires") {
            HStack {
                KaisTile(label: "Couché", value: KaisFormat.clock(n.inBed))
                KaisTile(label: "Endormi", value: KaisFormat.clock(n.asleepOnset))
                KaisTile(label: "Réveil", value: KaisFormat.clock(n.wake))
            }
            HStack {
                KaisTile(label: "Temps endormi", value: KaisFormat.hm(minutes: asleep))
                KaisTile(label: "Au lit", value: KaisFormat.hm(minutes: n.wake.timeIntervalSince(n.inBed) / 60))
            }
        }
    }

    // MARK: - Hypnogram

    private func hypnogramCard(_ n: KaisNight) -> some View {
        let cycles = n.segments.filter { $0.stage == "rem" }.count
        return KaisCard("Phases de la nuit", info: KaisInfo(
            text: "Le film de ta nuit : en haut éveillé, en bas sommeil profond. Glisse le doigt pour voir la phase à chaque heure. Une nuit normale enchaîne 4 à 6 cycles.",
            reliability: 5,
            reliabilityNote: "Phases estimées par NOOP : le 5.0 est encore expérimental sur ce point.")) {
            if n.segments.isEmpty {
                Text("Pas de détail des phases pour cette nuit.")
                    .font(KaisFont.small).foregroundStyle(KaisColor.text3)
            } else {
                KaisHypnogram(night: n, scrub: $hypnoScrub)
                    .frame(height: 140)
                HStack {
                    if let t = hypnoScrub, let seg = n.segments.first(where: { $0.start <= t && $0.end > t }) {
                        Circle().fill(KaisStage.color(seg.stage)).frame(width: 7, height: 7)
                        Text("\(KaisFormat.clock(t)) · \(KaisStage.name(seg.stage))")
                            .font(KaisFont.small.weight(.semibold))
                            .foregroundStyle(KaisColor.text)
                    } else {
                        Text("\(max(cycles, 0)) période(s) de sommeil paradoxal")
                            .font(KaisFont.small)
                            .foregroundStyle(KaisColor.text3)
                    }
                    Spacer()
                }
            }
        }
    }

    // MARK: - Phases vs usual

    private func phasesCard(_ n: KaisNight) -> some View {
        let order = ["deep", "rem", "light", "wake"]
        let before = nights.filter { $0.day < n.day }.suffix(14)
        return KaisCard("Phases vs d'habitude", info: KaisInfo(
            text: "Le temps passé dans chaque phase cette nuit, comparé à ta moyenne des 14 nuits précédentes (le trait).",
            reliability: 5)) {
            VStack(spacing: 12) {
                ForEach(order, id: \.self) { st in
                    let mine = n.minutes(st)
                    let usual = before.isEmpty ? nil : before.map { $0.minutes(st) }.reduce(0, +) / Double(before.count)
                    let top = max(mine, usual ?? 0, 1) * 1.15
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(KaisStage.name(st)).font(KaisFont.small).foregroundStyle(KaisColor.text2)
                            Spacer()
                            Text(KaisFormat.hm(minutes: mine > 0 ? mine : nil))
                                .font(KaisFont.small.weight(.semibold)).foregroundStyle(KaisColor.text)
                            if let usual {
                                Text("(hab. \(KaisFormat.hm(minutes: usual > 0 ? usual : nil)))")
                                    .font(KaisFont.tiny).foregroundStyle(KaisColor.text3)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(KaisStage.color(st))
                                    .frame(width: geo.size.width * CGFloat(mine / top))
                                if let usual {
                                    Rectangle().fill(Color.white.opacity(0.85))
                                        .frame(width: 2, height: 12)
                                        .offset(x: geo.size.width * CGFloat(usual / top) - 1)
                                }
                            }
                        }
                        .frame(height: 8)
                    }
                }
            }
        }
    }

    // MARK: - Night heart rate

    private func heartCard(_ n: KaisNight) -> some View {
        let raw = nightHr.map { (Double($0.ts), $0.bpm) }
        // Light smoothing (3-point moving average) so the curve reads as a trend, not noise.
        let pts: [KaisPoint] = raw.indices.map { i in
            let lo = max(0, i - 1), hi = min(raw.count - 1, i + 1)
            let avg = raw[lo...hi].map { $0.1 }.reduce(0, +) / Double(hi - lo + 1)
            return KaisPoint(x: raw[i].0, y: avg,
                             label: KaisFormat.clock(Date(timeIntervalSince1970: raw[i].0)))
        }
        let minHr = nightHr.map(\.minBpm).min()
        let hours = stride(from: n.inBed.timeIntervalSince1970, through: n.wake.timeIntervalSince1970, by: 7200).map { t in
            (x: t, text: KaisFormat.clock(Date(timeIntervalSince1970: t)))
        }
        return KaisCard("Cœur pendant la nuit", info: KaisInfo(
            text: "Ta fréquence cardiaque minute par minute (lissée). Elle baisse en sommeil profond et remonte vers le réveil.",
            reliability: 8), accessory: {
            Text(minHr.map { "min \(Int($0)) bpm" } ?? "")
                .font(KaisFont.label).foregroundStyle(KaisColor.coral)
        }) {
            if pts.isEmpty {
                Text("Pas de mesure cardiaque pour cette nuit.").font(KaisFont.small).foregroundStyle(KaisColor.text3)
            } else {
                KaisLineChart(points: pts, color: KaisColor.coral, gridSteps: 3, xLabels: hours,
                              format: { KaisFormat.num($0) }, height: 130)
            }
        }
    }

    // MARK: - Debt

    private var debtCard: some View {
        let keys = KaisData.lastDayKeys(14)
        let byDay = Dictionary(nights.map { ($0.day, $0.asleepMinutes) }, uniquingKeysWith: { a, _ in a })
        let vals: [Double?] = keys.map { k -> Double? in
            if let m = byDay[k], m > 0 { return m / 60 }
            return KaisData.value(repo.days, k, { $0.totalSleepMin }).map { $0 / 60 }
        }
        let need = Double(needMin) / 60
        let known = vals.compactMap { $0 }
        let debt: Double? = known.isEmpty ? nil : known.map { max(0, need - $0) }.reduce(0, +)
        return KaisCard("Dette de sommeil", info: KaisInfo(
            text: "Tes heures de sommeil sur 14 nuits, comparées à ton besoin (la ligne pointillée). La dette additionne ce qui manque chaque nuit. Règle ton besoin avec − et +.",
            reliability: 6), accessory: {
            Text(debt.map { "\(KaisFormat.num($0, 1)) h" } ?? "—")
                .font(KaisFont.number(15)).foregroundStyle((debt ?? 0) > 5 ? KaisColor.coral : KaisColor.text)
        }) {
            if known.isEmpty {
                Text("Aucune nuit ces 14 derniers jours.")
                    .font(KaisFont.small).foregroundStyle(KaisColor.text3)
            }
            KaisBarChart(values: vals, labels: keys.enumerated().map { i, k in i % 2 == 1 ? "" : KaisFormat.dayLabel(k, format: "d") },
                         maxValue: max(10, (vals.compactMap { $0 }.max() ?? 0) + 1),
                         reference: need, referenceLabel: "besoin \(KaisFormat.hm(minutes: Double(needMin)))",
                         format: { KaisFormat.hm(minutes: $0 * 60) },
                         colorFor: { $0 >= need ? KaisColor.lavender : KaisColor.lavender.opacity(0.5) },
                         height: 120)
            HStack(spacing: 12) {
                Text("Mon besoin").font(KaisFont.small).foregroundStyle(KaisColor.text2)
                Spacer()
                Button { needMin = max(300, needMin - 15) } label: { Image(systemName: "minus.circle.fill") }
                Text(KaisFormat.hm(minutes: Double(needMin))).font(KaisFont.number(14)).foregroundStyle(KaisColor.text)
                Button { needMin = min(660, needMin + 15) } label: { Image(systemName: "plus.circle.fill") }
            }
            .font(.system(size: 20))
            .foregroundStyle(KaisColor.lavender)
            .buttonStyle(.plain)
        }
    }

    // MARK: - Regularity

    private var regularityCard: some View {
        let recent = Array(nights.suffix(14))
        let beds: [KaisPoint] = recent.enumerated().map { i, n in
            KaisPoint(x: Double(i), y: KaisData.eveningMinutes(n.inBed),
                      label: "\(KaisFormat.dayLabel(n.day, format: "EEE d")) · couché \(KaisFormat.clock(n.inBed))")
        }
        let fmt: (Double) -> String = { KaisFormat.clock(minutes: Int($0) + 18 * 60) }
        return KaisCard("Heure de coucher", info: KaisInfo(
            text: "Ton heure de coucher sur les dernières nuits. Plus la courbe est plate, plus ton sommeil est régulier — c'est l'un des facteurs qui aident le plus la récupération.",
            reliability: 7)) {
            if beds.count < 2 {
                Text("Pas encore assez de nuits.").font(KaisFont.small).foregroundStyle(KaisColor.text3)
            } else {
                KaisLineChart(points: beds, color: KaisColor.blue, gridSteps: 3, format: fmt, height: 110, fill: false)
            }
        }
    }
}

/// Step-style hypnogram with finger scrub.
struct KaisHypnogram: View {
    let night: KaisNight
    @Binding var scrub: Date?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let rowH = (geo.size.height - 18) / 4
            let t0 = night.inBed.timeIntervalSince1970
            let span = max(night.wake.timeIntervalSince1970 - t0, 1)
            let xFor: (Date) -> CGFloat = { d in CGFloat((d.timeIntervalSince1970 - t0) / span) * w }
            ZStack(alignment: .topLeading) {
                ForEach(0..<4, id: \.self) { r in
                    Rectangle().fill(Color.white.opacity(0.04))
                        .frame(width: w, height: 1)
                        .offset(y: CGFloat(r) * rowH + rowH / 2)
                }
                ForEach(night.segments) { seg in
                    let x = xFor(seg.start)
                    let ww = max(xFor(seg.end) - x, 1.5)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(KaisStage.color(seg.stage))
                        .frame(width: ww, height: rowH * 0.62)
                        .offset(x: x, y: CGFloat(KaisStage.row(seg.stage)) * rowH + rowH * 0.19)
                        .opacity(scrub == nil || (seg.start <= scrub! && seg.end > scrub!) ? 1 : 0.45)
                }
                if let s = scrub {
                    Rectangle().fill(Color.white.opacity(0.7))
                        .frame(width: 1, height: rowH * 4)
                        .offset(x: xFor(s))
                }
                HStack {
                    Text(KaisFormat.clock(night.inBed))
                    Spacer()
                    Text(KaisFormat.clock(night.wake))
                }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(KaisColor.text3)
                .frame(width: w)
                .offset(y: rowH * 4 + 4)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let f = max(0, min(g.location.x / max(w, 1), 1))
                        scrub = Date(timeIntervalSince1970: t0 + Double(f) * span)
                    }
                    .onEnded { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { scrub = nil }
                    })
        }
    }
}
#endif
