#if os(iOS)
import SwiftUI

/// Kaïs redesign — "Plus". Every row opens an existing NOOP screen (unchanged).
struct KaisMoreView: View {
    @EnvironmentObject var live: LiveState
    @EnvironmentObject var router: NavRouter
    @EnvironmentObject var repo: Repository
    @AppStorage("kais.designEnabled") private var kaisDesign = true
    @State private var query = ""

    private struct Row: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let color: Color
        let route: MoreDestination?
    }

    private struct MenuGroup: Identifiable {
        let id = UUID()
        let title: String
        let rows: [Row]
    }

    private var groups: [MenuGroup] {
        [
            MenuGroup(title: "Corps", rows: [
                Row(title: "En direct", icon: "waveform.path.ecg", color: KaisColor.coral, route: .live),
                Row(title: "Entraînements", icon: "figure.run", color: KaisColor.orange, route: .workouts),
                Row(title: "Musculation", icon: "dumbbell.fill", color: KaisColor.orange, route: .liftLog),
                Row(title: "Santé", icon: "heart.text.square.fill", color: KaisColor.coral, route: .health),
                Row(title: "Stress", icon: "bolt.heart.fill", color: KaisColor.amber, route: .stress),
                Row(title: "Respiration guidée", icon: "wind", color: KaisColor.teal, route: .breathe),
                Row(title: "Fractionné", icon: "timer", color: KaisColor.orange, route: .intervals),
                Row(title: "Rythme", icon: "waveform.path", color: KaisColor.lavender, route: .rhythm),
            ]),
            MenuGroup(title: "Analyses", rows: [
                Row(title: "Ce qui te fait bouger", icon: "wand.and.sparkles", color: KaisColor.green, route: .insightsHub),
                Row(title: "Intelligence", icon: "brain.head.profile", color: KaisColor.lavender, route: .intelligence),
                Row(title: "Journal & analyses", icon: "lightbulb.fill", color: KaisColor.amber, route: .insights),
                Row(title: "Explorer", icon: "square.grid.2x2.fill", color: KaisColor.blue, route: .explore),
                Row(title: "Comparer", icon: "rectangle.split.2x1.fill", color: KaisColor.blue, route: .compare),
                Row(title: "Carnet de labo", icon: "books.vertical.fill", color: KaisColor.teal, route: .labBook),
            ]),
            MenuGroup(title: "Données", rows: [
                Row(title: "Tes données réunies", icon: "square.stack.3d.up.fill", color: KaisColor.teal, route: .fusedRecord),
                Row(title: "Apple Santé", icon: "heart.fill", color: KaisColor.coral, route: .appleHealth),
                Row(title: "Sources de données", icon: "externaldrive.fill", color: KaisColor.blue, route: .dataSources),
                Row(title: "Sauvegarde", icon: "externaldrive.fill.badge.icloud", color: KaisColor.blue, route: .backupSync),
                Row(title: "Export Raccourcis", icon: "square.and.arrow.up.fill", color: KaisColor.text2, route: .shortcutsExport),
                Row(title: "Limites de NOOP", icon: "list.bullet.rectangle", color: KaisColor.text2, route: .noopLimitations),
            ]),
            MenuGroup(title: "Appli", rows: [
                Row(title: "Alarme NOOP (d'origine)", icon: "alarm", color: KaisColor.lavender, route: .alarms),
                Row(title: "Automatisations", icon: "wand.and.stars", color: KaisColor.green, route: .automations),
                Row(title: "Centre de test", icon: "stethoscope", color: KaisColor.amber, route: .testCentre),
                Row(title: "Siri & Raccourcis", icon: "mic.fill", color: KaisColor.pink, route: .siriShortcuts),
                Row(title: "Économie d'énergie", icon: "battery.25", color: KaisColor.green, route: .powerSaving),
                Row(title: "Réglages", icon: "gearshape.fill", color: KaisColor.text2, route: .settings),
            ]),
        ]
    }

    private var filtered: [MenuGroup] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let rows = g.rows.filter { $0.title.lowercased().contains(q) }
            return rows.isEmpty ? nil : MenuGroup(title: g.title, rows: rows)
        }
    }

    var body: some View {
        KaisScreen("Plus", subtitle: "Tout le reste", aura: KaisColor.blue, onRefresh: { await repo.refresh() }) {
            strapCard
            resignCard
            searchField
            NavigationLink {
                KaisAlarmView()
            } label: {
                rowLabel(Row(title: "Réveil intelligent", icon: "alarm.fill", color: KaisColor.lavender, route: nil))
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(KaisColor.card))
            }
            .buttonStyle(.plain)
            ForEach(filtered) { g in
                VStack(alignment: .leading, spacing: 8) {
                    Text(g.title)
                        .font(KaisFont.label)
                        .textCase(.uppercase)
                        .kerning(0.8)
                        .foregroundStyle(KaisColor.text3)
                        .padding(.leading, 4)
                    VStack(spacing: 0) {
                        ForEach(g.rows) { r in
                            if let route = r.route {
                                NavigationLink(value: route) { rowLabel(r) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(KaisColor.card))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(KaisColor.cardStroke, lineWidth: 1))
                }
            }
            designCard
        }
    }

    private func rowLabel(_ r: Row) -> some View {
        HStack(spacing: 12) {
            Image(systemName: r.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(r.color)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(r.color.opacity(0.14)))
            Text(r.title)
                .font(KaisFont.body)
                .foregroundStyle(KaisColor.text)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(KaisColor.text3)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var strapCard: some View {
        Button {
            router.requestedDestination = .devices
        } label: {
            HStack(spacing: 14) {
                KaisBandIcon()
                    .frame(width: 22, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(live.advertisingName ?? "Mon bracelet")
                        .font(KaisFont.section)
                        .foregroundStyle(KaisColor.text)
                    HStack(spacing: 6) {
                        Circle().fill(live.connected ? KaisColor.green : KaisColor.coral).frame(width: 6, height: 6)
                        Text(live.connected ? "Connecté" : "Déconnecté")
                        if let b = live.batteryPct { Text("· \(Int(b.rounded())) %") }
                    }
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text2)
                }
                Spacer()
                Text("Gérer")
                    .font(KaisFont.label)
                    .foregroundStyle(KaisColor.green)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(KaisColor.card))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(KaisColor.cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// Free Apple ID signatures last 7 days. The app folder's creation date ≈ the last Sideloadly install.
    private var installDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: Bundle.main.bundlePath))?[.creationDate] as? Date
    }

    @ViewBuilder private var resignCard: some View {
        if let installed = installDate {
            let expires = installed.addingTimeInterval(7 * 86_400)
            let left = expires.timeIntervalSinceNow / 86_400
            let color: Color = left < 1 ? KaisColor.coral : (left < 2.5 ? KaisColor.amber : KaisColor.text2)
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text("À réinstaller avec Sideloadly avant le \(KaisFormat.longDate(expires))")
                        .font(KaisFont.small.weight(.semibold))
                        .foregroundStyle(KaisColor.text)
                    Text("Estimation (signature gratuite de 7 jours). Même identifiant Apple = tes données restent.")
                        .font(KaisFont.tiny)
                        .foregroundStyle(KaisColor.text3)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color.opacity(0.08)))
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(KaisColor.text3)
            TextField("", text: $query, prompt: Text("Rechercher").foregroundColor(KaisColor.text3))
                .foregroundStyle(KaisColor.text)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(KaisColor.text3) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private var designCard: some View {
        KaisCard("Design", info: KaisInfo(
            text: "Désactive pour revenir à l'interface d'origine de NOOP. Tes données ne changent pas.",
            reliability: 10)) {
            Toggle(isOn: $kaisDesign) {
                Text("Nouveau design")
                    .font(KaisFont.body)
                    .foregroundStyle(KaisColor.text)
            }
            .tint(KaisColor.green)
        }
    }
}
#endif
