#if os(iOS)
import SwiftUI
import WhoopStore

/// Kaïs redesign — "Tendances".
struct KaisTrendsView: View {
    @EnvironmentObject var repo: Repository
    @StateObject private var series = KaisSeriesCache()
    @State private var range = 0          // 0 = 7 j, 1 = 30 j, 2 = 6 mois
    @State private var metric: KaisMetric = .recovery

    private let listMetrics: [KaisMetric] = [.recovery, .strain, .sleepPerf, .sleepTime, .hrv, .restingHr, .resp, .steps]
    private var spanDays: Int { [7, 30, 182][range] }

    var body: some View {
        KaisScreen("Tendances", subtitle: "Ton évolution", aura: KaisColor.teal,
                   onRefresh: { await repo.refresh(); await series.load(repo) }) {
            KaisSegmented(options: ["7 jours", "30 jours", "6 mois"], selection: $range)
            summaryCard
            evolutionCard
            metricsCard
            influencesCard
            recordsCard
        }
        .task { await series.load(repo) }
    }

    private func values(_ m: KaisMetric, keys: [String]) -> [Double?] {
        keys.map { series.value(m, days: repo.days, key: $0) }
    }

    private func periodKeys(offset: Int = 0) -> [String] {
        let end = Date().addingTimeInterval(-Double(offset * spanDays) * 86_400)
        return KaisData.lastDayKeys(spanDays, endingAt: end)
    }

    // MARK: - Summary

    private var summaryCard: some View {
        let cur = periodKeys()
        let prev = periodKeys(offset: 1)
        return KaisCard("En bref", info: KaisInfo(
            text: "Tes moyennes sur la période choisie, et l'écart avec la période d'avant.",
            reliability: 6)) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach([KaisMetric.recovery, .strain, .sleepTime, .hrv]) { m in
                    let a = KaisData.mean(values(m, keys: cur))
                    let b = KaisData.mean(values(m, keys: prev))
                    let delta: Double? = (a != nil && b != nil) ? a! - b! : nil
                    KaisTile(label: m.name, value: m.format(a), unit: m == .sleepTime ? nil : m.unit,
                             note: delta.map { d in
                                 m == .sleepTime ? "\(d >= 0 ? "+" : "−")\(KaisFormat.hm(minutes: abs(d))) vs avant"
                                                 : "\(KaisFormat.signed(d, m.digits)) vs avant"
                             } ?? "pas de comparaison",
                             color: deltaColor(m, delta))
                }
            }
        }
    }

    private func deltaColor(_ m: KaisMetric, _ d: Double?) -> Color {
        guard let d, abs(d) > 0.0001, let better = m.higherIsBetter else { return KaisColor.text }
        return (d > 0) == better ? KaisColor.green : KaisColor.coral
    }

    // MARK: - Evolution

    private var evolutionCard: some View {
        let keys = periodKeys()
        let vals = values(metric, keys: keys)
        let pts = keys.enumerated().map { i, k in
            KaisPoint(x: Double(i), y: vals[i], label: KaisFormat.dayLabel(k, format: "EEE d MMM"))
        }
        let idx = keys.isEmpty ? [] : [0, keys.count / 2, keys.count - 1]
        let labels = idx.map { i in (x: Double(i), text: KaisFormat.dayLabel(keys[i], format: "d MMM")) }
        return KaisCard("Évolution · \(metric.name)", info: KaisInfo(
            text: metric.explanation, reliability: metric.reliability)) {
            if vals.compactMap({ $0 }).isEmpty {
                Text("Pas de données sur cette période.").font(KaisFont.small).foregroundStyle(KaisColor.text3)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                KaisLineChart(points: pts, color: metric.color, gridSteps: 3, xLabels: labels,
                              format: { metric.format($0) }, height: 160)
            }
        }
    }

    // MARK: - Metric list

    private var metricsCard: some View {
        let keys = periodKeys()
        return KaisCard("Toutes les métriques", info: KaisInfo(
            text: "Touche une ligne pour l'afficher dans le graphique au-dessus.", reliability: 7)) {
            VStack(spacing: 0) {
                ForEach(listMetrics) { m in
                    let vals = values(m, keys: keys)
                    let avg = KaisData.mean(vals)
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { metric = m }
                    } label: {
                        HStack(spacing: 12) {
                            Circle().fill(m.color).frame(width: 8, height: 8)
                            Text(m.name)
                                .font(KaisFont.body)
                                .foregroundStyle(metric == m ? KaisColor.text : KaisColor.text2)
                            Spacer()
                            KaisSparkBars(values: Array(vals.suffix(14)), color: m.color)
                                .frame(width: 70, height: 22)
                            Text(m.format(avg))
                                .font(KaisFont.number(14))
                                .foregroundStyle(KaisColor.text)
                                .frame(width: 64, alignment: .trailing)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 6)
                        .background(RoundedRectangle(cornerRadius: 10).fill(metric == m ? Color.white.opacity(0.06) : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Influences

    private struct Influence: Identifiable {
        let id = UUID()
        let name: String
        let delta: Double
        let n: Int
    }

    /// Simple "what moves your recovery" comparisons over the period: average recovery on days where a
    /// condition held the night/day before vs days where it didn't. Needs 3+ days on each side.
    private var influences: [Influence] {
        let keys = periodKeys()
        guard keys.count >= 7 else { return [] }
        var out: [Influence] = []
        func compare(_ name: String, _ cond: (String, String) -> Bool?) {
            var yes: [Double] = [], no: [Double] = []
            for i in 1..<keys.count {
                guard let rec = series.value(.recovery, days: repo.days, key: keys[i]),
                      let c = cond(keys[i - 1], keys[i]) else { continue }
                if c { yes.append(rec) } else { no.append(rec) }
            }
            guard yes.count >= 3, no.count >= 3 else { return }
            let d = yes.reduce(0, +) / Double(yes.count) - no.reduce(0, +) / Double(no.count)
            out.append(Influence(name: name, delta: d, n: yes.count + no.count))
        }
        compare("Dormir 7 h ou plus") { _, today in
            series.value(.sleepTime, days: repo.days, key: today).map { $0 >= 420 }
        }
        compare("Gros effort la veille (> 14)") { prev, _ in
            series.value(.strain, days: repo.days, key: prev).map { $0 > 14 }
        }
        compare("Plus de 8 000 pas la veille") { prev, _ in
            series.value(.steps, days: repo.days, key: prev).map { $0 > 8000 }
        }
        return out.sorted { abs($0.delta) > abs($1.delta) }
    }

    private var influencesCard: some View {
        let list = influences
        let maxAbs = max(list.map { abs($0.delta) }.max() ?? 1, 1)
        return KaisCard("Ce qui joue sur ta récup.", info: KaisInfo(
            text: "Compare ta récupération moyenne les jours où la condition est vraie et ceux où elle ne l'est pas. Barre verte = ça t'aide, rouge = ça te coûte.",
            reliability: 4,
            reliabilityNote: "Simple comparaison de moyennes sur peu de jours : une tendance, pas une preuve.")) {
            if list.isEmpty {
                Text(range == 0 ? "Choisis 30 jours ou 6 mois : il faut plus de jours pour comparer."
                                : "Pas encore assez de jours avec des données pour comparer.")
                    .font(KaisFont.small).foregroundStyle(KaisColor.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 12) {
                    ForEach(list) { inf in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(inf.name).font(KaisFont.small).foregroundStyle(KaisColor.text2)
                                Spacer()
                                Text("\(KaisFormat.signed(inf.delta, 0)) pts")
                                    .font(KaisFont.small.weight(.semibold))
                                    .foregroundStyle(inf.delta >= 0 ? KaisColor.green : KaisColor.coral)
                            }
                            GeometryReader { geo in
                                let half = geo.size.width / 2
                                let len = half * CGFloat(abs(inf.delta) / maxAbs)
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.06))
                                    Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1).offset(x: half)
                                    Capsule()
                                        .fill(inf.delta >= 0 ? KaisColor.green : KaisColor.coral)
                                        .frame(width: max(len, 3))
                                        .offset(x: inf.delta >= 0 ? half : half - max(len, 3))
                                }
                            }
                            .frame(height: 8)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Records

    private var recordsCard: some View {
        let keys = periodKeys()
        func best(_ m: KaisMetric, highest: Bool) -> (Double, String)? {
            let pairs = keys.compactMap { k in series.value(m, days: repo.days, key: k).map { ($0, k) } }
            return highest ? pairs.max(by: { $0.0 < $1.0 }) : pairs.min(by: { $0.0 < $1.0 })
        }
        let rows: [(String, KaisMetric, (Double, String)?)] = [
            ("Meilleure récupération", .recovery, best(.recovery, highest: true)),
            ("VFC la plus haute", .hrv, best(.hrv, highest: true)),
            ("Cœur au repos le plus bas", .restingHr, best(.restingHr, highest: false)),
            ("Plus longue nuit", .sleepTime, best(.sleepTime, highest: true)),
            ("Plus gros effort", .strain, best(.strain, highest: true)),
        ]
        return KaisCard("Records de la période") {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    HStack {
                        Text(rows[i].0).font(KaisFont.small).foregroundStyle(KaisColor.text2)
                        Spacer()
                        if let r = rows[i].2 {
                            Text(KaisFormat.dayLabel(r.1, format: "d MMM")).font(KaisFont.tiny).foregroundStyle(KaisColor.text3)
                            Text("\(rows[i].1.format(r.0)) \(rows[i].1 == .sleepTime ? "" : rows[i].1.unit)")
                                .font(KaisFont.small.weight(.semibold))
                                .foregroundStyle(rows[i].1.color)
                        } else {
                            Text("—").foregroundStyle(KaisColor.text3)
                        }
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) { Rectangle().fill(KaisColor.hair).frame(height: 1) }
                }
            }
        }
    }
}
#endif
